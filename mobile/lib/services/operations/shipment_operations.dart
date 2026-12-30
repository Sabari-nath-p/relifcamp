import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import 'inventory_operations.dart';
import 'operation.dart';
import 'summary.dart';

mixin ShipmentOperations on InventoryOperations {
  void _event(Tx tx, Json shipment, String shipmentId, String stage, String location, [String notes = '', String photoUrl = '']) {
    tx.set('shipment_events/${tx.newId('shipment_events')}', {
      'shipmentId': shipmentId,
      'campId': shipment['campId'],
      'godownId': shipment['godownId'],
      'stage': stage,
      'location': location,
      'notes': notes,
      'photoUrl': photoUrl,
      'updatedByName': actor.name,
      'timestamp': now,
      ...created(stage),
    });
  }

  Future<Json> createShipment(Json data) async {
    requireRole([Roles.admin, Roles.godown]);
    final allocationId = documentId(data, 'allocationId');
    final campId = documentId(data, 'campId');
    final vehicle = text(data, 'vehicleNumber', max: 20);
    final driver = text(data, 'driverName', max: 100);
    final contact = text(data, 'driverContact', max: 20);
    final expected = text(data, 'expectedArrival', max: 10);
    var query = db.collection('allocation_items').where('allocationId', isEqualTo: allocationId).where('campId', isEqualTo: campId);
    final lineIds = await ids(query);
    return once('shipment', data, (tx) async {
      final pending = <(String, Json)>[];
      for (final id in lineIds) {
        final line = await tx.get('allocation_items/$id');
        if (line != null && line['status'] == 'reserved' && line['shipmentId'] == null) pending.add((id, line));
      }
      if (pending.isEmpty) fail('A shipment already exists for this camp');
      final godownId = pending.first.$2['godownId'] as String;
      requireGodown(godownId);
      final godown = (await tx.get('godowns/$godownId'))!;
      final shipmentId = tx.newId('shipments');
      final shipment = {
        'allocationId': allocationId,
        'campId': campId,
        'campName': pending.first.$2['campName'],
        'godownId': godownId,
        'godownName': godown['name'],
        'vehicleNumber': vehicle,
        'driverName': driver,
        'driverContact': contact,
        'expectedArrival': expected,
        'dispatchDate': null,
        'items': [
          for (final (id, line) in pending)
            {
              'allocationItemId': id,
              'itemId': line['itemId'],
              'name': line['itemName'],
              'unit': line['unit'],
              'packageSize': line['packageSize'],
              'allocated': line['quantity'],
              'packed': line['quantity'],
              'batches': line['batches'],
            },
        ],
      };
      tx.set('shipments/$shipmentId', {...shipment, ...created('reserved')});
      for (final (id, _) in pending) {
        tx.update('allocation_items/$id', {'shipmentId': shipmentId, ...updated()});
      }
      for (final stage in ['requested', 'approved', 'reserved']) {
        _event(tx, shipment, shipmentId, stage, godown['name']);
      }
      notify(tx, 'camp:$campId', 'Shipment scheduled', 'A shipment is being prepared by ${godown['name']}.', 'shipment', shipmentId);
      audit(tx, 'shipment.create', 'shipments/$shipmentId');
      return {'shipmentId': shipmentId};
    });
  }

  Future<Json> updateShipment(Json data) async {
    requireRole([Roles.admin, Roles.godown]);
    final shipmentId = documentId(data, 'shipmentId');
    final stage = choice(data, 'stage', ['packing', 'packed', 'dispatched', 'in_transit', 'arrived']);
    final location = text(data, 'location', max: 200);
    final notes = text(data, 'notes', required: false);
    final photoUrl = text(data, 'photoUrl', required: false, max: 2000);
    final campId = (await db.doc('shipments/$shipmentId').get()).data()?['campId'] as String?;
    if (campId == null) fail('Shipment not found');
    final requestIds = stage == 'dispatched'
        ? await ids(db.collection('supply_requests').where('campId', isEqualTo: campId).where('status', whereIn: ['allocated', 'partially_allocated']))
        : <String>[];
    return once('track', data, (tx) async {
      final shipment = await tx.get('shipments/$shipmentId');
      if (shipment == null) fail('Shipment not found');
      requireGodown(shipment['godownId']);
      if (!(shipmentTransitions[shipment['status']]?.contains(stage) ?? false)) fail('A ${shipment['status']} shipment cannot move to $stage');
      var items = jsonList(shipment['items']);
      final changes = <String, dynamic>{'status': stage};

      if (stage == 'packed' && data['packed'] != null) {
        final packed = data['packed'] as Map;
        items = items.map((item) {
          final value = packed[item['itemId']] == null ? item['packed'] as int : whole(packed[item['itemId']], 'packed quantity');
          if (value > (item['allocated'] as num) || value % (item['packageSize'] as num) != 0) fail('Packed quantity of ${item['name']} must be whole packages up to the allocation');
          return {...item, 'packed': value};
        }).toList();
        changes['items'] = items;
      }

      final batchWrites = <String, Json>{};
      final movements = <(Json, String, int)>[];
      final requests = <String, Json>{};
      Json? summary;
      if (stage == 'dispatched') {
        if (!items.any((i) => (i['packed'] as num) > 0)) fail('Nothing is packed');
        final batches = <String, Json>{};
        for (final item in items) {
          for (final pick in jsonList(item['batches'])) {
            batches[pick['batchId']] ??= (await tx.get('stock_batches/${pick['batchId']}'))!;
          }
        }
        for (final id in requestIds) {
          requests[id] = await tx.get('supply_requests/$id') ?? {};
        }
        summary = summaryOf(await tx.get('camp_demand_summaries/$campId'), campId);
        final today = isoDate(DateTime.now());
        for (final item in items) {
          var toSend = (item['packed'] as num).toInt();
          for (final pick in jsonList(item['batches'])) {
            final id = pick['batchId'] as String;
            final batch = batches[id]!;
            final balance = batchWrites[id] ??= {'available': batch['available'], 'reserved': batch['reserved'], 'quantity': batch['quantity']};
            final picked = (pick['quantity'] as num).toInt();
            final sent = toSend < picked ? toSend : picked;
            final expiry = '${batch['expiryDate'] ?? ''}';
            if (sent > 0 && expiry.isNotEmpty && expiry.compareTo(today) < 0) fail('A reserved batch of ${item['name']} has expired');
            toSend -= sent;
            balance['reserved'] = (balance['reserved'] as num).toInt() - picked;
            balance['available'] = (balance['available'] as num).toInt() + picked - sent;
            balance['quantity'] = (balance['quantity'] as num).toInt() - sent;
            if (sent > 0) movements.add((batch, id, sent));
          }
        }
        changes['dispatchDate'] = now;
      }

      for (final entry in batchWrites.entries) {
        tx.update('stock_batches/${entry.key}', {...entry.value, ...updated()});
      }
      for (final (batch, id, sent) in movements) {
        movement(tx, batch, id, 'dispatch', -sent);
      }
      if (summary != null) {
        final shortfall = <String, int>{};
        for (final item in items) {
          final packed = (item['packed'] as num).toInt();
          tx.update('allocation_items/${item['allocationItemId']}', {'quantity': packed, 'status': packed > 0 ? 'dispatched' : 'cancelled', ...updated()});
          shortfall[item['itemId']] = packed - (item['allocated'] as num).toInt();
        }
        writeSummary(tx, adjustIncoming(summary, shortfall));
        for (final entry in requests.entries) {
          if (jsonList(entry.value['items']).any((r) => items.any((i) => i['itemId'] == r['itemId']))) {
            tx.update('supply_requests/${entry.key}', {'status': 'in_transit', ...updated()});
          }
        }
      }
      tx.update('shipments/$shipmentId', {...changes, ...updated()});
      _event(tx, shipment, shipmentId, stage, location, notes, photoUrl);
      notify(tx, 'camp:$campId', stage == 'dispatched' ? 'Shipment dispatched' : 'Shipment status updated', 'Shipment to ${shipment['campName']}: ${stage.replaceAll('_', ' ')}.', 'shipment', shipmentId);
      audit(tx, 'shipment.$stage', 'shipments/$shipmentId');
      return {'shipmentId': shipmentId};
    });
  }

  Future<Json> confirmReceipt(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final shipmentId = documentId(data, 'shipmentId');
    final notes = text(data, 'notes', required: false, max: 1000);
    final evidenceUrl = text(data, 'evidenceUrl', required: false, max: 2000);
    final campId = (await db.doc('shipments/$shipmentId').get()).data()?['campId'] as String?;
    if (campId == null) fail('Shipment not found');
    requireCamp(campId);
    final requestIds = await ids(db.collection('supply_requests').where('campId', isEqualTo: campId).where('status', whereIn: ['in_transit', 'allocated', 'partially_allocated']));
    return once('receipt', data, (tx) async {
      final shipment = await tx.get('shipments/$shipmentId');
      if (shipment == null) fail('Shipment not found');
      if (!['dispatched', 'in_transit', 'arrived'].contains(shipment['status'])) fail('This shipment cannot be received');
      final entries = data['items'] as Map? ?? const {};
      final items = jsonList(shipment['items']).map((item) {
        final entry = Map<String, dynamic>.from(entries[item['itemId']] as Map? ?? const {});
        final received = whole(entry['received'], 'received ${item['name']}');
        final missing = whole(entry['missing'] ?? 0, 'missing ${item['name']}');
        final damaged = whole(entry['damaged'] ?? 0, 'damaged ${item['name']}');
        if (received + missing + damaged != item['packed']) fail('Received, missing and damaged ${item['name']} must add up to the dispatched quantity');
        return {...item, 'received': received, 'missing': missing, 'damaged': damaged};
      }).toList();
      final godown = await tx.get('godowns/${shipment['godownId']}');
      final inventory = <String, Json?>{for (final item in items) item['itemId'] as String: await tx.get('camp_inventory/${campId}_${item['itemId']}')};
      final requests = <String, Json>{for (final id in requestIds) id: await tx.get('supply_requests/$id') ?? {}};
      final summary = summaryOf(await tx.get('camp_demand_summaries/$campId'), campId);

      for (final item in items) {
        final itemId = item['itemId'] as String;
        tx.set('camp_inventory/${campId}_$itemId', {
          'campId': campId,
          'itemId': itemId,
          'itemName': item['name'],
          'unit': item['unit'],
          'quantity': (inventory[itemId]?['quantity'] as num? ?? 0).toInt() + (item['received'] as int),
          'lastDeliveryAt': now,
          ...created('current'),
        });
        if ((item['packed'] as num) > 0) tx.update('allocation_items/${item['allocationItemId']}', {'status': 'received', ...updated()});
      }

      final remaining = {for (final i in items) i['itemId']: i['received'] as int};
      final lost = {for (final i in items) i['itemId']: (i['missing'] as int) + (i['damaged'] as int)};
      for (final entry in requests.entries) {
        if (!['in_transit', 'allocated', 'partially_allocated'].contains(entry.value['status'])) continue;
        final lines = jsonList(entry.value['items']).map((line) {
          final id = line['itemId'];
          if (!remaining.containsKey(id)) return line;
          final allocated = (line['allocated'] as num).toInt();
          final open = allocated - (line['received'] as num).toInt();
          final take = remaining[id]!.clamp(0, open < 0 ? 0 : open);
          remaining[id] = remaining[id]! - take;
          final short = lost[id]!.clamp(0, open - take < 0 ? 0 : open - take);
          lost[id] = lost[id]! - short;
          return {...line, 'received': (line['received'] as num).toInt() + take, 'allocated': allocated - short};
        }).toList();
        final fulfilled = lines.every((l) => (l['received'] as num) >= (l['quantity'] as num));
        final outstanding = lines.any((l) => (l['allocated'] as num) < (l['quantity'] as num));
        tx.update('supply_requests/${entry.key}', {
          'items': lines,
          'status': fulfilled ? 'fulfilled' : outstanding ? 'partially_allocated' : 'allocated',
          ...updated(),
        });
      }

      tx.update('shipments/$shipmentId', {
        'status': 'received',
        'items': items,
        'receiptNotes': notes,
        'evidenceUrl': evidenceUrl,
        'receivedAt': now,
        'hasDiscrepancy': items.any((i) => (i['missing'] as int) + (i['damaged'] as int) > 0),
        ...updated(),
      });
      if (shipment['status'] != 'arrived') _event(tx, shipment, shipmentId, 'arrived', shipment['campName']);
      _event(tx, shipment, shipmentId, 'received', shipment['campName'], notes, evidenceUrl);
      writeSummary(tx, adjustIncoming(summary, {for (final i in items) i['itemId'] as String: -(i['packed'] as num).toInt()}));
      if (godown?['managerId'] != null) notify(tx, 'uid:${godown!['managerId']}', 'Shipment received', '${shipment['campName']} confirmed receipt.', 'shipment', shipmentId);
      audit(tx, 'shipment.receive', 'shipments/$shipmentId');
      return {'shipmentId': shipmentId};
    });
  }
}
