import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../forms/form_page.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';

JsonQuery scopedToRole(String collection) {
  final query = store.col(collection);
  return switch (session.role) {
    Roles.volunteer => query.where('campId', isEqualTo: session.campId),
    Roles.godown => query.where('godownId', whereIn: session.godownIds.isEmpty ? ['none'] : session.godownIds),
    _ => query,
  };
}

class ShipmentList extends StatelessWidget {
  const ShipmentList({super.key});

  @override
  Widget build(BuildContext context) => QueryList(
        query: scopedToRole('shipments'),
        sort: newestFirst,
        searchText: (d) => '${d['campName']} ${d['godownName']} ${d['vehicleNumber']}',
        filters: [ListFilter('Stage', shipmentStages, (_, d, v) => d['status'] == v)],
        emptyText: 'No shipments',
        itemBuilder: (context, id, data) => RecordTile(
          title: '${data['campName']}',
          subtitle: 'From ${data['godownName']}\nExpected ${formatDate(data['expectedArrival'])} · ${(data['items'] as List).length} item(s)',
          status: data['status'],
          statusLabel: shipmentStages[data['status']],
          onTap: () => push(context, ShipmentDetailScreen(shipmentId: id)),
        ),
      );
}

class ShipmentDetailScreen extends StatefulWidget {
  const ShipmentDetailScreen({super.key, required this.shipmentId});

  final String shipmentId;

  @override
  State<ShipmentDetailScreen> createState() => _ShipmentDetailScreenState();
}

class _ShipmentDetailScreenState extends State<ShipmentDetailScreen> {
  late final _shipment = store.col('shipments').doc(widget.shipmentId).snapshots();
  late final _events = scopedToRole('shipment_events').where('shipmentId', isEqualTo: widget.shipmentId).snapshots();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Shipment')),
        body: StreamBuilder(
          stream: _shipment,
          builder: (context, snapshot) {
            if (snapshot.hasError) return ErrorState(snapshot.error!);
            final data = snapshot.data?.data();
            if (data == null) return snapshot.hasData ? const EmptyState('Shipment not found') : const Center(child: CircularProgressIndicator());
            final items = List<Json>.from((data['items'] as List).map((i) => Map<String, dynamic>.from(i)));
            final status = data['status'] as String;
            final canTrack = [Roles.godown, Roles.admin].contains(session.role) && (shipmentTransitions[status]?.isNotEmpty ?? false);
            final canReceive = [Roles.volunteer, Roles.admin].contains(session.role) && ['dispatched', 'in_transit', 'arrived'].contains(status);
            return ListView(padding: const EdgeInsets.all(12), children: [
              InfoCard({
                'Shipment ID': widget.shipmentId,
                'Godown': data['godownName'],
                'Destination': data['campName'],
                'Stage': shipmentStages[status],
                'Vehicle': data['vehicleNumber'],
                'Driver': '${data['driverName']} (${data['driverContact']})',
                'Dispatched': formatDateTime(data['dispatchDate']),
                'Expected': formatDate(data['expectedArrival']),
                if (data['receiptNotes'] != null) 'Receipt notes': data['receiptNotes'],
              }),
              const SectionTitle('Items'),
              for (final item in items)
                Card(
                  child: ListTile(
                    title: Text(item['name']),
                    subtitle: Text([
                      'Allocated ${formatPackages(item['allocated'], item['unit'], item['packageSize'])}',
                      'Packed ${formatQuantity(item['packed'], item['unit'])}',
                      if (item['received'] != null)
                        'Received ${formatQuantity(item['received'], item['unit'])} · Missing ${formatQuantity(item['missing'], item['unit'])} · Damaged ${formatQuantity(item['damaged'], item['unit'])}',
                    ].join('\n')),
                  ),
                ),
              if (canTrack)
                for (final next in shipmentTransitions[status]!)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: FilledButton(onPressed: () => push(context, _trackingForm(data, items, next)), child: Text('Mark: ${shipmentStages[next]}')),
                  ),
              if (canReceive)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('Confirm receipt'),
                    onPressed: () => push(context, ReceiptScreen(shipmentId: widget.shipmentId, campId: data['campId'], items: items)),
                  ),
                ),
              if (data['evidenceUrl'] != null && '${data['evidenceUrl']}'.isNotEmpty) ...[
                const SectionTitle('Delivery evidence'),
                Image.network(data['evidenceUrl'], errorBuilder: (_, _, _) => const Text('Image unavailable')),
              ],
              const SectionTitle('Timeline'),
              StreamBuilder(
                stream: _events,
                builder: (context, events) {
                  if (events.hasError) return ErrorState(events.error!);
                  final list = [...?events.data?.docs.map((d) => d.data())]..sort((a, b) => (toDate(a['timestamp']) ?? DateTime.now()).compareTo(toDate(b['timestamp']) ?? DateTime.now()));
                  final reached = list.map((e) => e['stage']).toSet();
                  return Column(children: [
                    for (final event in list)
                      ListTile(
                        leading: const Icon(Icons.check_circle, color: AppColors.success),
                        title: Text(shipmentStages[event['stage']] ?? event['stage']),
                        subtitle: Text([
                          '${formatDateTime(event['timestamp'])} · ${event['updatedByName']}',
                          if ('${event['location']}'.isNotEmpty) event['location'],
                          if ('${event['notes']}'.isNotEmpty) event['notes'],
                        ].join('\n')),
                        trailing: '${event['photoUrl'] ?? ''}'.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.image_outlined),
                                onPressed: () => showDialog<void>(context: context, builder: (_) => Dialog(child: Image.network(event['photoUrl']))),
                              ),
                      ),
                    for (final stage in shipmentStages.entries)
                      if (!reached.contains(stage.key)) ListTile(leading: const Icon(Icons.radio_button_unchecked), title: Text(stage.value)),
                  ]);
                },
              ),
            ]);
          },
        ),
      );

  Widget _trackingForm(Json data, List<Json> items, String stage) {
    final requestId = store.newRequestId();
    return FormPage(
      title: shipmentStages[stage]!,
      initial: {for (final item in items) 'pack_${item['itemId']}': item['packed'] ~/ item['packageSize']},
      fields: [
        const FieldSpec('location', 'Location description', required: true),
        const FieldSpec('notes', 'Notes', type: FieldType.multiline),
        const FieldSpec('photo', 'Attach a photo', type: FieldType.toggle),
        if (stage == 'packed')
          for (final item in items) FieldSpec('pack_${item['itemId']}', '${item['name']}: packages packed', type: FieldType.integer, required: true),
      ],
      onSubmit: (values) async {
        final photoUrl = values['photo'] == true ? await storageService.pickAndUpload('tracking/${data['godownId']}/${data['campId']}') : null;
        await store.call('updateShipment', {
          'requestId': requestId,
          'shipmentId': widget.shipmentId,
          'stage': stage,
          'location': values['location'],
          'notes': values['notes'],
          'photoUrl': photoUrl ?? '',
          if (stage == 'packed') 'packed': {for (final item in items) item['itemId']: (values['pack_${item['itemId']}'] as int) * item['packageSize']},
        });
      },
    );
  }
}

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.shipmentId, required this.campId, required this.items});

  final String shipmentId;
  final String campId;
  final List<Json> items;

  @override
  Widget build(BuildContext context) {
    final requestId = store.newRequestId();
    num base(Json item) => item['unit'] == 'pcs' ? 1 : 1000;
    String unit(Json item) => switch (item['unit']) { 'g' => 'kg', 'ml' => 'L', _ => 'pcs' };
    return FormPage(
      title: 'Confirm receipt',
      submitLabel: 'Confirm receipt',
      success: 'Receipt confirmed and camp stock updated',
      initial: {
        for (final item in items) ...{'received_${item['itemId']}': item['packed'] / base(item), 'missing_${item['itemId']}': 0, 'damaged_${item['itemId']}': 0},
      },
      fields: [
        for (final item in items) ...[
          FieldSpec.section('${item['name']} · dispatched ${formatQuantity(item['packed'], item['unit'])}'),
          FieldSpec('received_${item['itemId']}', 'Received (${unit(item)})', type: FieldType.decimal, required: true),
          FieldSpec('missing_${item['itemId']}', 'Missing (${unit(item)})', type: FieldType.decimal, required: true),
          FieldSpec('damaged_${item['itemId']}', 'Damaged (${unit(item)})', type: FieldType.decimal, required: true),
        ],
        const FieldSpec('notes', 'Receipt notes', type: FieldType.multiline),
        const FieldSpec('photo', 'Attach delivery evidence photo', type: FieldType.toggle),
      ],
      onSubmit: (values) async {
        final url = values['photo'] == true ? await storageService.pickAndUpload('evidence/$campId') : null;
        int quantity(Json item, String field) => ((values['${field}_${item['itemId']}'] as double) * base(item)).round();
        await store.call('confirmReceipt', {
          'requestId': requestId,
          'shipmentId': shipmentId,
          'notes': values['notes'],
          'evidenceUrl': url ?? '',
          'items': {
            for (final item in items) item['itemId']: {'received': quantity(item, 'received'), 'missing': quantity(item, 'missing'), 'damaged': quantity(item, 'damaged')},
          },
        });
      },
    );
  }
}
