import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relief_camp/core/utils/format.dart';
import 'package:relief_camp/services/auth_service.dart';
import 'package:relief_camp/services/operations/operation.dart';
import 'package:relief_camp/services/operations/operations.dart';

final db = FakeFirebaseFirestore();
final seed = <String, Json>{};
final steps = <Json>[];
var sequence = 0;
String requestId() => 't${++sequence}';

Object? encode(Object? value) => switch (value) {
      ServerTime() => {'__server': true},
      Union() => {'__union': value.values.map(encode).toList()},
      Timestamp() => {'__millis': value.millisecondsSinceEpoch},
      Map() => value.map((k, v) => MapEntry('$k', encode(v))),
      List() => value.map(encode).toList(),
      _ => value,
    };

Future<Json> run(String uid, String name, Json data, {String? phone}) async {
  final profile = (await db.doc('users/$uid').get()).data() ?? {};
  final operations = Operations(
    db,
    Session(uid, profile),
    createLogin: (_, _) async => 'new-staff',
    phoneNumber: phone,
    recorder: (actor, reads, writes) => steps.add({'uid': actor.uid, 'phone': phone, 'name': name, 'reads': reads, 'writes': encode(writes)}),
  );
  return operations.run(name, data);
}

Future<void> put(String path, Json data) async {
  seed[path] = data;
  await db.doc(path).set(data);
}

Future<Json> read(String path) async => (await db.doc(path).get()).data()!;

Future<List<QueryDocumentSnapshot<Json>>> all(String collection) async => (await db.collection(collection).get()).docs;

Matcher rejects(String message) => throwsA(isA<OperationError>().having((e) => e.message, 'message', contains(message)));

final tomorrow = isoDate(DateTime.now().add(const Duration(days: 1)));

Json person(String name, [Json extra = const {}]) => {
      'fullName': name,
      'dob': '1990-05-20',
      'gender': 'female',
      'phone': '9876543210',
      'localBodyId': 'lb1',
      'address': 'Test street',
      'govIdType': 'none',
      ...extra,
    };

void main() {
  test('all operations work end to end and are recorded for the rules replay', () async {
    Json user(String role, [Json extra = const {}]) => {'role': role, 'name': role, 'status': 'active', 'localBodyIds': <String>[], 'godownIds': <String>[], 'campId': null, ...extra};
    await put('users/admin', user('admin'));
    await put('users/officer', user('officer', {'localBodyIds': ['lb1']}));
    await put('users/vol1', user('volunteer', {'campId': 'c1'}));
    await put('users/vol2', user('volunteer', {'campId': 'c2'}));
    await put('users/mgr', user('godown_manager', {'godownIds': ['g1']}));
    for (final (id, capacity) in [('c1', 6), ('c2', 10)]) {
      await put('camps/$id', {'name': 'Camp $id', 'status': 'active', 'maxCapacity': capacity, 'occupancy': 0});
    }
    await put('godowns/g1', {'name': 'Godown', 'status': 'active', 'managerId': 'mgr'});
    await put('items/rice', {'name': 'Rice', 'unit': 'g', 'packageSize': 1000, 'minStock': 100000, 'allergens': [], 'suitableFor': ['vegetarian'], 'perishable': true, 'status': 'active'});
    await put('nutrition_rules/rice', {'itemId': 'rice', 'dailyRequirement': 500, 'approved': true, 'ageCategories': [], 'requiredFlags': [], 'excludedFlags': []});
    await put('model_metadata/1.0.0', {'status': 'approved'});

    final ids = <String>[];
    for (final name in ['Asha One', 'Bina Two', 'Cini Three']) {
      ids.add((await run('officer', 'saveCitizen', person(name, {'govIdType': 'voter', 'govIdRef': 'SYN-$name'})))['citizenId']);
    }
    await run('officer', 'saveCitizen', person('Asha One', {'citizenId': ids[0], 'householdId': (await read('citizens/${ids[0]}'))['householdId'], 'govIdType': 'voter', 'govIdRef': 'SYN-Asha One', 'conditions': ['diabetes']}));
    await run('officer', 'saveCitizen', person('Dana Four', {'householdId': (await read('citizens/${ids[0]}'))['householdId'], 'relationship': 'Sister'}));
    await expectLater(run('officer', 'saveCitizen', person('Outside', {'localBodyId': 'lb2'})), rejects('not assigned'));
    await expectLater(run('officer', 'saveCitizen', person('Asha One')), rejects('Possible duplicate'));
    await expectLater(run('officer', 'saveCitizen', person('Other', {'govIdType': 'voter', 'govIdRef': 'SYN-Asha One'})), rejects('already registered'));
    await expectLater(run('officer', 'saveCitizen', person('Full', {'govIdRef': '1234 5678 9012'})), rejects('Aadhaar'));
    await expectLater(run('vol1', 'saveCitizen', person('Nope')), rejects('not allowed'));

    final found = (await run('vol1', 'searchCitizens', {'query': 'asha'}))['results'] as List;
    expect(found.first['phone'], '******3210');
    expect((await run('vol1', 'searchCitizens', {'query': '9876543210'}))['results'], isNotEmpty);

    final admit = {'campId': 'c1', 'citizenIds': ids.sublist(0, 2), 'admissionReason': 'Flood', 'identityVerified': true};
    await run('vol1', 'admitCitizens', admit);
    expect((await read('camps/c1'))['occupancy'], 2);
    expect((await read('camp_demand_summaries/c1'))['population'], 2);
    await expectLater(run('vol1', 'admitCitizens', admit), rejects('active camp admission'));

    final request = (await run('vol1', 'submitCitizenRequest', {...person('Devi New', {'pregnant': true}), 'requestId': requestId()}))['id'];
    await run('admin', 'reviewCitizenRequest', {'id': request, 'action': 'correction', 'note': 'Check the address'});
    await run('vol1', 'submitCitizenRequest', {...person('Devi New', {'pregnant': true, 'address': 'Fixed'}), 'requestId': requestId(), 'id': request});
    await run('admin', 'reviewCitizenRequest', {'id': request, 'action': 'approve'});
    final approved = await read('citizen_requests/$request');
    expect((await read('camp_members/${approved['memberId']}'))['provisional'], false);
    expect((await read('camp_demand_summaries/c1'))['provisional'], 0);

    final asha = (await read('citizens/${ids[0]}'))['currentMemberId'];
    await run('vol1', 'updateAdmission', {'memberId': asha, 'admissionReason': 'Flood', 'specialRequirements': 'Ground floor'});
    await run('vol1', 'dischargeMember', {'memberId': asha, 'reason': 'Returned home'});
    expect((await read('camps/c1'))['occupancy'], 2);

    final bina = (await read('citizens/${ids[1]}'))['currentMemberId'];
    await run('vol1', 'requestTransfer', {'memberId': bina, 'toCampId': 'c2', 'reason': 'Family'});
    await run('vol2', 'decideTransfer', {'memberId': bina, 'accept': false});
    await run('vol1', 'requestTransfer', {'memberId': bina, 'toCampId': 'c2', 'reason': 'Family'});
    await expectLater(run('vol1', 'decideTransfer', {'memberId': bina, 'accept': true}), rejects('not assigned'));
    await run('vol2', 'decideTransfer', {'memberId': bina, 'accept': true});
    expect((await read('camps/c1'))['occupancy'], 1);
    expect((await read('camps/c2'))['occupancy'], 1);
    await run('vol1', 'requestTransfer', {'memberId': approved['memberId'], 'toCampId': 'c2', 'reason': 'Medical'});
    await run('vol2', 'decideTransfer', {'memberId': approved['memberId'], 'accept': true});
    await run('vol1', 'admitCitizens', {...admit, 'citizenIds': [ids[0], ids[2]]});
    await run('vol1', 'sendAnnouncement', {'campId': 'c1', 'message': 'Lunch at one'});

    final batchId = (await run('mgr', 'stockOperation', {'requestId': requestId(), 'type': 'add', 'godownId': 'g1', 'packages': 10, 'itemId': 'rice', 'supplier': 'Office', 'source': 'government', 'expiryDate': '2099-01-01'}))['batchId'];
    await run('mgr', 'stockOperation', {'requestId': requestId(), 'type': 'adjust', 'godownId': 'g1', 'packages': 1, 'batchId': batchId, 'remarks': 'Recount'});
    await run('mgr', 'stockOperation', {'requestId': requestId(), 'type': 'damaged', 'godownId': 'g1', 'packages': 1, 'batchId': batchId, 'remarks': 'Torn'});
    await run('vol1', 'submitSupplyRequest', {'requestId': requestId(), 'campId': 'c1', 'urgency': 'critical', 'requiredBy': tomorrow, 'reason': 'Low', 'items': [{'itemId': 'rice', 'quantity': 4000}]});
    final supply = (await all('supply_requests')).single.id;
    await run('mgr', 'updateSupplyRequest', {'id': supply, 'status': 'under_review'});

    Future<Json> allocation(int quantity) async => {
          'requestId': requestId(),
          'godownId': 'g1',
          'periodDays': 4,
          'expectedDelivery': tomorrow,
          'method': 'model',
          'modelVersion': '1.0.0',
          'lines': [{'campId': 'c1', 'itemId': 'rice', 'quantity': quantity, 'recommended': quantity, 'score': 50.0, 'sourceVersion': (await read('camp_demand_summaries/c1'))['version'], 'explanation': 'test'}],
        };
    await expectLater(run('mgr', 'approveAllocation', await allocation(5000)), rejects('exceeds the remaining need'));
    await expectLater(run('mgr', 'approveAllocation', await allocation(1500)), rejects('whole packages'));
    final stale = await allocation(4000);
    final proposal = await allocation(4000);
    final allocationId = (await run('mgr', 'approveAllocation', proposal))['allocationId'];
    expect((await run('mgr', 'approveAllocation', proposal))['allocationId'], allocationId);
    await expectLater(run('mgr', 'approveAllocation', stale), rejects('changed since the preview'));
    var batch = await read('stock_batches/$batchId');
    expect([batch['available'], batch['reserved']], [6000, 4000]);

    final shipmentId = (await run('mgr', 'createShipment', {'requestId': requestId(), 'allocationId': allocationId, 'campId': 'c1', 'vehicleNumber': 'KL01', 'driverName': 'D', 'driverContact': '9', 'expectedArrival': tomorrow}))['shipmentId'];
    Future<Json> move(String stage, [Json extra = const {}]) => run('mgr', 'updateShipment', {'requestId': requestId(), 'shipmentId': shipmentId, 'stage': stage, 'location': 'Depot', ...extra});
    await expectLater(move('dispatched'), rejects('cannot move'));
    await move('packing');
    await move('packed', {'packed': {'rice': 3000}});
    await move('dispatched');
    batch = await read('stock_batches/$batchId');
    expect([batch['quantity'], batch['available'], batch['reserved']], [7000, 7000, 0]);
    expect((await read('camp_demand_summaries/c1'))['incoming']['rice'], 3000);
    await move('arrived');
    final receipt = {'requestId': requestId(), 'shipmentId': shipmentId, 'items': {'rice': {'received': 2000, 'damaged': 1000}}, 'notes': 'One bag torn'};
    await expectLater(run('vol1', 'confirmReceipt', {...receipt, 'requestId': requestId(), 'items': {'rice': {'received': 3000, 'damaged': 1000}}}), rejects('add up'));
    await expectLater(run('vol2', 'confirmReceipt', receipt), rejects('not assigned'));
    await run('vol1', 'confirmReceipt', receipt);
    await run('vol1', 'confirmReceipt', receipt);
    expect((await read('camp_inventory/c1_rice'))['quantity'], 2000);
    expect((await read('camp_demand_summaries/c1'))['incoming']['rice'], 0);

    final member = (await read('citizens/${ids[0]}'))['currentMemberId'];
    final distribution = {'campId': 'c1', 'memberId': member, 'itemId': 'rice', 'type': 'individual'};
    await expectLater(run('vol1', 'distributeSupplies', {...distribution, 'quantity': 2500, 'requestId': requestId()}), rejects('does not have that much'));
    await run('vol1', 'distributeSupplies', {...distribution, 'quantity': 500, 'requestId': requestId()});
    await run('vol1', 'distributeSupplies', {...distribution, 'type': 'household', 'quantity': 100, 'requestId': requestId()});
    expect((await read('camp_inventory/c1_rice'))['quantity'], 1400);

    final staff = {'role': 'volunteer', 'email': 'new@test.dev', 'password': 'Password-1', 'name': 'New', 'phone': '9000000001', 'campId': 'c2'};
    await expectLater(run('vol1', 'createStaffAccount', staff), rejects('not allowed'));
    await expectLater(run('admin', 'createStaffAccount', {...staff, 'role': 'admin'}), rejects('Invalid role'));
    await run('admin', 'createStaffAccount', staff);
    await run('admin', 'updateStaffAccount', {'uid': 'new-staff', 'status': 'inactive'});
    expect((await read('camps/c2'))['volunteerContacts'], isNot(contains(containsPair('name', 'New'))));
    await run('admin', 'updateStaffAccount', {'uid': 'mgr', 'name': 'Manager', 'phone': '9000000002', 'godownIds': ['g1']});

    await run('phone-user', 'linkCitizenAccount', {'citizenId': ids[0], 'dob': '1990-05-20'}, phone: '+919876543210');
    await run('phone-user', 'submitCorrectionRequest', {'message': 'House name is wrong'});
    final correction = (await all('citizen_requests')).firstWhere((d) => d['type'] == 'correction').id;
    await run('admin', 'resolveCorrection', {'id': correction, 'status': 'approved', 'note': 'Done'});

    File('build/replay.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'seed': encode(seed), 'steps': steps, 'citizenIds': ids, 'shipmentId': shipmentId, 'batchId': batchId}));
  });
}
