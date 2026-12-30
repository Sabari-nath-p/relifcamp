import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/utils/format.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';

class Report {
  const Report(this.title, this.collection, this.columns, {this.dateField, this.where});

  final String title;
  final String collection;
  final Map<String, String Function(Json row, Lookup lookup)> columns;
  final String? dateField;
  final bool Function(Json row)? where;
}

class Lookup {
  Lookup(this.camps, this.bodies, this.godowns);

  final Map<String, Json> camps;
  final Map<String, Json> bodies;
  final Map<String, Json> godowns;

  String camp(Object? id) => '${camps[id]?['name'] ?? id ?? ''}';
  String body(Object? id) => '${bodies[id]?['name'] ?? ''}';
  String godown(Object? id) => '${godowns[id]?['name'] ?? ''}';
}

String _q(Json r, String field) => formatQuantity(r[field] ?? 0, r['unit']);

final reports = <Report>[
  Report('Citizen registration', 'citizens', {
    'Citizen ID': (r, l) => r['id'],
    'Name': (r, l) => r['fullName'],
    'District': (r, l) => r['district'] ?? '',
    'Local body': (r, l) => l.body(r['localBodyId']),
    'Household': (r, l) => r['householdId'] ?? '',
    'Registered': (r, l) => formatDate(r['createdAt']),
  }, dateField: 'createdAt'),
  Report('Camp occupancy', 'camps', {
    'Camp': (r, l) => r['name'],
    'District': (r, l) => r['district'] ?? '',
    'Occupancy': (r, l) => '${r['occupancy']}',
    'Capacity': (r, l) => '${r['maxCapacity']}',
    'Status': (r, l) => r['status'],
  }),
  Report('Vulnerable population', 'camp_demand_summaries', {
    'Camp': (r, l) => l.camp(r['campId']),
    'Population': (r, l) => '${r['population'] ?? 0}',
    'Vulnerable': (r, l) => '${r['vulnerable'] ?? 0}',
    'Provisional': (r, l) => '${r['provisional'] ?? 0}',
  }),
  Report('Food allocation', 'allocation_items', {
    'Date': (r, l) => formatDate(r['createdAt']),
    'Camp': (r, l) => r['campName'],
    'Godown': (r, l) => l.godown(r['godownId']),
    'Item': (r, l) => r['itemName'],
    'Quantity': (r, l) => _q(r, 'quantity'),
    'Status': (r, l) => r['status'],
    'Override reason': (r, l) => r['overrideReason'] ?? '',
  }, dateField: 'createdAt'),
  Report('Inventory movement', 'stock_transactions', {
    'Date': (r, l) => formatDateTime(r['createdAt']),
    'Godown': (r, l) => l.godown(r['godownId']),
    'Item': (r, l) => r['itemName'],
    'Type': (r, l) => r['type'],
    'Quantity': (r, l) => _q(r, 'quantity'),
    'Remarks': (r, l) => r['remarks'] ?? '',
  }, dateField: 'createdAt'),
  Report('Supply delivery', 'shipments', {
    'Created': (r, l) => formatDate(r['createdAt']),
    'Godown': (r, l) => r['godownName'],
    'Camp': (r, l) => r['campName'],
    'Stage': (r, l) => r['status'],
    'Vehicle': (r, l) => r['vehicleNumber'],
    'Received': (r, l) => formatDate(r['receivedAt']),
    'Discrepancy': (r, l) => r['hasDiscrepancy'] == true ? 'Yes' : 'No',
  }, dateField: 'createdAt'),
  Report('Camp admission history', 'camp_members', {
    'Name': (r, l) => r['name'],
    'Camp': (r, l) => r['campName'],
    'Admitted': (r, l) => formatDate(r['admittedAt']),
    'Left': (r, l) => formatDate(r['dischargedAt']),
    'Status': (r, l) => r['status'],
  }, dateField: 'admittedAt'),
  Report('Pending supply requests', 'supply_requests', {
    'Date': (r, l) => formatDate(r['createdAt']),
    'Camp': (r, l) => r['campName'],
    'Urgency': (r, l) => r['urgency'],
    'Status': (r, l) => r['status'],
    'Items': (r, l) => (r['items'] as List).map((i) => '${i['name']} ${formatQuantity(i['quantity'], i['unit'])}').join('; '),
  }, dateField: 'createdAt', where: (r) => ['pending', 'under_review', 'partially_allocated'].contains(r['status'])),
];

String toCsv(List<List<String>> rows) => rows
    .map((row) => row.map((cell) {
          final safe = RegExp(r'^[=+\-@]').hasMatch(cell) && num.tryParse(cell.split(' ').first) == null ? "'$cell" : cell;
          return '"${safe.replaceAll('"', '""')}"';
        }).join(','))
    .join('\n');

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  Report _report = reports.first;
  DateTimeRange? _range;
  String _district = '', _body = '', _camp = '', _godown = '';
  List<List<String>>? _rows;

  Future<Lookup> _lookup() async => Lookup(await store.map(store.col('camps')), await store.map(store.col('local_bodies')), await store.map(store.col('godowns')));

  bool _matches(Json row, Lookup lookup) {
    if (_report.where != null && !_report.where!(row)) return false;
    final campId = _report.collection == 'camps' ? row['id'] : row['campId'] ?? row['currentCampId'];
    final camp = lookup.camps[campId];
    final district = row['district'] ?? camp?['district'] ?? lookup.godowns[row['godownId']]?['district'];
    final body = row['localBodyId'] ?? camp?['localBodyId'] ?? lookup.godowns[row['godownId']]?['localBodyId'];
    if (_district.isNotEmpty && district != _district) return false;
    if (_body.isNotEmpty && body != _body) return false;
    if (_camp.isNotEmpty && campId != _camp) return false;
    if (_godown.isNotEmpty && row['godownId'] != _godown) return false;
    if (_range != null && _report.dateField != null) {
      final date = toDate(row[_report.dateField]);
      if (date == null || date.isBefore(_range!.start) || !date.isBefore(_range!.end.add(const Duration(days: 1)))) return false;
    }
    return true;
  }

  Future<void> _generate(Lookup lookup) async {
    await runAction(context, () async {
      final docs = await store.map(store.col(_report.collection));
      final rows = [
        for (final entry in docs.entries)
          if (_matches({'id': entry.key, ...entry.value}, lookup))
            [for (final column in _report.columns.values) column({'id': entry.key, ...entry.value}, lookup)],
      ];
      setState(() => _rows = rows);
    }, success: 'Report ready');
  }

  Widget _picker(String label, Map<String, String> options, String value, ValueChanged<String> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: value,
          decoration: InputDecoration(labelText: label),
          items: [const DropdownMenuItem(value: '', child: Text('All')), for (final o in options.entries) DropdownMenuItem(value: o.key, child: Text(o.value))],
          onChanged: (v) => setState(() {
            onChanged(v ?? '');
            _rows = null;
          }),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reports')),
        body: AsyncView(
          load: _lookup,
          builder: (context, lookup, reload) {
            Map<String, String> named(Map<String, Json> source) => {for (final e in source.entries) e.key: '${e.value['name']}'};
            final districts = {for (final c in lookup.bodies.values) '${c['district']}': '${c['district']}'};
            return ListView(padding: const EdgeInsets.all(12), children: [
              DropdownButtonFormField<Report>(
                isExpanded: true,
                initialValue: _report,
                decoration: const InputDecoration(labelText: 'Report'),
                items: [for (final r in reports) DropdownMenuItem(value: r, child: Text(r.title))],
                onChanged: (r) => setState(() {
                  _report = r!;
                  _rows = null;
                }),
              ),
              const SizedBox(height: 8),
              _picker('District', districts, _district, (v) => _district = v),
              _picker('Local body', named(lookup.bodies), _body, (v) => _body = v),
              _picker('Camp', named(lookup.camps), _camp, (v) => _camp = v),
              _picker('Godown', named(lookup.godowns), _godown, (v) => _godown = v),
              if (_report.dateField != null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.date_range),
                  label: Text(_range == null ? 'All dates' : '${formatDate(_range!.start)} - ${formatDate(_range!.end)}'),
                  onPressed: () async {
                    final picked = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: _range);
                    setState(() {
                      _range = picked;
                      _rows = null;
                    });
                  },
                ),
              const SizedBox(height: 8),
              FilledButton(onPressed: () => _generate(lookup), child: const Text('Generate')),
              if (_rows != null) ...[
                SectionTitle('${_rows!.length} record(s)'),
                if (_rows!.isNotEmpty) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.share),
                    label: const Text('Share CSV'),
                    onPressed: () => SharePlus.instance.share(ShareParams(text: toCsv([_report.columns.keys.toList(), ..._rows!]), subject: _report.title)),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: [for (final name in _report.columns.keys) DataColumn(label: Text(name))],
                      rows: [for (final row in _rows!.take(200)) DataRow(cells: [for (final cell in row) DataCell(Text(cell))])],
                    ),
                  ),
                  if (_rows!.length > 200) const Text('First 200 rows shown. The CSV contains all rows.'),
                ],
              ],
            ]);
          },
        ),
      );
}
