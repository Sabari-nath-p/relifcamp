import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import '../../forms/form_page.dart';
import '../../models/allocation_models.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../shared/citizen_views.dart';
import '../shared/shipment_screens.dart';

class VolunteerDashboard extends StatelessWidget {
  const VolunteerDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final campId = session.campId;
    if (campId.isEmpty) return const EmptyState('No camp is assigned to you yet');
    return StreamBuilder(
      stream: store.col('camps').doc(campId).snapshots(),
      builder: (context, campSnapshot) => AsyncView(
        load: () async {
          final summary = await store.col('camp_demand_summaries').doc(campId).get();
          return (
            summary: summary.data() ?? {},
            requests: await store.map(store.col('citizen_requests').where('campId', isEqualTo: campId)),
            shipments: await store.map(scopedToRole('shipments')),
            inventory: await store.map(scopedToRole('camp_inventory')),
          );
        },
        builder: (context, data, reload) {
          final camp = campSnapshot.data?.data() ?? {};
          final cohorts = [for (final c in (data.summary['cohorts'] as List? ?? const [])) Cohort.fromMap(Map<String, dynamic>.from(c))];
          int people(bool Function(Cohort) test) => cohorts.where(test).fold(0, (t, c) => t + c.count);
          final occupancy = (camp['occupancy'] as num?)?.toInt() ?? 0;
          final capacity = (camp['maxCapacity'] as num?)?.toInt() ?? 0;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Card(
              child: ListTile(
                title: Text(camp['name'] ?? 'Assigned camp'),
                subtitle: Text('${camp['address'] ?? ''}'),
                trailing: StatusChip('${camp['status'] ?? ''}'),
              ),
            ),
            StatList('Needs attention', [
              Stat('Pending registrations', data.requests.values.where((r) => ['pending', 'under_review', 'correction_required'].contains(r['status'])).length, Icons.pending_actions),
              Stat('Incoming shipments', data.shipments.values.where((s) => s['status'] != 'received').length, Icons.local_shipping),
            ]),
            StatList('Occupancy', [
              Stat('Current occupancy', occupancy, Icons.groups),
              Stat('Available capacity', capacity - occupancy, Icons.event_seat),
              Stat('Admitted citizens', data.summary['population'] ?? 0, Icons.badge),
            ]),
            StatList('Special care', [
              Stat('Children', people((c) => ['infant', 'toddler', 'preschool', 'child', 'adolescent'].contains(c.ageCategory)), Icons.child_care),
              Stat('Pregnant women', people((c) => c.flags.contains('pregnant')), Icons.pregnant_woman),
              Stat('Senior citizens', people((c) => c.ageCategory == 'senior'), Icons.elderly),
              Stat('Special dietary needs', people((c) => c.flags.contains('specialDiet')), Icons.no_food),
            ]),
            const SectionTitle('Camp inventory'),
            if (data.inventory.isEmpty) const Card(child: ListTile(title: Text('No stock in camp'))),
            for (final stock in data.inventory.values)
              Card(child: ListTile(title: Text(stock['itemName']), trailing: Text(formatQuantity(stock['quantity'], stock['unit'])))),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('Send camp announcement'),
              onPressed: () => push(
                context,
                FormPage(
                  title: 'Camp announcement',
                  submitLabel: 'Send',
                  success: 'Announcement sent',
                  fields: const [FieldSpec('message', 'Message (no personal or medical details)', type: FieldType.multiline, required: true)],
                  onSubmit: (values) => store.call('sendAnnouncement', {'campId': campId, 'message': values['message']}),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class VolunteerSupplies extends StatelessWidget {
  const VolunteerSupplies({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Column(children: [
          const TabBar(isScrollable: true, tabs: [Tab(text: 'Requests'), Tab(text: 'Incoming'), Tab(text: 'Inventory'), Tab(text: 'Distributed')]),
          Expanded(
            child: TabBarView(children: [
              Scaffold(
                floatingActionButton: FloatingActionButton.extended(
                  icon: const Icon(Icons.add),
                  label: const Text('Request'),
                  onPressed: () => push(context, const SupplyRequestScreen()),
                ),
                body: const SupplyRequestList(),
              ),
              const ShipmentList(),
              QueryList(
                query: scopedToRole('camp_inventory'),
                searchText: (d) => d['itemName'],
                emptyText: 'No stock in camp',
                itemBuilder: (context, id, d) => RecordTile(title: d['itemName'], subtitle: 'Last delivery ${formatDateTime(d['lastDeliveryAt'])}', trailing: Text(formatQuantity(d['quantity'], d['unit']))),
              ),
              QueryList(
                query: scopedToRole('distributions'),
                sort: newestFirst,
                searchText: (d) => '${d['recipientName']} ${d['itemName']}',
                emptyText: 'Nothing distributed yet',
                itemBuilder: (context, id, d) => DistributionTile(d),
              ),
            ]),
          ),
        ]),
      );
}

class SupplyRequestList extends StatelessWidget {
  const SupplyRequestList({super.key});

  @override
  Widget build(BuildContext context) => QueryList(
        query: session.role == Roles.volunteer ? scopedToRole('supply_requests') : store.col('supply_requests'),
        sort: newestFirst,
        searchText: (d) => '${d['campName']} ${d['reason']}',
        filters: [
          ListFilter('Status', requestStatusLabels, (_, d, v) => d['status'] == v),
          ListFilter('Urgency', urgencyLabels, (_, d, v) => d['urgency'] == v),
        ],
        emptyText: 'No supply requests',
        itemBuilder: (context, id, d) => Card(
          child: ExpansionTile(
            title: Text('${d['campName']} · ${urgencyLabels[d['urgency']]}'),
            subtitle: Text('Needed by ${formatDate(d['requiredBy'])}'),
            trailing: StatusChip(d['status'], label: requestStatusLabels[d['status']]),
            childrenPadding: const EdgeInsets.all(12),
            children: [
              for (final line in (d['items'] as List))
                ListTile(
                  dense: true,
                  title: Text(line['name']),
                  subtitle: Text('Allocated ${formatQuantity(line['allocated'], line['unit'])} · Received ${formatQuantity(line['received'], line['unit'])} · In camp at request ${formatQuantity(line['available'], line['unit'])}'),
                  trailing: Text(formatQuantity(line['quantity'], line['unit'])),
                ),
              Text('Reason: ${d['reason']}'),
              if ('${d['notes']}'.isNotEmpty) Text('Notes: ${d['notes']}'),
              if (['pending', 'under_review'].contains(d['status']))
                Wrap(spacing: 8, children: [
                  if (session.role != Roles.volunteer && d['status'] == 'pending')
                    TextButton(onPressed: () => runAction(context, () => store.call('updateSupplyRequest', {'id': id, 'status': 'under_review'})), child: const Text('Mark under review')),
                  TextButton(
                    onPressed: () async {
                      if (await confirm(context, 'Cancel request', 'Cancel this supply request?') && context.mounted) {
                        await runAction(context, () => store.call('updateSupplyRequest', {'id': id, 'status': 'cancelled'}), success: 'Request cancelled');
                      }
                    },
                    child: const Text('Cancel request'),
                  ),
                ]),
            ],
          ),
        ),
      );
}

class SupplyRequestScreen extends StatefulWidget {
  const SupplyRequestScreen({super.key});

  @override
  State<SupplyRequestScreen> createState() => _SupplyRequestScreenState();
}

class _SupplyRequestScreenState extends State<SupplyRequestScreen> {
  final _requestId = store.newRequestId();
  final _quantities = <String, double>{};

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Select items')),
        body: AsyncView(
          load: store.activeItems,
          builder: (context, items, reload) => Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.all(12), children: [
            for (final item in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    Expanded(child: Text(item.name)),
                    SizedBox(
                      width: 130,
                      child: TextFormField(
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: switch (item.unit) { 'g' => 'kg', 'ml' => 'litres', _ => 'pieces' }),
                        onChanged: (v) => _quantities[item.id] = double.tryParse(v) ?? 0,
                      ),
                    ),
                  ]),
                ),
              ),
              ]),
            ),
            BottomActions([
            FilledButton(
              child: const Text('Continue'),
              onPressed: () {
                final lines = [
                  for (final item in items)
                    if ((_quantities[item.id] ?? 0) > 0) {'itemId': item.id, 'quantity': (_quantities[item.id]! * (item.unit == 'pcs' ? 1 : 1000)).round()},
                ];
                if (lines.isEmpty) {
                  showMessage(context, 'Enter a quantity for at least one item');
                  return;
                }
                push(context, _details(lines)).then((done) {
                  if (done == true && context.mounted) Navigator.pop(context);
                });
              },
            ),
            ]),
          ]),
        ),
      );

  Widget _details(List<Map<String, Object>> lines) => FormPage(
        title: 'Request details',
        submitLabel: 'Submit request',
        success: 'Request submitted',
        initial: {'urgency': 'normal', 'requiredBy': isoDate(DateTime.now().add(const Duration(days: 2)))},
        fields: const [
          FieldSpec('urgency', 'Urgency', type: FieldType.choice, options: urgencyLabels, required: true),
          FieldSpec('requiredBy', 'Required delivery date', type: FieldType.date, futureDates: true, required: true),
          FieldSpec('reason', 'Reason', required: true),
          FieldSpec('notes', 'Additional notes', type: FieldType.multiline),
        ],
        onSubmit: (values) => store.call('submitSupplyRequest', {...values, 'requestId': _requestId, 'campId': session.campId, 'items': lines}),
      );
}
