import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';

const seederEmail = 'seeder@relifcamp.app';
// Passwords are never committed: pass --dart-define-from-file=secrets.json.
const seederPassword = String.fromEnvironment('SEEDER_PASSWORD');
const adminEmail = 'admin@demo.test';
const demoPassword = String.fromEnvironment('DEMO_PASSWORD');

typedef Json = Map<String, dynamic>;
typedef EnsureLogin = Future<String> Function(String email, String password);

const seededCollections = [
  'users', 'districts', 'blocks', 'local_bodies', 'wards', 'households', 'citizens', 'citizen_directory', 'citizen_private',
  'citizen_health', 'citizen_requests', 'identity_keys', 'camps', 'camp_assignments', 'camp_members', 'active_admissions',
  'camp_demand_summaries', 'camp_inventory', 'godowns', 'items', 'stock_batches', 'stock_transactions', 'supply_requests',
  'allocations', 'allocation_items', 'shipments', 'shipment_events', 'distributions', 'demand_history', 'nutrition_rules',
  'priority_settings', 'model_metadata', 'app_settings', 'notifications', 'audit_logs', 'idempotency',
];

const _items = <List<dynamic>>[
  ['rice', 'Rice', 'grains', 'g', 25000, <String>[], 300], ['wheat', 'Wheat flour', 'grains', 'g', 5000, <String>['gluten'], 100],
  ['rava', 'Rava', 'grains', 'g', 1000, <String>['gluten'], 0], ['flakes', 'Rice flakes', 'grains', 'g', 1000, <String>[], 60],
  ['greengram', 'Green gram', 'pulses', 'g', 1000, <String>[], 60], ['toor', 'Toor dal', 'pulses', 'g', 1000, <String>[], 50],
  ['chickpea', 'Chickpeas', 'pulses', 'g', 1000, <String>[], 0], ['potato', 'Potato', 'vegetables', 'g', 10000, <String>[], 100],
  ['onion', 'Onion', 'vegetables', 'g', 10000, <String>[], 50], ['tomato', 'Tomato', 'vegetables', 'g', 5000, <String>[], 0],
  ['banana', 'Banana', 'fruits', 'pcs', 50, <String>[], 1], ['apple', 'Apple', 'fruits', 'pcs', 50, <String>[], 0],
  ['milk', 'UHT milk', 'dairy', 'ml', 1000, <String>['dairy'], 200], ['milkpowder', 'Milk powder', 'dairy', 'g', 500, <String>['dairy'], 0],
  ['biscuit', 'Biscuit packets', 'packaged', 'pcs', 24, <String>['gluten'], 1], ['bread', 'Bread packets', 'packaged', 'pcs', 10, <String>['gluten'], 0],
  ['water', 'Drinking water', 'water', 'ml', 20000, <String>[], 3000], ['infantfood', 'Infant cereal', 'infant', 'g', 300, <String>['dairy'], 60],
  ['supplement', 'Maternal supplement mix', 'supplementary', 'g', 500, <String>[], 100], ['ragi', 'Ragi porridge mix', 'supplementary', 'g', 500, <String>[], 50],
  ['soap', 'Soap bars', 'hygiene', 'pcs', 12, <String>[], 0], ['sanitary', 'Sanitary pad packs', 'hygiene', 'pcs', 10, <String>[], 0],
  ['toothpaste', 'Toothpaste tubes', 'hygiene', 'pcs', 12, <String>[], 0], ['blanket', 'Blankets', 'other', 'pcs', 10, <String>[], 0],
  ['mat', 'Sleeping mats', 'other', 'pcs', 10, <String>[], 0],
];

const _ruleExtras = <String, Json>{
  'infantfood': {'ageCategories': ['infant']},
  'supplement': {'requiredFlags': ['pregnant', 'lactating']},
  'ragi': {'ageCategories': ['toddler', 'preschool', 'child', 'senior']},
  'milk': {'ageCategories': ['toddler', 'preschool', 'child', 'adolescent', 'senior']},
  'rice': {'ageCategories': ['preschool', 'child', 'adolescent', 'adult', 'senior']},
  'biscuit': {'excludedFlags': ['diabetic']},
};

String _pad(int value, [int size = 3]) => '$value'.padLeft(size, '0');
DateTime _shift(num days) => DateTime.now().subtract(Duration(milliseconds: (days * 86400000).round()));
String _day(int offset) => DateTime.now().toUtc().add(Duration(days: offset)).toIso8601String().substring(0, 10);
Timestamp _ago(num days) => Timestamp.fromDate(_shift(days));
Json _stamp(String status, [num days = 0]) => {'status': status, 'createdAt': _ago(days), 'createdBy': 'seed', 'updatedAt': _ago(days), 'updatedBy': 'seed'};
String _digest(String value) => sha256.convert(utf8.encode(value)).toString().substring(0, 40);
String _normalise(String value) => value.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

String _ageCategory(String dob) {
  final birth = DateTime.parse(dob);
  final now = DateTime.now().toUtc();
  var age = now.year - birth.year;
  if (now.month < birth.month || (now.month == birth.month && now.day < birth.day)) age--;
  const limits = [(1, 'infant'), (3, 'toddler'), (6, 'preschool'), (13, 'child'), (18, 'adolescent'), (60, 'adult')];
  for (final (limit, name) in limits) {
    if (age < limit) return name;
  }
  return 'senior';
}

class _Writer {
  _Writer(this.db);

  final FirebaseFirestore db;
  WriteBatch? _batch;
  int _pending = 0;

  Future<void> set(String path, Json data) async {
    (_batch ??= db.batch()).set(db.doc(path), data);
    if (++_pending == 400) await flush();
  }

  Future<void> delete(DocumentReference reference) async {
    (_batch ??= db.batch()).delete(reference);
    if (++_pending == 400) await flush();
  }

  Future<void> flush() async {
    if (_pending == 0) return;
    final batch = _batch!;
    _batch = null;
    _pending = 0;
    await batch.commit();
  }
}

class DemoSummary {
  DemoSummary(this.citizens, this.camps, this.citizenId, this.citizenDob, this.citizenPhone);

  final int citizens;
  final int camps;
  final String citizenId;
  final String citizenDob;
  final String citizenPhone;
}

class SeedService {
  SeedService(this.db, this.ensureLogin);

  final FirebaseFirestore db;
  final EnsureLogin ensureLogin;

  Future<String> _account(_Writer writer, String email, String role, Json profile) async {
    final uid = await ensureLogin(email, demoPassword);
    await writer.set('users/$uid', {'role': role, 'localBodyIds': <String>[], 'godownIds': <String>[], 'campId': null, ...profile, 'email': email, ..._stamp('active')});
    return uid;
  }

  Future<String> _admin(_Writer writer) => _account(writer, adminEmail, 'admin', {'name': 'Administrator', 'phone': '9000000100'});

  Future<void> seedAdmin() async {
    final writer = _Writer(db);
    await _admin(writer);
    await writer.flush();
  }

  Future<void> _model(_Writer writer) async {
    await writer.set('priority_settings/current', {'shortageSeverity': 0.35, 'vulnerableUnmetNeed': 0.25, 'requestUrgency': 0.2, 'timeSinceDelivery': 0.1, 'populationDemand': 0.1, ..._stamp('active')});
    await writer.set('model_metadata/1.0.0', {'version': '1.0.0', ..._stamp('approved')});
  }

  Future<void> loadModel() async {
    final writer = _Writer(db);
    await _model(writer);
    await writer.flush();
  }

  Future<void> clear(void Function(String) onProgress) async {
    final writer = _Writer(db);
    for (final name in seededCollections) {
      onProgress('Clearing $name');
      final found = await db.collection(name).get();
      for (final doc in found.docs) {
        await writer.delete(doc.reference);
      }
      await writer.flush();
    }
  }

  Future<DemoSummary> loadDemoData({void Function(String)? onProgress}) async {
    final report = onProgress ?? (_) {};
    var state = 20260101;
    double random() {
      state = (state * 1103515245 + 12345) % 2147483648;
      return state / 2147483648;
    }

    int integer(int min, int max) => min + (random() * (max - min + 1)).floor();
    T choose<T>(List<T> list) => list[integer(0, list.length - 1)];

    report('Creating staff accounts');
    final uids = <String, String>{};
    final accounts = _Writer(db);
    final staff = <(String, String)>[
      for (var i = 1; i <= 3; i++) ('officer$i', 'officer'),
      for (var i = 1; i <= 10; i++) ('volunteer$i', 'volunteer'),
      for (var i = 1; i <= 2; i++) ('manager$i', 'godown_manager'),
    ];
    for (final (key, _) in staff) {
      uids[key] = await ensureLogin('$key@demo.test', demoPassword);
    }
    uids['admin'] = await ensureLogin(adminEmail, demoPassword);

    await clear(report);
    report('Writing areas and staff');
    final writer = _Writer(db);
    await _admin(accounts);
    await accounts.flush();

    const districts = ['Ernakulam', 'Thrissur', 'Alappuzha'];
    for (var i = 0; i < districts.length; i++) {
      await writer.set('districts/d${i + 1}', {'name': districts[i], 'state': 'Kerala', ..._stamp('active')});
    }
    const blocks = ['Aluva', 'Paravur', 'Chalakudy', 'Kuttanad', 'Ambalappuzha'];
    const blockDistrict = [0, 0, 1, 2, 2];
    for (var i = 0; i < blocks.length; i++) {
      await writer.set('blocks/b${i + 1}', {'name': blocks[i], 'district': districts[blockDistrict[i]], ..._stamp('active')});
    }
    const places = ['Kadungalloor', 'Chengamanad', 'Kottuvally', 'Ezhikkara', 'Kodassery', 'Meloor', 'Kainakary', 'Champakkulam', 'Purakkad', 'Ambalappuzha North'];
    final localBodies = [
      for (var i = 0; i < places.length; i++) (id: 'lb${i + 1}', name: places[i], block: blocks[i ~/ 2], district: districts[blockDistrict[i ~/ 2]]),
    ];
    for (var i = 0; i < localBodies.length; i++) {
      final body = localBodies[i];
      await writer.set('local_bodies/${body.id}', {
        'name': body.name, 'type': i == 9 ? 'municipality' : 'grama_panchayat', 'district': body.district, 'block': body.block,
        'address': '${body.name} office', 'contact': '04842${_pad(i, 5)}', 'officerName': 'Officer ${(i % 3) + 1}',
        'latitude': 9.5 + i * 0.07, 'longitude': 76.3 + i * 0.02, ..._stamp('active'),
      });
      for (var w = 1; w <= 3; w++) {
        await writer.set('wards/${body.id}-w$w', {'name': 'Ward $w', 'number': w, 'localBodyId': body.id, ..._stamp('active')});
      }
    }

    const campNames = ['Government HSS Camp', 'Town Hall Camp', 'St Mary School Camp', 'Community Centre Camp', 'College Auditorium Camp'];
    final camps = [for (var i = 0; i < campNames.length; i++) (id: 'camp${i + 1}', name: campNames[i], body: localBodies[i * 2])];
    final occupancy = {for (final camp in camps) camp.id: 0};

    const godownNames = ['Central Relief Godown', 'South Zone Godown'];
    for (var i = 0; i < 2; i++) {
      await writer.set('godowns/godown${i + 1}', {
        'name': godownNames[i], 'address': 'Depot road', 'district': districts[i], 'localBodyId': localBodies[i * 6].id, 'contact': '0484200000',
        'latitude': 9.9 + i * 0.1, 'longitude': 76.3, 'storageCapacity': 100000, 'managerId': uids['manager${i + 1}'], 'managerName': 'Godown Manager ${i + 1}', ..._stamp('active'),
      });
    }

    const officerBodies = [['lb1', 'lb2', 'lb3', 'lb4'], ['lb5', 'lb6', 'lb7'], ['lb8', 'lb9', 'lb10']];
    for (var i = 1; i <= 3; i++) {
      await _account(writer, 'officer$i@demo.test', 'officer', {'name': 'Officer $i', 'phone': '900000020$i', 'localBodyIds': officerBodies[i - 1]});
    }
    final contacts = [for (final _ in camps) <Json>[]];
    for (var i = 1; i <= 10; i++) {
      final camp = (i - 1) % 5;
      final phone = '90000003${_pad(i, 2)}';
      final uid = await _account(writer, 'volunteer$i@demo.test', 'volunteer', {
        'name': 'Volunteer $i', 'phone': phone, 'campId': camps[camp].id, 'address': 'Local resident', 'emergencyContact': '9000000999', 'joiningDate': _day(-60),
      });
      contacts[camp].add({'name': 'Volunteer $i', 'phone': phone});
      await writer.set('camp_assignments/$uid', {'volunteerId': uid, 'volunteerName': 'Volunteer $i', 'campId': camps[camp].id, 'history': <Json>[], ..._stamp('active')});
    }
    for (var i = 1; i <= 2; i++) {
      await _account(writer, 'manager$i@demo.test', 'godown_manager', {'name': 'Godown Manager $i', 'phone': '900000040$i', 'godownIds': ['godown$i']});
    }

    report('Writing citizens');
    const first = ['Anu', 'Biju', 'Deepa', 'Faisal', 'Gita', 'Hari', 'Jaya', 'Kiran', 'Latha', 'Manu', 'Neethu', 'Omana', 'Priya', 'Rahim', 'Sini', 'Thomas', 'Usha', 'Vinod'];
    const last = ['Nair', 'Menon', 'Joseph', 'Kurian', 'Basheer', 'Pillai', 'Varghese', 'Das', 'Kumar', 'Mathew'];
    final citizens = <({String id, Json person, Json health})>[];
    for (var h = 1; h <= 100; h++) {
      final householdId = 'HH-DEMO${_pad(h)}';
      final body = localBodies[(h - 1) % 10];
      final wardId = '${body.id}-w${((h - 1) % 3) + 1}';
      final surname = choose(last);
      final memberIds = <String>[];
      for (var m = 0; m < 5; m++) {
        final number = citizens.length + 1;
        final id = 'CIT-DEMO${_pad(number, 4)}';
        final age = m == 0 ? integer(30, 70) : number % 29 == 0 ? 0 : number % 11 == 0 ? integer(62, 88) : integer(1, 55);
        final gender = m == 1 ? 'female' : choose(['female', 'male']);
        final person = <String, dynamic>{
          'fullName': '${choose(first)} $surname',
          'dob': '${DateTime.now().toUtc().year - age - 1}-${_pad(integer(1, 12), 2)}-${_pad(integer(1, 28), 2)}',
          'gender': gender,
          'phone': number == 1 ? '9000000001' : m == 0 ? '9${_pad(number, 9)}' : '',
          'localBodyId': body.id,
          'wardId': wardId,
          'householdId': householdId,
        };
        final adultWoman = gender == 'female' && age >= 19 && age <= 40;
        final health = <String, dynamic>{
          'conditions': age > 45 && random() < 0.35 ? [choose(['diabetes', 'hypertension', 'cardiac', 'kidney', 'respiratory'])] : <String>[],
          'pregnant': adultWoman && random() < 0.12,
          'lactating': adultWoman && random() < 0.1,
          'disability': random() < 0.04,
          'mobility': age > 75,
          'allergies': random() < 0.05 ? [choose(['dairy', 'nuts', 'gluten'])] : <String>[],
          'restrictions': random() < 0.12 ? ['vegetarian'] : <String>[],
          'specialNutrition': '',
          'notes': '',
        };
        citizens.add((id: id, person: person, health: health));
        memberIds.add(id);
        await writer.set('identity_keys/${_digest('person|${_normalise(person['fullName'])}|${person['dob']}')}', {'citizenIds': [id], ..._stamp('active')});
        await writer.set('citizen_private/$id', {'govIdType': 'none', 'govIdRef': '', 'maskedAadhaar': 'XXXX-XXXX-${_pad(number, 4)}', 'altPhone': '', 'emergencyContact': '9000000999', 'bloodGroup': choose(['A+', 'B+', 'O+', 'AB+']), 'localBodyId': body.id, 'householdId': householdId, ..._stamp('verified')});
        await writer.set('citizen_health/$id', {...health, 'localBodyId': body.id, 'householdId': householdId, ..._stamp('verified')});
      }
      await writer.set('households/$householdId', {'localBodyId': body.id, 'wardId': wardId, 'headName': citizens[citizens.length - 5].person['fullName'], 'memberIds': memberIds, 'memberCount': 5, ..._stamp('active')});
    }

    final members = <Json>[];
    for (var index = 0; index < citizens.length; index++) {
      final (:id, :person, :health) = citizens[index];
      final body = localBodies.firstWhere((b) => b.id == person['localBodyId']);
      final camp = index < 300 ? camps[(index ~/ 25 % 7).clamp(0, 4)] : null;
      final memberId = camp == null ? null : 'member-$id';
      final admittedDays = index % 17 == 0 ? 0.2 : integer(2, 9);
      final phone = person['phone'] as String;
      await writer.set('citizens/$id', {
        ...person, 'nameLower': (person['fullName'] as String).toLowerCase(), 'phoneDigits': phone, 'relationship': index % 5 == 0 ? 'Self' : 'Family member',
        'district': body.district, 'block': body.block, 'houseName': 'House ${index ~/ 5 + 1}', 'address': '${body.name}, ${body.district}',
        'currentCampId': camp?.id, 'currentMemberId': memberId, 'accountUid': null, ..._stamp('verified', 30),
      });
      await writer.set('citizen_directory/$id', {
        'fullName': person['fullName'], 'nameLower': (person['fullName'] as String).toLowerCase(), 'dob': person['dob'], 'gender': person['gender'],
        'phoneHash': phone.isEmpty ? '' : _digest('phone|$phone'), 'phoneLast4': phone.isEmpty ? '' : phone.substring(phone.length - 4), 'referenceHash': '',
        'householdId': person['householdId'], 'localBodyId': person['localBodyId'], 'wardId': person['wardId'], 'currentCampId': camp?.id, 'currentMemberId': memberId,
        ..._stamp('verified', 30),
      });
      if (camp == null) continue;
      occupancy[camp.id] = occupancy[camp.id]! + 1;
      final conditions = health['conditions'] as List;
      final restrictions = health['restrictions'] as List;
      final allergies = health['allergies'] as List;
      final member = <String, dynamic>{
        'name': person['fullName'], 'dob': person['dob'], 'ageCategory': _ageCategory(person['dob']), 'gender': person['gender'],
        'phone': phone.isEmpty ? '' : '******${phone.substring(phone.length - 4)}',
        'flags': [
          if (health['pregnant'] == true) 'pregnant',
          if (health['lactating'] == true) 'lactating',
          if (conditions.contains('diabetes')) 'diabetic',
          if (health['disability'] == true) 'disability',
          if (conditions.isNotEmpty) 'chronic',
          if (restrictions.isNotEmpty || allergies.isNotEmpty) 'specialDiet',
        ],
        'restrictions': restrictions, 'allergies': allergies, 'mobility': health['mobility'], 'localBodyId': person['localBodyId'], 'transferRequest': null,
        'citizenId': id, 'householdId': person['householdId'], 'provisional': false, 'admissionReason': 'Flood displacement', 'lockKey': id,
        'campId': camp.id, 'campName': camp.name, 'admittedAt': _ago(admittedDays), 'admittedMillis': _ago(admittedDays).millisecondsSinceEpoch, 'registeredBy': 'seed',
        ..._stamp('active', admittedDays),
      };
      members.add(member);
      await writer.set('camp_members/$memberId', member);
      await writer.set('active_admissions/$id', {'memberId': memberId, 'campId': camp.id, ..._stamp('active')});
    }

    report('Writing camps, stock and history');
    for (var i = 0; i < camps.length; i++) {
      final camp = camps[i];
      await writer.set('camps/${camp.id}', {
        'name': camp.name, 'registrationNumber': 'RC-2026-${_pad(i + 1)}', 'district': camp.body.district, 'block': camp.body.block,
        'localBodyId': camp.body.id, 'localBodyIds': [camp.body.id, localBodies[i * 2 + 1].id], 'wardIds': ['${camp.body.id}-w1'],
        'address': '${camp.name}, ${camp.body.name}', 'latitude': 9.55 + i * 0.1, 'longitude': 76.4, 'contact': '04842100${_pad(i)}',
        'coordinator': 'Volunteer ${i + 1}', 'maxCapacity': occupancy[camp.id]! + 60, 'occupancy': occupancy[camp.id], 'openingDate': _day(-10), 'closingDate': _day(30),
        'facilities': ['water', 'electricity', 'toilets', 'kitchen', 'sleeping'], 'volunteerContacts': contacts[i], ..._stamp('active', 10),
      });
    }

    for (final [String id, String name, String category, String unit, int packageSize, List<String> allergens, int daily] in _items) {
      final suitableFor = [
        for (final r in ['vegetarian', 'vegan', 'lowSugar', 'lowSalt', 'glutenFree'])
          if (!(allergens.contains('gluten') && r == 'glutenFree') && !(allergens.contains('dairy') && r == 'vegan') && !(id == 'biscuit' && r == 'lowSugar')) r,
      ];
      await writer.set('items/$id', {
        'name': name, 'category': category, 'unit': unit, 'packageSize': packageSize, 'minStock': packageSize * 10, 'allergens': allergens, 'suitableFor': suitableFor,
        'description': '$name for relief distribution', 'storage': 'Dry, covered storage', 'nutrition': 'Demonstration values only',
        'perishable': !['hygiene', 'other'].contains(category), ..._stamp('active'),
      });
      if (daily > 0) {
        await writer.set('nutrition_rules/$id', {
          'itemId': id, 'category': category, 'unit': unit, 'dailyRequirement': daily, 'ageCategories': <String>[], 'requiredFlags': <String>[], 'excludedFlags': <String>[],
          ...?_ruleExtras[id], 'version': 1, 'approved': true, ..._stamp('approved'),
        });
      }
    }

    final stock = <Json>[];
    for (var n = 0; n < 50; n++) {
      final [String id, String name, String category, String unit, int packageSize, ...] = _items[n % 25];
      final packages = id == 'rice' ? integer(60, 120) : integer(80, 300);
      final perishable = !['hygiene', 'other'].contains(category);
      stock.add({
        'id': 'batch${_pad(n + 1)}', 'itemId': id, 'itemName': name, 'unit': unit, 'packageSize': packageSize, 'godownId': 'godown${n ~/ 25 + 1}',
        'quantity': packages * packageSize, 'available': packages * packageSize, 'reserved': 0, 'manufacturingDate': _day(-60),
        'expiryDate': perishable ? _day(n % 23 == 0 ? -2 : integer(20, 300)) : '', 'receivedDate': _day(-integer(3, 20)),
        'supplier': choose(['District supply office', 'Care Trust', 'Public collection']), 'source': choose(['government', 'ngo', 'public', 'purchased']), 'remarks': '',
      });
    }

    const staple = ['rice', 'greengram', 'water', 'milk', 'toor'];
    final openLines = <Json>[];
    var shipmentNumber = 0;
    for (var n = 0; n < 20; n++) {
      final camp = camps[n % 5];
      final source = stock[_items.indexWhere((item) => item[0] == staple[n % 5])];
      final stage = n < 10 ? 'received' : n < 15 ? ['reserved', 'packing', 'packed', 'dispatched', 'in_transit'][n - 10] : 'unshipped';
      final godownId = source['godownId'] as String;
      final godownName = godownNames[godownId == 'godown1' ? 0 : 1];
      final quantity = (source['packageSize'] as int) * integer(2, 6);
      final allocationId = 'alloc${_pad(n + 1)}';
      final shipmentId = stage == 'unshipped' ? null : 'ship${_pad(++shipmentNumber)}';
      final itemStatus = stage == 'received' ? 'received' : ['dispatched', 'in_transit'].contains(stage) ? 'dispatched' : 'reserved';
      final days = stage == 'received' ? 12 - n : 1;
      final pick = {'batchId': source['id'], 'quantity': quantity, 'expiryDate': source['expiryDate']};
      source['available'] = (source['available'] as int) - quantity;
      if (itemStatus == 'reserved') {
        source['reserved'] = (source['reserved'] as int) + quantity;
      } else {
        source['quantity'] = (source['quantity'] as int) - quantity;
      }
      final line = <String, dynamic>{
        'allocationId': allocationId, 'godownId': godownId, 'campId': camp.id, 'campName': camp.name, 'itemId': source['itemId'], 'itemName': source['itemName'],
        'unit': source['unit'], 'packageSize': source['packageSize'], 'quantity': quantity, 'recommended': quantity, 'score': integer(30, 80),
        'explanation': 'Historical demonstration allocation', 'overrideReason': '', 'batches': [pick], 'shipmentId': shipmentId,
      };
      if (itemStatus != 'received') openLines.add(line);
      await writer.set('allocation_items/$allocationId-line', {...line, ..._stamp(itemStatus, days)});
      await writer.set('allocations/$allocationId', {
        'godownId': godownId, 'godownName': godownName, 'campIds': [camp.id], 'periodDays': 3, 'expectedDelivery': _day(2 - days), 'method': 'baseline', 'modelVersion': '1.0.0',
        'decisions': [{...line, 'batches': null}], ..._stamp('approved', days),
      });
      if (shipmentId == null) continue;
      await writer.set('shipments/$shipmentId', {
        'allocationId': allocationId, 'campId': camp.id, 'campName': camp.name, 'godownId': godownId, 'godownName': godownName,
        'vehicleNumber': 'KL07AB${1000 + n}', 'driverName': 'Driver ${n + 1}', 'driverContact': '9000000888', 'expectedArrival': _day(2 - days),
        'dispatchDate': itemStatus == 'reserved' ? null : _ago(days),
        'items': [
          {
            'allocationItemId': '$allocationId-line', 'itemId': source['itemId'], 'name': source['itemName'], 'unit': source['unit'], 'packageSize': source['packageSize'],
            'allocated': quantity, 'packed': quantity, if (stage == 'received') ...{'received': quantity, 'missing': 0, 'damaged': 0}, 'batches': [pick],
          }
        ],
        ..._stamp(stage, days),
      });
      const stages = ['requested', 'approved', 'reserved', 'packing', 'packed', 'dispatched', 'in_transit', 'arrived', 'received'];
      for (var s = 0; s <= stages.indexOf(stage); s++) {
        await writer.set('shipment_events/$shipmentId-$s', {
          'shipmentId': shipmentId, 'campId': camp.id, 'godownId': godownId, 'stage': stages[s], 'location': s < 6 ? 'Godown' : camp.name, 'notes': '', 'photoUrl': '',
          'updatedByName': 'Seed', 'timestamp': _ago(days - s * 0.02), ..._stamp(stages[s], days),
        });
      }
    }
    for (final source in stock) {
      final data = {...source}..remove('id');
      final id = source['id'] as String;
      await writer.set('stock_batches/$id', {...data, ..._stamp('active')});
      await writer.set('stock_transactions/add-$id', {'godownId': data['godownId'], 'itemId': data['itemId'], 'itemName': data['itemName'], 'unit': data['unit'], 'batchId': id, 'type': 'add', 'quantity': data['quantity'], 'remarks': 'Opening stock', ..._stamp('recorded', 20)});
    }

    for (var i = 0; i < camps.length; i++) {
      final camp = camps[i];
      for (final id in staple) {
        final item = _items.firstWhere((x) => x[0] == id);
        await writer.set('camp_inventory/${camp.id}_$id', {'campId': camp.id, 'itemId': id, 'itemName': item[1], 'unit': item[3], 'quantity': (item[4] as int) * integer(0, 3), 'lastDeliveryAt': _ago(i), ..._stamp('current')});
        for (var d = 1; d <= 90; d++) {
          await writer.set('demand_history/${camp.id}-$id-$d', {'campId': camp.id, 'itemId': id, 'consumed': (item[6] as int) * integer(30, 60), 'date': _day(-d), 'synthetic': true, ..._stamp('recorded', d)});
        }
      }
    }

    for (var n = 0; n < 30; n++) {
      final camp = camps[n % 5];
      final item = _items.firstWhere((x) => x[0] == staple[n % staple.length]);
      final open = n < 8;
      final quantity = (item[4] as int) * integer(3, 10);
      await writer.set('supply_requests/sr${_pad(n + 1)}', {
        'campId': camp.id, 'campName': camp.name, 'urgency': ['normal', 'high', 'critical'][n % 3], 'requiredBy': _day(open ? 3 : -n), 'reason': 'Stock running low', 'notes': '',
        'itemIds': [item[0]], 'items': [{'itemId': item[0], 'name': item[1], 'unit': item[3], 'quantity': quantity, 'available': 0, 'allocated': open ? 0 : quantity, 'received': open ? 0 : quantity}],
        ..._stamp(open ? 'pending' : 'fulfilled', open ? 1 : n),
      });
    }

    for (var n = 0; n < 20; n++) {
      final citizen = citizens[n % 5];
      await writer.set('distributions/dist${_pad(n + 1)}', {
        'campId': 'camp1', 'campName': camps[0].name, 'memberId': 'member-${citizen.id}', 'recipientName': citizen.person['fullName'], 'citizenId': citizen.id,
        'householdId': citizen.person['householdId'], 'itemId': 'rice', 'itemName': 'Rice', 'unit': 'g', 'quantity': 300, 'type': 'individual', 'remarks': '',
        'distributedAt': _ago(n / 4), ..._stamp('distributed', n / 4),
      });
    }

    await _model(writer);
    await writer.set('app_settings/general', {'name': 'Relief Camp Management', ..._stamp('active')});
    for (final camp in camps) {
      await writer.set('camp_demand_summaries/${camp.id}', _summary(camp.id, members, openLines));
    }
    await writer.set('audit_logs/seed', {'action': 'seed', 'target': 'database', 'details': <String, dynamic>{}, ..._stamp('recorded')});
    await writer.flush();
    return DemoSummary(citizens.length, camps.length, citizens.first.id, citizens.first.person['dob'], '+919000000001');
  }

  Json _summary(String campId, List<Json> allMembers, List<Json> lines) {
    final members = allMembers.where((m) => m['campId'] == campId).toList();
    final cohorts = <String, Json>{};
    for (final member in members) {
      List<String> sorted(String field) => List<String>.from(member[field] as List)..sort();
      final cohort = <String, dynamic>{'ageCategory': member['ageCategory'], 'flags': sorted('flags'), 'restrictions': sorted('restrictions'), 'allergies': sorted('allergies')};
      final entry = cohorts.putIfAbsent(jsonEncode(cohort), () => {...cohort, 'count': 0});
      entry['count'] = (entry['count'] as int) + 1;
    }
    final incoming = <String, int>{};
    for (final line in lines.where((l) => l['campId'] == campId)) {
      incoming[line['itemId']] = (incoming[line['itemId']] ?? 0) + (line['quantity'] as int);
    }
    final dayAgo = _shift(1).millisecondsSinceEpoch;
    return {
      'campId': campId, 'population': members.length, 'vulnerable': members.where((m) => (m['flags'] as List).isNotEmpty).length, 'provisional': 0,
      'cohorts': cohorts.values.toList(), 'admissionTimes': [for (final m in members) if ((m['admittedMillis'] as int) >= dayAgo) m['admittedMillis']],
      'incoming': incoming, 'version': 1, ..._stamp('current'),
    };
  }
}
