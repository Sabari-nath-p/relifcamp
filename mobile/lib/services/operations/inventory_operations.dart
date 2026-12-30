import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import 'operation.dart';
import 'summary.dart';

mixin InventoryOperations on OperationBase {
  void movement(Tx tx, Json batch, String batchId, String type, int quantity, [String remarks = '']) {
    tx.set('stock_transactions/${tx.newId('stock_transactions')}', {
      'godownId': batch['godownId'],
      'itemId': batch['itemId'],
      'itemName': batch['itemName'],
      'unit': batch['unit'],
      'batchId': batchId,
      'type': type,
      'quantity': quantity,
      'remarks': remarks,
      ...created('recorded'),
    });
  }

  Future<void> warnLowStock(String godownId, Iterable<String> itemIds) async {
    for (final itemId in itemIds.toSet()) {
      final item = (await db.doc('items/$itemId').get()).data();
      final batches = await db.collection('stock_batches').where('godownId', isEqualTo: godownId).where('itemId', isEqualTo: itemId).get();
      final available = batches.docs.fold<num>(0, (total, d) => total + (d['available'] as num));
      if (item == null || available >= (item['minStock'] as num? ?? 0)) continue;
      final manager = (await db.doc('godowns/$godownId').get()).data()?['managerId'];
      await transaction((tx) async {
        for (final audience in ['role:admin', if (manager != null) 'uid:$manager']) {
          notify(tx, audience, 'Low stock', '${item['name']} is below its minimum level.', 'inventory', itemId);
        }
      });
    }
  }

  Future<Json> stockOperation(Json data) async {
    requireRole([Roles.admin, Roles.godown]);
    final type = choice(data, 'type', ['add', 'adjust', 'damaged', 'expired']);
    final godownId = documentId(data, 'godownId');
    requireGodown(godownId);
    final packages = whole(data['packages'], 'packages', min: type == 'adjust' ? -1000000 : 1);
    if (packages == 0 || packages.abs() > 1000000) fail('Invalid packages');
    String? itemId;
    final result = await once('stock', data, (tx) async {
      if (type == 'add') {
        itemId = documentId(data, 'itemId');
        final item = await tx.get('items/$itemId');
        final godown = await tx.get('godowns/$godownId');
        if (item == null || item['status'] != 'active' || godown?['status'] != 'active') fail('Item or godown is not active');
        final quantity = packages * (item['packageSize'] as num).toInt();
        final batchId = tx.newId('stock_batches');
        final batch = {
          'itemId': itemId,
          'itemName': item['name'],
          'unit': item['unit'],
          'packageSize': item['packageSize'],
          'godownId': godownId,
          'quantity': quantity,
          'available': quantity,
          'reserved': 0,
          'manufacturingDate': text(data, 'manufacturingDate', required: false, max: 10),
          'expiryDate': text(data, 'expiryDate', required: item['perishable'] == true, max: 10),
          'receivedDate': isoDate(DateTime.now()),
          'supplier': text(data, 'supplier', max: 100),
          'source': choice(data, 'source', stockSourceLabels.keys),
          'remarks': text(data, 'remarks', required: false),
        };
        tx.set('stock_batches/$batchId', {...batch, ...created('active')});
        movement(tx, batch, batchId, 'add', quantity, batch['remarks'] as String);
        audit(tx, 'stock.add', 'stock_batches/$batchId', {'quantity': quantity});
        return {'batchId': batchId};
      }
      final batchId = documentId(data, 'batchId');
      final batch = await tx.get('stock_batches/$batchId');
      if (batch == null || batch['godownId'] != godownId) fail('Batch not found');
      itemId = batch['itemId'];
      final remarks = text(data, 'remarks');
      final delta = (type == 'adjust' ? packages : -packages) * (batch['packageSize'] as num).toInt();
      if ((batch['available'] as num) + delta < 0) fail('Only unreserved stock can be removed');
      tx.update('stock_batches/$batchId', {'available': (batch['available'] as num).toInt() + delta, 'quantity': (batch['quantity'] as num).toInt() + delta, ...updated()});
      movement(tx, batch, batchId, type, delta, remarks);
      audit(tx, 'stock.$type', 'stock_batches/$batchId', {'delta': delta});
      return {'batchId': batchId};
    });
    if (itemId != null) await warnLowStock(godownId, [itemId!]);
    return result;
  }

  Future<Json> submitSupplyRequest(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final campId = documentId(data, 'campId');
    requireCamp(campId);
    final urgency = choice(data, 'urgency', urgencyLabels.keys);
    final requiredBy = text(data, 'requiredBy', max: 10);
    final reason = text(data, 'reason');
    final notes = text(data, 'notes', required: false, max: 1000);
    final lines = jsonList(data['items']);
    if (lines.isEmpty || lines.length > 25) fail('Add between 1 and 25 items');
    final itemIds = [for (final line in lines) documentId(line, 'itemId')];
    if (itemIds.toSet().length != itemIds.length) fail('Each item can be listed once');
    return once('request', data, (tx) async {
      final camp = await tx.get('camps/$campId');
      if (camp == null) fail('Camp not found');
      final items = <Json>[];
      for (var i = 0; i < lines.length; i++) {
        final item = await tx.get('items/${itemIds[i]}');
        if (item == null) fail('Unknown item');
        final inventory = await tx.get('camp_inventory/${campId}_${itemIds[i]}');
        items.add({
          'itemId': itemIds[i],
          'name': item['name'],
          'unit': item['unit'],
          'quantity': whole(lines[i]['quantity'], 'quantity', min: 1),
          'available': inventory?['quantity'] ?? 0,
          'allocated': 0,
          'received': 0,
        });
      }
      final id = tx.newId('supply_requests');
      tx.set('supply_requests/$id', {
        'campId': campId,
        'campName': camp['name'],
        'urgency': urgency,
        'requiredBy': requiredBy,
        'reason': reason,
        'notes': notes,
        'itemIds': itemIds,
        'items': items,
        ...created('pending'),
      });
      final title = urgency == 'critical' ? 'Critical supply shortage' : 'New supply request';
      for (final audience in ['role:godown_manager', if (urgency == 'critical') 'role:admin']) {
        notify(tx, audience, title, '${camp['name']} requested supplies.', 'requests', id);
      }
      audit(tx, 'supply.request', 'supply_requests/$id', {'urgency': urgency});
      return {'id': id};
    });
  }

  Future<Json> updateSupplyRequest(Json data) async {
    requireRole([Roles.admin, Roles.volunteer, Roles.godown]);
    final id = documentId(data, 'id');
    final status = choice(data, 'status', ['under_review', 'cancelled']);
    if (status == 'under_review' && actor.role == Roles.volunteer) fail('Only the godown can review requests');
    await transaction((tx) async {
      final request = await tx.get('supply_requests/$id');
      if (request == null) fail('Request not found');
      if (actor.role == Roles.volunteer) requireCamp(request['campId']);
      if (!['pending', 'under_review'].contains(request['status'])) fail('This request is already being processed');
      tx.update('supply_requests/$id', {'status': status, ...updated()});
      audit(tx, 'supply.$status', 'supply_requests/$id');
    });
    return {'id': id};
  }

  Future<Json> distributeSupplies(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final campId = documentId(data, 'campId');
    requireCamp(campId);
    final memberId = documentId(data, 'memberId');
    final itemId = documentId(data, 'itemId');
    final type = choice(data, 'type', distributionTypeLabels.keys);
    final quantity = whole(data['quantity'], 'quantity', min: 1);
    final remarks = text(data, 'remarks', required: false);
    return once('distribute', data, (tx) async {
      final member = await tx.get('camp_members/$memberId');
      if (member == null || member['campId'] != campId || member['status'] != 'active') fail('Choose an active member of this camp');
      final household = type == 'household' ? member['householdId'] as String? : null;
      if (type == 'household' && household == null) fail('This person has no verified household yet');
      final inventory = await tx.get('camp_inventory/${campId}_$itemId');
      final item = await tx.get('items/$itemId');
      if (inventory == null || item == null || (inventory['quantity'] as num) < quantity) fail('The camp does not have that much in stock');
      final summary = summaryOf(await tx.get('camp_demand_summaries/$campId'), campId);
      final id = tx.newId('distributions');
      final remaining = (inventory['quantity'] as num).toInt() - quantity;
      tx.set('distributions/$id', {
        'campId': campId,
        'campName': member['campName'],
        'memberId': memberId,
        'recipientName': member['name'],
        'citizenId': member['citizenId'],
        'householdId': household,
        'itemId': itemId,
        'itemName': item['name'],
        'unit': item['unit'],
        'quantity': quantity,
        'type': type,
        'remarks': remarks,
        'distributedAt': now,
        ...created('distributed'),
      });
      tx.update('camp_inventory/${campId}_$itemId', {'quantity': remaining, ...updated()});
      tx.set('demand_history/${tx.newId('demand_history')}', {'campId': campId, 'itemId': itemId, 'consumed': quantity, 'date': isoDate(DateTime.now()), ...created('recorded')});
      writeSummary(tx, summary);
      final audience = household != null ? 'household:$household' : member['citizenId'] != null ? 'citizen:${member['citizenId']}' : null;
      if (audience != null) notify(tx, audience, 'Food distribution recorded', 'A supply distribution was added to your history.', 'supplies', id);
      if (remaining < (item['minStock'] as num? ?? 0) / 10) notify(tx, 'camp:$campId', 'Camp stock is running low', '${item['name']} is nearly finished.', 'supplies', itemId);
      audit(tx, 'camp.distribute', 'distributions/$id', {'quantity': quantity});
      return {'id': id};
    });
  }
}
