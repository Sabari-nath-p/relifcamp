import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/allocation_models.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import 'verification_screen.dart';

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key});

  Future<_Overview> _load() async {
    final camps = await store.map(store.col('camps'));
    final summaries = await store.map(store.col('camp_demand_summaries'));
    final items = await store.map(store.col('items'));
    final batches = await store.map(store.col('stock_batches'));
    final distributions = await store.map(store.col('distributions').limit(2000));
    final supply = await store.map(store.col('supply_requests'));
    return _Overview(
      camps: camps,
      summaries: summaries,
      items: items,
      batches: batches,
      distributions: distributions,
      supply: supply,
      citizens: await store.count(store.col('citizens')),
      volunteers: await store.count(store.col('users').where('role', isEqualTo: Roles.volunteer)),
      localBodies: await store.count(store.col('local_bodies')),
      godowns: await store.count(store.col('godowns')),
      pendingVerification: await store.count(store.col('citizen_requests').where('status', whereIn: ['pending', 'under_review'])),
      activeShipments: await store.count(store.col('shipments').where('status', whereIn: ['reserved', 'packing', 'packed', 'dispatched', 'in_transit', 'arrived'])),
    );
  }

  @override
  Widget build(BuildContext context) => AsyncView(
        load: _load,
        builder: (context, data, reload) {
          final cohorts = [
            for (final summary in data.summaries.values)
              for (final c in (summary['cohorts'] as List? ?? const [])) Cohort.fromMap(Map<String, dynamic>.from(c)),
          ];
          int people(bool Function(Cohort) test) => cohorts.where(test).fold(0, (t, c) => t + c.count);
          final stock = <String, num>{};
          for (final batch in data.batches.values) {
            stock[batch['itemId']] = (stock[batch['itemId']] ?? 0) + (batch['available'] as num);
          }
          final low = data.items.entries.where((e) => (stock[e.key] ?? 0) < (e.value['minStock'] ?? 0)).toList();
          num display(String? unit, num quantity) => unit == 'pcs' ? quantity : (quantity / 1000).round();
          String itemLabel(String id) => '${data.items[id]?['name'] ?? id} (${switch (data.items[id]?['unit']) { 'g' => 'kg', 'ml' => 'L', _ => 'pcs' }})';
          final food = <String, num>{};
          for (final d in data.distributions.values) {
            food[itemLabel(d['itemId'])] = (food[itemLabel(d['itemId'])] ?? 0) + display(d['unit'], d['quantity']);
          }
          final statuses = <String, num>{};
          for (final r in data.supply.values) {
            final label = requestStatusLabels[r['status']] ?? r['status'];
            statuses[label] = (statuses[label] ?? 0) + 1;
          }
          return ListView(padding: const EdgeInsets.all(12), children: [
            StatList('Needs attention', [
              Stat('Pending verification', data.pendingVerification, Icons.pending_actions, color: AppColors.pending, onTap: () => push(context, const VerificationScreen())),
              Stat('Pending supply requests', data.supply.values.where((r) => ['pending', 'under_review'].contains(r['status'])).length, Icons.assignment, color: AppColors.pending),
              Stat('Low-stock items', low.length, Icons.warning_amber, color: low.isEmpty ? AppColors.success : AppColors.critical),
              Stat('Active shipments', data.activeShipments, Icons.local_shipping),
            ]),
            StatList('People', [
              Stat('Registered citizens', data.citizens, Icons.people),
              Stat('Camp occupants', data.camps.values.fold<num>(0, (t, c) => t + (c['occupancy'] ?? 0)), Icons.groups),
              Stat('Volunteers', data.volunteers, Icons.volunteer_activism),
            ]),
            StatList('Facilities', [
              Stat('Active relief camps', data.camps.values.where((c) => ['active', 'full'].contains(c['status'])).length, Icons.cabin),
              Stat('Local bodies', data.localBodies, Icons.location_city),
              Stat('Godowns', data.godowns, Icons.warehouse),
            ]),
            if (low.isNotEmpty) ...[
              const SectionTitle('Low stock'),
              for (final item in low) Card(child: ListTile(leading: const Icon(Icons.warning_amber, color: AppColors.critical), title: Text(item.value['name']))),
            ],
            BarSummary('Camp population by age', {for (final e in ageCategoryLabels.entries) e.value: people((c) => c.ageCategory == e.key)}),
            BarSummary('Vulnerable and health groups', {for (final e in vulnerabilityLabels.entries) e.value: people((c) => c.flags.contains(e.key))}),
            BarSummary('Camp occupancy', {for (final c in data.camps.values) '${c['name']}': c['occupancy'] ?? 0}),
            BarSummary('Food distributed', food),
            BarSummary('Supply request status', statuses),
            BarSummary('Available inventory', {for (final e in stock.entries) itemLabel(e.key): display(data.items[e.key]?['unit'], e.value)}),
          ]);
        },
      );
}

class _Overview {
  _Overview({
    required this.camps,
    required this.summaries,
    required this.items,
    required this.batches,
    required this.distributions,
    required this.supply,
    required this.citizens,
    required this.volunteers,
    required this.localBodies,
    required this.godowns,
    required this.pendingVerification,
    required this.activeShipments,
  });

  final Map<String, Json> camps, summaries, items, batches, distributions, supply;
  final int citizens, volunteers, localBodies, godowns, pendingVerification, activeShipments;
}
