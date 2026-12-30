import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import '../../models/allocation_models.dart';
import '../demand_service.dart';
import 'inventory_operations.dart';
import 'operation.dart';
import 'summary.dart';

const openRequestStatuses = ['pending', 'under_review', 'partially_allocated'];

mixin AllocationOperations on InventoryOperations {
  Future<Json> approveAllocation(Json data) async {
    requireRole([Roles.admin, Roles.godown]);
    final godownId = documentId(data, 'godownId');
    requireGodown(godownId);
    final days = whole(data['periodDays'], 'periodDays', min: 1);
    if (days > 30) fail('The distribution period is limited to 30 days');
    final expectedDelivery = text(data, 'expectedDelivery', max: 10);
    if (DateTime.tryParse(expectedDelivery) == null || expectedDelivery.compareTo(isoDate(DateTime.now())) < 0) fail('Choose a delivery date from today onwards');
    final method = data['method'] == 'model' ? 'model' : 'baseline';
    final modelVersion = text(data, 'modelVersion', max: 20);
    final lines = [
      for (final line in jsonList(data['lines']))
        {
          'campId': documentId(line, 'campId'),
          'itemId': documentId(line, 'itemId'),
          'quantity': whole(line['quantity'], 'quantity'),
          'recommended': whole(line['recommended'], 'recommended'),
          'sourceVersion': whole(line['sourceVersion'], 'sourceVersion'),
          'score': ((line['score'] as num?) ?? 0).clamp(0, 100),
          'explanation': text(line, 'explanation', required: false, max: 1000),
          'overrideReason': text(line, 'overrideReason', required: line['quantity'] != line['recommended']),
        },
    ];
    if (lines.isEmpty || lines.length > 100) fail('Nothing to allocate');
    if (lines.map((l) => '${l['campId']}/${l['itemId']}').toSet().length != lines.length) fail('Duplicate allocation line');
    if (!lines.any((l) => (l['quantity'] as int) > 0)) fail('Allocate at least one package');
    final campIds = lines.map((l) => l['campId'] as String).toSet().toList();
    final itemIds = lines.map((l) => l['itemId'] as String).toSet().toList();

    final rules = (await db.collection('nutrition_rules').get()).docs.map((d) => NutritionRule.fromMap(d.data())).toList();
    final batchIds = <String, List<String>>{
      for (final itemId in itemIds)
        itemId: await ids(db.collection('stock_batches').where('godownId', isEqualTo: godownId).where('itemId', isEqualTo: itemId)),
    };
    final requestIds = <String>[
      for (final campId in campIds) ...await ids(db.collection('supply_requests').where('campId', isEqualTo: campId).where('status', whereIn: openRequestStatuses)),
    ];
    if (method == 'model' && actor.role == Roles.admin) {
      final approved = (await db.doc('model_metadata/$modelVersion').get()).data();
      if (approved?['status'] != 'approved') fail('This model version is not approved');
    }

    final result = await once('allocate', data, (tx) async {
      final godown = await tx.get('godowns/$godownId');
      if (godown?['status'] != 'active') fail('The godown is not active');
      if (method == 'model') {
        final approved = await tx.get('model_metadata/$modelVersion');
        if (approved?['status'] != 'approved') fail('This model version is not approved');
      }
      final items = <String, Json>{for (final id in itemIds) id: await tx.get('items/$id') ?? fail('An item no longer exists')};
      final camps = <String, Json>{for (final id in campIds) id: await tx.get('camps/$id') ?? fail('A camp no longer exists')};
      final summaries = <String, Json>{for (final id in campIds) id: summaryOf(await tx.get('camp_demand_summaries/$id'), id)};
      final inventory = <String, Json?>{
        for (final line in lines) '${line['campId']}_${line['itemId']}': await tx.get('camp_inventory/${line['campId']}_${line['itemId']}'),
      };
      final batches = <String, List<(String, Json)>>{};
      for (final itemId in itemIds) {
        final list = <(String, Json)>[];
        for (final id in batchIds[itemId]!) {
          final batch = await tx.get('stock_batches/$id');
          final expiry = '${batch?['expiryDate'] ?? ''}';
          if (batch != null && (expiry.isEmpty || expiry.compareTo(expectedDelivery) >= 0)) list.add((id, batch));
        }
        String order((String, Json) b) => '${'${b.$2['expiryDate'] ?? ''}'.isEmpty ? '9999' : b.$2['expiryDate']}|${b.$1}';
        list.sort((a, b) => order(a).compareTo(order(b)));
        batches[itemId] = list;
      }
      final requests = <String, Json>{for (final id in requestIds) id: await tx.get('supply_requests/$id') ?? {}};

      for (final line in lines) {
        final campId = line['campId'] as String;
        final itemId = line['itemId'] as String;
        final item = items[itemId]!;
        final camp = camps[campId]!;
        final summary = summaries[campId]!;
        if (item['status'] != 'active') fail('${item['name']} is no longer active');
        if (!['active', 'full'].contains(camp['status'])) fail('${camp['name']} is not active');
        if (summary['version'] != line['sourceVersion']) fail('${camp['name']} changed since the preview. Generate a new preview.');
        final size = (item['packageSize'] as num).toInt();
        final quantity = line['quantity'] as int;
        if (quantity % size != 0) fail('${item['name']} must be allocated in whole packages');
        final gross = const DemandService()
            .calculate(cohorts: jsonList(summary['cohorts']).map(Cohort.fromMap), item: Item.fromMap(itemId, item), rules: rules, days: days)
            .gross;
        final held = (inventory['${campId}_$itemId']?['quantity'] as num? ?? 0).toInt();
        final incoming = ((summary['incoming'] as Map)[itemId] as num? ?? 0).toInt();
        final net = (gross - held - incoming).clamp(0, 1 << 53);
        if (quantity > (net + size - 1) ~/ size * size) fail('${item['name']} exceeds the remaining need of ${camp['name']}. Generate a new preview.');
      }

      final allocationId = tx.newId('allocations');
      final balances = <String, ({int available, int reserved, int taken})>{};
      final picks = <int, List<Json>>{};
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        var needed = line['quantity'] as int;
        if (needed == 0) continue;
        final item = items[line['itemId']]!;
        final size = (item['packageSize'] as num).toInt();
        picks[index] = [];
        for (final (id, batch) in batches[line['itemId']]!) {
          final balance = balances[id] ?? (available: (batch['available'] as num).toInt(), reserved: (batch['reserved'] as num).toInt(), taken: 0);
          final usable = balance.available - balance.available % size;
          final take = needed < usable ? needed : usable;
          if (take <= 0) continue;
          balances[id] = (available: balance.available - take, reserved: balance.reserved + take, taken: balance.taken + take);
          picks[index]!.add({'batchId': id, 'quantity': take, 'expiryDate': batch['expiryDate'] ?? ''});
          needed -= take;
          if (needed == 0) break;
        }
        if (needed > 0) fail('Not enough ${item['name']} in stock. Generate a new preview.');
      }

      for (var index = 0; index < lines.length; index++) {
        if (picks[index] == null) continue;
        final line = lines[index];
        final item = items[line['itemId']]!;
        tx.set('allocation_items/${tx.newId('allocation_items')}', {
          'allocationId': allocationId,
          'godownId': godownId,
          'campId': line['campId'],
          'campName': camps[line['campId']]!['name'],
          'itemId': line['itemId'],
          'itemName': item['name'],
          'unit': item['unit'],
          'packageSize': item['packageSize'],
          'quantity': line['quantity'],
          'recommended': line['recommended'],
          'score': line['score'],
          'explanation': line['explanation'],
          'overrideReason': line['overrideReason'],
          'batches': picks[index],
          'shipmentId': null,
          ...created('reserved'),
        });
      }
      for (final list in batches.values) {
        for (final (id, batch) in list) {
          final balance = balances[id];
          if (balance == null) continue;
          tx.update('stock_batches/$id', {'available': balance.available, 'reserved': balance.reserved, ...updated()});
          movement(tx, batch, id, 'reserve', -balance.taken);
        }
      }

      final remaining = {for (final line in lines) '${line['campId']}/${line['itemId']}': line['quantity'] as int};
      for (final entry in requests.entries) {
        if (!openRequestStatuses.contains(entry.value['status'])) continue;
        var changed = false;
        final requested = jsonList(entry.value['items']).map((r) {
          final key = '${entry.value['campId']}/${r['itemId']}';
          final open = (r['quantity'] as num).toInt() - (r['allocated'] as num).toInt();
          final take = (remaining[key] ?? 0) < open ? (remaining[key] ?? 0) : open;
          if (take <= 0) return r;
          remaining[key] = remaining[key]! - take;
          changed = true;
          return {...r, 'allocated': (r['allocated'] as num).toInt() + take};
        }).toList();
        if (!changed) continue;
        final complete = requested.every((r) => (r['allocated'] as num) >= (r['quantity'] as num));
        tx.update('supply_requests/${entry.key}', {'items': requested, 'status': complete ? 'allocated' : 'partially_allocated', ...updated()});
      }

      for (final campId in campIds) {
        final changes = {for (final l in lines) if (l['campId'] == campId) l['itemId'] as String: l['quantity'] as int};
        writeSummary(tx, adjustIncoming(summaries[campId]!, changes));
        if (changes.values.any((q) => q > 0)) {
          notify(tx, 'camp:$campId', 'Supplies allocated', 'Supplies were allocated to ${camps[campId]!['name']}.', 'supplies', allocationId);
        }
      }
      tx.set('allocations/$allocationId', {
        'godownId': godownId,
        'godownName': godown!['name'],
        'campIds': campIds.where((c) => lines.any((l) => l['campId'] == c && (l['quantity'] as int) > 0)).toList(),
        'periodDays': days,
        'expectedDelivery': expectedDelivery,
        'method': method,
        'modelVersion': modelVersion,
        'decisions': [
          for (final l in lines) {...l, 'campName': camps[l['campId']]!['name'], 'itemName': items[l['itemId']]!['name'], 'unit': items[l['itemId']]!['unit']},
        ],
        ...created('approved'),
      });
      audit(tx, 'allocation.approve', 'allocations/$allocationId', {'lines': lines.length});
      return {'allocationId': allocationId};
    });
    await warnLowStock(godownId, itemIds);
    return result;
  }
}
