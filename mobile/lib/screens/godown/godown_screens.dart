import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../forms/form_page.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../admin/entity_forms.dart';
import '../shared/shipment_screens.dart';
import '../volunteer/volunteer_screens.dart';

bool expiringSoon(Object? expiry, [int days = 14]) {
  final date = toDate(expiry);
  return date != null && date.isBefore(DateTime.now().add(Duration(days: days)));
}

class GodownDashboard extends StatelessWidget {
  const GodownDashboard({super.key});

  @override
  Widget build(BuildContext context) => AsyncView(
        load: () async => (
          items: await store.map(store.col('items')),
          batches: await store.map(scopedToRole('stock_batches')),
          shipments: await store.map(scopedToRole('shipments')),
          allocations: await store.map(scopedToRole('allocations')),
          requests: await store.map(store.col('supply_requests').where('status', whereIn: ['pending', 'under_review', 'partially_allocated'])),
        ),
        builder: (context, data, reload) {
          final available = <String, num>{};
          var reserved = 0;
          for (final batch in data.batches.values) {
            available[batch['itemId']] = (available[batch['itemId']] ?? 0) + (batch['available'] as num);
            if ((batch['reserved'] as num) > 0) reserved++;
          }
          final low = data.items.entries.where((e) => (available[e.key] ?? 0) < (e.value['minStock'] ?? 0)).toList();
          final expiring = data.batches.values.where((b) => (b['available'] as num) > 0 && expiringSoon(b['expiryDate'])).toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            StatList('Needs attention', [
              Stat('Pending camp requests', data.requests.length, Icons.assignment, color: AppColors.pending),
              Stat('Low-stock items', low.length, Icons.warning_amber, color: AppColors.critical),
              Stat('Expiring or expired', expiring.length, Icons.event_busy, color: AppColors.critical),
            ]),
            StatList('Stock', [
              Stat('Inventory items', available.length, Icons.category),
              Stat('Batches with stock', data.batches.values.where((b) => (b['available'] as num) > 0).length, Icons.inventory),
              Stat('Batches with reserved stock', reserved, Icons.lock_clock, color: AppColors.pending),
            ]),
            StatList('Deliveries', [
              Stat('Active allocations', data.shipments.values.where((s) => s['status'] != 'received').map((s) => s['allocationId']).toSet().length, Icons.account_tree),
              Stat('Active shipments', data.shipments.values.where((s) => s['status'] != 'received').length, Icons.local_shipping),
              Stat('Completed deliveries', data.shipments.values.where((s) => s['status'] == 'received').length, Icons.check_circle, color: AppColors.success),
            ]),
            if (low.isNotEmpty) ...[
              const SectionTitle('Low stock'),
              for (final item in low)
                Card(child: ListTile(title: Text(item.value['name']), trailing: Text(formatQuantity(available[item.key] ?? 0, item.value['unit'])))),
            ],
            if (expiring.isNotEmpty) ...[
              const SectionTitle('Expiring within 14 days'),
              for (final batch in expiring)
                Card(child: ListTile(title: Text(batch['itemName']), subtitle: Text('Expires ${formatDate(batch['expiryDate'])}'), trailing: Text(formatQuantity(batch['available'], batch['unit'])))),
            ],
          ]);
        },
      );
}

class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});

  Future<void> _addStock(BuildContext context) async {
    final items = await store.map(store.col('items').where('status', isEqualTo: 'active'));
    final godowns = await store.names('godowns');
    godowns.removeWhere((id, _) => !session.godownIds.contains(id));
    if (!context.mounted) return;
    final requestId = store.newRequestId();
    await push(
      context,
      FormPage(
        title: 'Add incoming stock',
        success: 'Stock added',
        initial: {'godownId': godowns.keys.firstOrNull, 'source': 'government'},
        fields: [
          FieldSpec('godownId', 'Godown', type: FieldType.choice, options: godowns, required: true),
          FieldSpec('itemId', 'Item', type: FieldType.choice, required: true, options: {
            for (final e in items.entries) e.key: '${e.value['name']} (${formatQuantity(e.value['packageSize'], e.value['unit'])} packages)',
          }),
          const FieldSpec('packages', 'Number of packages', type: FieldType.integer, required: true, validator: positive),
          const FieldSpec('manufacturingDate', 'Manufacturing date', type: FieldType.date),
          const FieldSpec('expiryDate', 'Expiry date (required for perishables)', type: FieldType.date, futureDates: true),
          const FieldSpec('supplier', 'Supplier or donor', required: true),
          const FieldSpec('source', 'Stock source', type: FieldType.choice, options: stockSourceLabels, required: true),
          const FieldSpec('remarks', 'Remarks'),
        ],
        onSubmit: (values) => store.call('stockOperation', {...values, 'type': 'add', 'requestId': requestId}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(children: [
          const TabBar(tabs: [Tab(text: 'Stock'), Tab(text: 'Items'), Tab(text: 'Movements')]),
          Expanded(
            child: TabBarView(children: [
              Scaffold(
                floatingActionButton: FloatingActionButton.extended(heroTag: 'stock', icon: const Icon(Icons.add), label: const Text('Stock'), onPressed: () => _addStock(context)),
                body: const BatchList(),
              ),
              itemsScreen(embedded: true),
              const MovementList(),
            ]),
          ),
        ]),
      );
}

class BatchList extends StatelessWidget {
  const BatchList({super.key, this.godownId, this.readOnly = false});

  final String? godownId;
  final bool readOnly;

  void _operate(BuildContext context, String batchId, Json batch, String type, String title) {
    final requestId = store.newRequestId();
    push(
      context,
      FormPage(
        title: title,
        fields: [
          FieldSpec('packages', type == 'adjust' ? 'Packages to add (negative to remove)' : 'Packages affected', type: FieldType.integer, required: true),
          const FieldSpec('remarks', 'Reason', required: true),
        ],
        onSubmit: (values) => store.call('stockOperation', {...values, 'type': type, 'requestId': requestId, 'batchId': batchId, 'godownId': batch['godownId']}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => QueryList(
        query: godownId == null ? scopedToRole('stock_batches') : store.col('stock_batches').where('godownId', isEqualTo: godownId),
        searchText: (d) => '${d['itemName']} ${d['supplier']}',
        sort: (a, b) {
          final byName = '${a['itemName']}'.compareTo('${b['itemName']}');
          return byName != 0 ? byName : '${a['expiryDate']}'.compareTo('${b['expiryDate']}');
        },
        emptyText: 'No stock batches',
        itemBuilder: (context, id, d) => Card(
          child: ListTile(
            title: Text('${d['itemName']} · ${formatPackages(d['available'], d['unit'], d['packageSize'])}'),
            subtitle: Text([
              'Total ${formatQuantity(d['quantity'], d['unit'])} · Reserved ${formatQuantity(d['reserved'], d['unit'])}',
              'Expiry ${'${d['expiryDate']}'.isEmpty ? 'not applicable' : formatDate(d['expiryDate'])} · Received ${formatDate(d['receivedDate'])}',
              '${stockSourceLabels[d['source']]} · ${d['supplier']}',
            ].join('\n'), style: expiringSoon(d['expiryDate']) ? const TextStyle(color: AppColors.critical) : null),
            isThreeLine: true,
            trailing: readOnly
                ? null
                : PopupMenuButton<String>(
                    onSelected: (type) => _operate(context, id, d, type, switch (type) { 'adjust' => 'Adjust stock', 'damaged' => 'Record damaged stock', _ => 'Record expired stock' }),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'adjust', child: Text('Adjust')),
                      PopupMenuItem(value: 'damaged', child: Text('Mark damaged')),
                      PopupMenuItem(value: 'expired', child: Text('Mark expired')),
                    ],
                  ),
          ),
        ),
      );
}

class MovementList extends StatelessWidget {
  const MovementList({super.key, this.godownId});

  final String? godownId;

  @override
  Widget build(BuildContext context) => QueryList(
        query: (godownId == null ? scopedToRole('stock_transactions') : store.col('stock_transactions').where('godownId', isEqualTo: godownId))
            .orderBy('createdAt', descending: true)
            .limit(200),
        searchText: (d) => '${d['itemName']} ${d['type']}',
        emptyText: 'No stock movements',
        itemBuilder: (context, id, d) => RecordTile(
          title: '${d['itemName']} · ${'${d['type']}'.toUpperCase()}',
          subtitle: '${formatDateTime(d['createdAt'])}${'${d['remarks']}'.isEmpty ? '' : '\n${d['remarks']}'}',
          trailing: Text('${(d['quantity'] as num) > 0 ? '+' : ''}${formatQuantity(d['quantity'], d['unit'])}'),
        ),
      );
}

class ShipmentsTab extends StatelessWidget {
  const ShipmentsTab({super.key});

  Future<void> _create(BuildContext context, Json line) async {
    final requestId = store.newRequestId();
    await push(
      context,
      FormPage(
        title: 'Shipment to ${line['campName']}',
        submitLabel: 'Create shipment',
        success: 'Shipment created',
        initial: {'expectedArrival': isoDate(DateTime.now().add(const Duration(days: 1)))},
        fields: const [
          FieldSpec('vehicleNumber', 'Vehicle number', required: true),
          FieldSpec('driverName', 'Driver name', required: true),
          FieldSpec('driverContact', 'Driver contact', required: true),
          FieldSpec('expectedArrival', 'Expected arrival', type: FieldType.date, futureDates: true, required: true),
        ],
        onSubmit: (values) => store.call('createShipment', {...values, 'requestId': requestId, 'allocationId': line['allocationId'], 'campId': line['campId']}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(children: [
          const TabBar(tabs: [Tab(text: 'To ship'), Tab(text: 'Shipments'), Tab(text: 'Requests')]),
          Expanded(
            child: TabBarView(children: [
              StreamBuilder(
                stream: store.col('allocation_items').where('status', isEqualTo: 'reserved').snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) return ErrorState(snapshot.error!);
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                  final groups = <String, List<Json>>{};
                  for (final doc in snapshot.data!.docs) {
                    final line = doc.data();
                    if (line['shipmentId'] != null || !session.godownIds.contains(line['godownId'])) continue;
                    groups.putIfAbsent('${line['allocationId']}/${line['campId']}', () => []).add(line);
                  }
                  if (groups.isEmpty) return const EmptyState('No approved allocations waiting for shipment');
                  return ListView(padding: const EdgeInsets.all(12), children: [
                    for (final lines in groups.values)
                      Card(
                        child: ListTile(
                          title: Text(lines.first['campName']),
                          subtitle: Text(lines.map((l) => '${l['itemName']}: ${formatQuantity(l['quantity'], l['unit'])}').join('\n')),
                          trailing: FilledButton(onPressed: () => _create(context, lines.first), child: const Text('Ship')),
                        ),
                      ),
                  ]);
                },
              ),
              const ShipmentList(),
              const SupplyRequestList(),
            ]),
          ),
        ]),
      );
}
