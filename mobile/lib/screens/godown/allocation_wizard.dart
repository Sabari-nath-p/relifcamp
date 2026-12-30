import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../forms/form_page.dart';
import '../../models/allocation_models.dart';
import '../../services/allocation_service.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/priority_model_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../shared/shipment_screens.dart';

final priorityModel = PriorityModelService();

class AllocateTab extends StatelessWidget {
  const AllocateTab({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.auto_graph),
          label: const Text('New allocation'),
          onPressed: () => push(context, const AllocationWizard()),
        ),
        body: const AllocationHistory(),
      );
}

class AllocationHistory extends StatelessWidget {
  const AllocationHistory({super.key});

  @override
  Widget build(BuildContext context) => QueryList(
        query: scopedToRole('allocations'),
        sort: newestFirst,
        searchText: (d) => '${d['godownName']} ${(d['decisions'] as List).map((l) => '${l['campName']} ${l['itemName']}').join(' ')}',
        emptyText: 'No allocations yet',
        itemBuilder: (context, id, d) => Card(
          child: ExpansionTile(
            title: Text('${d['godownName']} · ${formatDate(d['createdAt'])}'),
            subtitle: Text('${d['periodDays']} day period · ${d['method'] == 'model' ? 'Model ${d['modelVersion']}' : 'Formula'} scoring'),
            trailing: StatusChip(d['status']),
            children: [
              for (final line in d['decisions'] as List)
                ListTile(
                  dense: true,
                  title: Text('${line['campName']} · ${line['itemName']}'),
                  subtitle: Text([
                    'Score ${(line['score'] as num).toStringAsFixed(1)} · recommended ${formatQuantity(line['recommended'], line['unit'])}',
                    '${line['explanation']}',
                    if ('${line['overrideReason']}'.isNotEmpty) 'Manual change: ${line['overrideReason']}',
                  ].join('\n')),
                  trailing: Text(formatQuantity(line['quantity'], line['unit'])),
                ),
            ],
          ),
        ),
      );
}

class AllocationWizard extends StatefulWidget {
  const AllocationWizard({super.key});

  @override
  State<AllocationWizard> createState() => _AllocationWizardState();
}

class _Setup {
  _Setup(this.godowns, this.items, this.camps, this.stock);

  final Map<String, String> godowns;
  final List<Item> items;
  final List<CampContext> camps;
  final Map<String, List<StockBatch>> stock;
}

class _AllocationWizardState extends State<AllocationWizard> {
  final _allocator = AllocationService(priorityModel);
  final _itemIds = <String>{};
  final _campIds = <String>{};
  String? _godownId;
  int _step = 0;
  int _days = 3;
  DateTime _delivery = DateTime.now().add(const Duration(days: 1));
  List<AllocationLine>? _lines;
  Map<String, Item> _itemsById = {};
  Map<String, List<StockBatch>> _batches = {};
  String _requestId = '';
  bool _stale = false;

  Future<_Setup> _load() async {
    await priorityModel.initialize();
    final godowns = await store.names('godowns', query: store.col('godowns').where('status', isEqualTo: 'active'));
    if (session.role == Roles.godown) godowns.removeWhere((id, _) => !session.godownIds.contains(id));
    _godownId ??= godowns.keys.firstOrNull;
    final camps = await store.map(store.col('camps').where('status', whereIn: ['active', 'full']));
    final stock = <String, List<StockBatch>>{};
    if (_godownId != null) {
      final batches = await store.map(store.col('stock_batches').where('godownId', isEqualTo: _godownId));
      for (final entry in batches.entries) {
        stock.putIfAbsent(entry.value['itemId'], () => []).add(StockBatch(id: entry.key, available: (entry.value['available'] as num).toInt(), expiry: toDate(entry.value['expiryDate'])));
      }
    }
    return _Setup(godowns, await store.activeItems(), [for (final e in camps.entries) CampContext(e.key, e.value, const {})], stock);
  }

  int _available(_Setup setup, Item item) =>
      _allocator.usableBatches(setup.stock[item.id] ?? const [], item.packageSize, _delivery).fold(0, (t, b) => t + b.available ~/ item.packageSize * item.packageSize);

  Future<void> _generate(_Setup setup) async {
    await runAction(context, () async {
      final items = setup.items.where((i) => _itemIds.contains(i.id)).toList();
      final inputs = await store.loadAllocationInputs(godownId: _godownId!, items: items, camps: setup.camps.where((c) => _campIds.contains(c.id)).toList(), days: _days);
      final lines = [
        for (final item in items)
          ..._allocator.allocate(item: item, camps: inputs.demands[item.id]!, batches: inputs.batches[item.id]!, expectedDelivery: _delivery, weights: inputs.weights ?? defaultWeights),
      ];
      setState(() {
        _lines = lines;
        _itemsById = {for (final i in items) i.id: i};
        _batches = inputs.batches;
        _stale = inputs.fromCache;
        _requestId = store.newRequestId();
        _step = 3;
      });
    }, success: 'Recommendation ready');
  }

  Future<void> _adjust(AllocationLine line) async {
    final item = _itemsById[line.itemId]!;
    await push(
      context,
      FormPage(
        title: '${line.demand.campName}: ${item.name}',
        submitLabel: 'Apply',
        success: 'Quantity changed',
        initial: {'packages': line.quantity ~/ item.packageSize, 'reason': line.overrideReason},
        fields: [
          FieldSpec('packages', 'Packages of ${formatQuantity(item.packageSize, item.unit)}', type: FieldType.integer, required: true),
          const FieldSpec('reason', 'Reason for the change', required: true),
        ],
        onSubmit: (values) async {
          final quantity = (values['packages'] as int) * item.packageSize;
          final cap = (line.demand.netDemand + item.packageSize - 1) ~/ item.packageSize * item.packageSize;
          if (quantity < 0 || quantity > cap) throw StateError('Enter between 0 and ${cap ~/ item.packageSize} packages');
          final others = _lines!.where((l) => l.itemId == item.id && l != line).fold(0, (t, l) => t + l.quantity);
          final usable = _allocator.usableBatches(_batches[item.id]!, item.packageSize, _delivery);
          final supply = usable.fold(0, (t, b) => t + b.available ~/ item.packageSize * item.packageSize);
          if (others + quantity > supply) throw StateError('Only ${formatQuantity(supply - others, item.unit)} is still unassigned');
          setState(() {
            line.quantity = quantity;
            line.overrideReason = quantity == line.recommended ? '' : values['reason'];
            final remaining = {for (final b in usable) b.id: b.available ~/ item.packageSize};
            for (final l in _lines!.where((l) => l.itemId == item.id)) {
              l.batches = _allocator.pickForQuantity(usable, remaining, l.quantity, item.packageSize);
            }
          });
        },
      ),
    );
  }

  Future<void> _approve() async {
    final lines = _lines!;
    final total = lines.where((l) => l.quantity > 0).length;
    if (total == 0) {
      showMessage(context, 'Nothing to allocate');
      return;
    }
    if (!await confirm(context, 'Approve allocation', 'Reserve stock for $total allocation line(s)? Nothing is dispatched until you create a shipment.') || !mounted) return;
    final ok = await runAction(context, () async {
      await store.call('approveAllocation', {
        'requestId': _requestId,
        'godownId': _godownId,
        'periodDays': _days,
        'expectedDelivery': isoDate(_delivery),
        'method': lines.first.scoringMethod,
        'modelVersion': priorityModel.modelVersion,
        'lines': [
          for (final line in lines)
            {
              'campId': line.demand.campId,
              'itemId': line.itemId,
              'quantity': line.quantity,
              'recommended': line.recommended,
              'sourceVersion': line.demand.sourceVersion,
              'score': line.score,
              'explanation': line.explanation,
              'overrideReason': line.overrideReason,
            },
        ],
      });
    }, success: 'Allocation approved and stock reserved');
    if (ok && mounted) Navigator.pop(context);
  }

  Widget _results(_Setup setup) {
    final lines = _lines;
    if (lines == null) return const EmptyState('Generate a recommendation first');
    final method = lines.isEmpty ? null : lines.first.scoringMethod;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_stale)
        const Card(child: ListTile(leading: Icon(Icons.cloud_off, color: AppColors.critical), title: Text('Stale/offline preview'), subtitle: Text('Reconnect and regenerate before approving.'))),
      if (method != null)
        Card(
          child: ListTile(
            leading: Icon(method == 'model' ? Icons.memory : Icons.calculate),
            title: Text(method == 'model' ? 'Scored by on-device model ${priorityModel.modelVersion}' : 'Scored by the fallback formula'),
            subtitle: method == 'model' ? null : Text(priorityModel.failure == null ? 'Administrator weights differ from the model training policy.' : 'Model unavailable on this device.'),
          ),
        ),
      for (final item in _itemsById.values) ...[
        SectionTitle(item.name),
        if (!lines.any((l) => l.itemId == item.id))
          const Card(child: ListTile(title: Text('No remaining need in the selected camps'))),
        for (final line in lines.where((l) => l.itemId == item.id))
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(line.demand.campName, style: const TextStyle(fontWeight: FontWeight.w700))),
                  StatusChip(line.score >= 60 ? 'critical' : line.score >= 35 ? 'high' : 'normal', label: 'Priority ${line.score.toStringAsFixed(1)}'),
                ]),
                Text('Population ${line.demand.population} · vulnerable ${line.demand.vulnerablePopulation}'),
                Text('Existing ${formatQuantity(line.demand.campStock, item.unit)} · incoming ${formatQuantity(line.demand.incoming, item.unit)}'),
                Text('Estimated demand ${formatQuantity(line.demand.grossDemand, item.unit)}'),
                const Divider(),
                Text('Allocate ${formatPackages(line.quantity, item.unit, item.packageSize)}', style: Theme.of(context).textTheme.titleMedium),
                LinearProgressIndicator(value: line.coverage / 100, color: line.coverage >= 100 ? AppColors.success : AppColors.pending),
                Text('Coverage ${line.coverage.toStringAsFixed(0)}% · shortage ${formatQuantity(line.shortage, item.unit)}'),
                if (line.batches.isNotEmpty) Text('Batches (first expiry first): ${line.batches.length}'),
                const SizedBox(height: 4),
                Text(line.explanation, style: const TextStyle(color: AppColors.neutral)),
                if (line.overrideReason.isNotEmpty) Text('Manual change: ${line.overrideReason}', style: const TextStyle(color: AppColors.pending)),
                Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => _adjust(line), child: const Text('Adjust'))),
              ]),
            ),
          ),
      ],
    ]);
  }

  void _invalidate(VoidCallback change) => setState(() {
        change();
        _lines = null;
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('New allocation')),
        bottomNavigationBar: _step != 3 || _lines == null
            ? null
            : BottomActions([FilledButton(onPressed: _stale || _lines!.isEmpty ? null : _approve, child: const Text('Validate, approve and reserve'))]),
        body: AsyncView(
          load: _load,
          builder: (context, setup, reload) => Stepper(
            currentStep: _step,
            onStepTapped: (step) => setState(() => _step = step),
            controlsBuilder: (context, details) {
              if (_step == 3) return const SizedBox.shrink();
              final ready = switch (_step) { 0 => _godownId != null && _itemIds.isNotEmpty, 1 => _campIds.isNotEmpty, _ => _itemIds.isNotEmpty && _campIds.isNotEmpty };
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FilledButton(
                  onPressed: !ready ? null : (_step == 2 ? () => _generate(setup) : () => setState(() => _step++)),
                  child: Text(_step == 2 ? 'Generate recommendation' : 'Next'),
                ),
              );
            },
            steps: [
              Step(
                title: const Text('Items and stock'),
                isActive: _step >= 0,
                content: Column(children: [
                  if (setup.godowns.isEmpty) const Text('No active godown is assigned to you'),
                  if (setup.godowns.length > 1)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _godownId,
                      decoration: const InputDecoration(labelText: 'Source godown'),
                      items: [for (final g in setup.godowns.entries) DropdownMenuItem(value: g.key, child: Text(g.value))],
                      onChanged: (v) {
                        _invalidate(() {
                          _godownId = v;
                          _itemIds.clear();
                        });
                        reload();
                      },
                    ),
                  for (final item in setup.items)
                    if (_available(setup, item) > 0)
                      CheckboxListTile(
                        title: Text(item.name),
                        subtitle: Text('Available ${formatPackages(_available(setup, item), item.unit, item.packageSize)}'),
                        value: _itemIds.contains(item.id),
                        onChanged: (on) => _invalidate(() => on == true ? _itemIds.add(item.id) : _itemIds.remove(item.id)),
                      ),
                ]),
              ),
              Step(
                title: const Text('Relief camps'),
                isActive: _step >= 1,
                content: Column(children: [
                  for (final camp in setup.camps)
                    CheckboxListTile(
                      title: Text(camp.camp['name']),
                      subtitle: Text('${camp.camp['occupancy']} occupants'),
                      value: _campIds.contains(camp.id),
                      onChanged: (on) => _invalidate(() => on == true ? _campIds.add(camp.id) : _campIds.remove(camp.id)),
                    ),
                ]),
              ),
              Step(
                title: const Text('Distribution period'),
                isActive: _step >= 2,
                content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$_days day(s) of supply'),
                  Slider(value: _days.toDouble(), min: 1, max: 30, divisions: 29, label: '$_days', onChanged: (v) => _invalidate(() => _days = v.round())),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today),
                    label: Text('Expected delivery ${formatDate(_delivery)}'),
                    onPressed: () async {
                      final picked = await showDatePicker(context: context, initialDate: _delivery, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 60)));
                      if (picked != null) _invalidate(() => _delivery = picked);
                    },
                  ),
                ]),
              ),
              Step(title: const Text('Review and approve'), isActive: _step >= 3, content: _results(setup)),
            ],
          ),
        ),
      );
}
