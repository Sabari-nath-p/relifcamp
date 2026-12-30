import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import '../../forms/form_page.dart';
import '../../services/firestore_service.dart';
import '../../services/priority_model_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../government/officer_screens.dart';
import '../shared/citizen_views.dart';
import '../shared/entity_screen.dart';
import '../shared/reports_screen.dart';
import '../shared/shipment_screens.dart';
import '../volunteer/member_screens.dart';
import '../volunteer/volunteer_screens.dart';
import '../godown/allocation_wizard.dart';
import '../godown/godown_screens.dart';
import 'entity_forms.dart';
import 'staff_screen.dart';
import 'verification_screen.dart';

class ManagementScreen extends StatelessWidget {
  const ManagementScreen({super.key});

  Future<void> _open(BuildContext context, Future<Widget> Function() build) async {
    try {
      final page = await build();
      if (context.mounted) await push(context, page);
    } catch (error) {
      if (context.mounted) showMessage(context, errorMessage(error));
    }
  }

  Future<Map<String, String>> get _officers => store.names('users', query: store.col('users').where('role', isEqualTo: Roles.officer));

  @override
  Widget build(BuildContext context) {
    final entries = <(String, IconData, Future<Widget> Function())>[
      ('Citizen verification', Icons.verified_user_outlined, () async => const VerificationScreen()),
      ('Districts', Icons.map_outlined, () async => districtsScreen()),
      ('Blocks', Icons.grid_view, () async => blocksScreen(await store.names('districts'))),
      ('Local bodies', Icons.location_city_outlined, () async => localBodiesScreen(await store.names('districts'), await store.names('blocks'), await _officers)),
      ('Wards', Icons.signpost_outlined, () async => wardsScreen(await store.names('local_bodies'))),
      ('Government officers', Icons.badge_outlined, () async => const StaffScreen(role: Roles.officer)),
      ('Volunteers', Icons.volunteer_activism_outlined, () async => const StaffScreen(role: Roles.volunteer)),
      ('Godown managers', Icons.manage_accounts_outlined, () async => const StaffScreen(role: Roles.godown)),
      ('Godowns', Icons.warehouse_outlined, () async => godownsScreen(await store.names('districts'), await store.names('local_bodies'), onOpen: _openGodown)),
      ('Citizens', Icons.people_outline, () async => Scaffold(appBar: AppBar(title: const Text('Citizens')), body: const CitizensScreen())),
      ('Items', Icons.category_outlined, () async => itemsScreen()),
      ('Nutrition rules', Icons.restaurant_menu, () async => rulesScreen(await store.map(store.col('items')))),
      ('Allocation priority weights', Icons.balance, () async => await _weights()),
      ('Reports', Icons.summarize_outlined, () async => const ReportsScreen()),
      ('Audit log', Icons.history, () async => const ActivityScreen()),
    ];
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final (label, icon, builder) in entries)
        Card(child: ListTile(leading: Icon(icon), title: Text(label), trailing: const Icon(Icons.chevron_right), onTap: () => _open(context, builder))),
    ]);
  }

  static void _openGodown(BuildContext context, String id, Json data, VoidCallback edit) {
    push(
      context,
      Scaffold(
        appBar: AppBar(title: Text('${data['name']}'), actions: [IconButton(onPressed: edit, icon: const Icon(Icons.edit), tooltip: 'Edit godown')]),
        body: DefaultTabController(
          length: 2,
          child: Column(children: [
            const TabBar(tabs: [Tab(text: 'Inventory'), Tab(text: 'Movements')]),
            Expanded(child: TabBarView(children: [BatchList(godownId: id, readOnly: true), MovementList(godownId: id)])),
          ]),
        ),
      ),
    );
  }

  Future<Widget> _weights() async {
    final current = (await store.col('priority_settings').doc('current').get()).data();
    const labels = {
      'shortageSeverity': 'Shortage severity',
      'vulnerableUnmetNeed': 'Vulnerable unmet need',
      'requestUrgency': 'Request urgency',
      'timeSinceDelivery': 'Time since last delivery',
      'populationDemand': 'Population demand',
    };
    return FormPage(
      title: 'Priority weights',
      initial: current ?? defaultWeights,
      fields: [
        const FieldSpec.section('Weights must total 1. Changing them uses formula scoring instead of the bundled model.'),
        for (final e in labels.entries) FieldSpec(e.key, e.value, type: FieldType.decimal, required: true),
      ],
      onSubmit: (values) async {
        final total = values.values.fold<double>(0, (t, v) => t + (v as double));
        if ((total - 1).abs() > 0.001 || values.values.any((v) => (v as double) < 0)) throw StateError('Weights must be positive and total 1');
        if (current == null) {
          await store.col('priority_settings').doc('current').set({...values, 'status': 'active', ...stampNew()});
        } else {
          await store.save('priority_settings', 'current', values);
        }
      },
    );
  }
}

class CampsScreen extends StatelessWidget {
  const CampsScreen({super.key});

  @override
  Widget build(BuildContext context) => AsyncView(
        load: () async => (
          bodies: await store.map(store.col('local_bodies')),
          wards: await store.map(store.col('wards')),
          volunteers: await store.names('users', query: store.col('users').where('role', isEqualTo: Roles.volunteer)),
        ),
        builder: (context, data, reload) {
          final bodyNames = {for (final e in data.bodies.entries) e.key: '${e.value['name']}'};
          final wardNames = {for (final e in data.wards.entries) e.key: '${bodyNames[e.value['localBodyId']]} - ${e.value['name']}'};
          return EntityScreen(
            title: 'Camp',
            collection: 'camps',
            embedded: true,
            titleOf: (d) => '${d['name']}',
            subtitleOf: (d) => 'Occupancy ${d['occupancy']} of ${d['maxCapacity']} · ${(d['maxCapacity'] as num) - (d['occupancy'] as num)} free',
            defaults: const {'status': 'planned'},
            fields: (_) => campFields(bodyNames, wardNames, data.volunteers),
            fromForm: (values, creating) => {
              ...values,
              'district': data.bodies[values['localBodyId']]?['district'],
              'block': data.bodies[values['localBodyId']]?['block'],
              if (creating) 'occupancy': 0,
            },
            onOpen: (context, id, camp, edit) => push(context, CampDetailScreen(campId: id, edit: edit)),
          );
        },
      );
}

class CampDetailScreen extends StatelessWidget {
  const CampDetailScreen({super.key, required this.campId, required this.edit});

  final String campId;
  final VoidCallback edit;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Relief camp'), actions: [IconButton(onPressed: edit, icon: const Icon(Icons.edit), tooltip: 'Edit camp')]),
        body: StreamBuilder(
          stream: store.col('camps').doc(campId).snapshots(),
          builder: (context, snapshot) {
            final camp = snapshot.data?.data();
            if (camp == null) return const Center(child: CircularProgressIndicator());
            return ListView(padding: const EdgeInsets.all(12), children: [
              InfoCard({
                'Camp ID': campId,
                'Name': camp['name'],
                'Registration number': camp['registrationNumber'],
                'District': camp['district'],
                'Block': camp['block'],
                'Address': camp['address'],
                'Location': '${camp['latitude'] ?? '-'}, ${camp['longitude'] ?? '-'}',
                'Contact': camp['contact'],
                'Coordinator': camp['coordinator'],
                'Occupancy': '${camp['occupancy']} of ${camp['maxCapacity']}',
                'Opening': formatDate(camp['openingDate']),
                'Expected closing': formatDate(camp['closingDate']),
                'Facilities': labelList(camp['facilities'], facilityLabels),
                'Status': campStatusLabels[camp['status']],
                'Volunteers': (camp['volunteerContacts'] as List? ?? []).map((v) => '${v['name']} (${v['phone']})').join('\n'),
              }),
              OutlinedButton(onPressed: () => push(context, Scaffold(appBar: AppBar(title: const Text('Camp members')), body: MembersScreen(campId: campId))), child: const Text('Camp members and history')),
              QuerySection(
                title: 'Camp inventory and shortages',
                query: store.col('camp_inventory').where('campId', isEqualTo: campId),
                builder: (_, d) => RecordTile(title: d['itemName'], trailing: Text(formatQuantity(d['quantity'], d['unit']))),
              ),
              QuerySection(
                title: 'Open supply requests',
                query: store.col('supply_requests').where('campId', isEqualTo: campId).where('status', whereIn: ['pending', 'under_review', 'partially_allocated']),
                builder: (_, d) => RecordTile(
                  title: (d['items'] as List).map((i) => '${i['name']}: ${formatQuantity(i['quantity'] - i['allocated'], i['unit'])} short').join(', '),
                  subtitle: 'Needed by ${formatDate(d['requiredBy'])}',
                  status: d['urgency'],
                ),
              ),
            ]);
          },
        ),
      );
}

class AdminSupplies extends StatelessWidget {
  const AdminSupplies({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Column(children: [
          const TabBar(isScrollable: true, tabs: [Tab(text: 'Requests'), Tab(text: 'Allocations'), Tab(text: 'Shipments'), Tab(text: 'Stock')]),
          Expanded(
            child: TabBarView(children: [
              const SupplyRequestList(),
              const AllocationHistory(),
              const ShipmentList(),
              AsyncView(
                load: () => store.names('godowns'),
                builder: (context, godowns, reload) => ListView(padding: const EdgeInsets.all(12), children: [
                  for (final godown in godowns.entries)
                    Card(
                      child: ListTile(
                        title: Text(godown.value),
                        subtitle: const Text('Stock availability'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => push(context, Scaffold(appBar: AppBar(title: Text(godown.value)), body: BatchList(godownId: godown.key, readOnly: true))),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ]),
      );
}
