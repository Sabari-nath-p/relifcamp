import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import 'camp_operations.dart';
import 'operation.dart';
import 'summary.dart';

String digest(String value) => sha256.convert(utf8.encode(value)).toString().substring(0, 40);

String normalise(String value) => value.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

String phoneDigits(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

({String? strong, String weak}) identityKeys(Json person) {
  final reference = normalise('${person['govIdRef'] ?? ''}');
  return (
    strong: reference.isNotEmpty && person['govIdType'] != 'none' ? digest('id|${person['govIdType']}|$reference') : null,
    weak: digest('person|${normalise('${person['fullName']}')}|${person['dob']}'),
  );
}

const _privateFields = ['govIdType', 'govIdRef', 'maskedAadhaar', 'altPhone', 'emergencyContact', 'bloodGroup'];
const _healthFields = ['pregnant', 'lactating', 'disability', 'mobility', 'conditions', 'allergies', 'restrictions', 'specialNutrition', 'notes'];

Json parsePerson(Json data) {
  String optional(String field, [int max = 200]) => text(data, field, required: false, max: max);
  List<String> pick(Object? value, Iterable<String> allowed) => value is List ? allowed.where(value.contains).toList() : [];
  final dob = text(data, 'dob', max: 10);
  final birth = DateTime.tryParse(dob);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dob) || birth == null || isoDate(birth) != dob || birth.isAfter(DateTime.now()) || birth.year < 1900) {
    fail('Enter a valid date of birth');
  }
  final phone = optional('phone', 20);
  if (phone.isNotEmpty && phoneDigits(phone).length != 10) fail('Phone numbers need 10 digits');
  final govIdRef = optional('govIdRef', 40);
  if (RegExp(r'^\d{12}$').hasMatch(govIdRef.replaceAll(RegExp(r'[\s-]'), ''))) fail('Do not store full Aadhaar numbers');
  final masked = optional('maskedAadhaar', 14);
  if (masked.isNotEmpty && !RegExp(r'^X{4}-X{4}-\d{4}$').hasMatch(masked)) fail('Masked Aadhaar must look like XXXX-XXXX-1234');
  final gender = choice(data, 'gender', genderLabels.keys);
  final govIdType = optional('govIdType', 20);
  final relationship = optional('relationship', 40);
  return {
    'fullName': text(data, 'fullName', max: 100),
    'dob': dob,
    'gender': gender,
    'phone': phone,
    'altPhone': optional('altPhone', 20),
    'emergencyContact': optional('emergencyContact', 100),
    'bloodGroup': optional('bloodGroup', 5),
    'govIdType': govIdType.isEmpty ? 'none' : govIdType,
    'govIdRef': govIdRef,
    'maskedAadhaar': masked,
    'houseName': optional('houseName'),
    'houseNumber': optional('houseNumber', 40),
    'street': optional('street'),
    'district': optional('district', 100),
    'block': optional('block', 100),
    'localBodyId': documentId(data, 'localBodyId'),
    'wardId': optional('wardId', 120),
    'postalCode': optional('postalCode', 10),
    'address': text(data, 'address'),
    'householdId': optional('householdId', 40).toUpperCase().replaceAll('/', ''),
    'relationship': relationship.isEmpty ? 'Self' : relationship,
    'pregnant': gender == 'female' && data['pregnant'] == true,
    'lactating': gender == 'female' && data['lactating'] == true,
    'disability': data['disability'] == true,
    'mobility': data['mobility'] == true,
    'conditions': pick(data['conditions'], conditionLabels.keys),
    'allergies': pick(data['allergies'], allergenLabels.keys),
    'restrictions': pick(data['restrictions'], restrictionLabels.keys),
    'specialNutrition': optional('specialNutrition'),
    'notes': optional('notes', 1000),
  };
}

class CitizenPlan {
  CitizenPlan(this.citizenId, this.person, this.householdId);

  final String citizenId;
  final Json person;
  final String householdId;
  Json? citizen;
  Json? privateData;
  Json? household;
  Json? previousHousehold;
  final keys = <String, List<String>>{};
  var strongDuplicates = <String>[];
  var weakDuplicates = <String>[];

  void rejectDuplicates(bool confirmDistinct) {
    if (strongDuplicates.isNotEmpty) fail('This identity document is already registered to ${strongDuplicates.join(', ')}');
    if (weakDuplicates.isNotEmpty && !confirmDistinct) {
      fail('Possible duplicate of ${weakDuplicates.join(', ')} (same name and date of birth)', details: {'possibleDuplicate': weakDuplicates});
    }
  }
}

mixin CitizenOperations on CampOperations {
  Future<CitizenPlan> readCitizen(Tx tx, String citizenId, Json person, {required bool exists}) async {
    final citizen = exists ? await tx.get('citizens/$citizenId') : null;
    if (exists && citizen == null) fail('Citizen not found');
    final given = person['householdId'] as String;
    final householdId = given.isNotEmpty ? given : (citizen?['householdId'] as String? ?? newCode('HH'));
    final plan = CitizenPlan(citizenId, person, householdId)..citizen = citizen;
    plan.privateData = exists ? await tx.get('citizen_private/$citizenId') : null;
    final sameHousehold = citizen?['householdId'] == householdId;
    if (given.isNotEmpty || sameHousehold) {
      plan.household = await tx.get('households/$householdId');
      if (plan.household == null) fail('Household $householdId does not exist');
      if (plan.household!['localBodyId'] != person['localBodyId'] && !sameHousehold) fail('That household belongs to another local body');
    }
    if (citizen != null && !sameHousehold) plan.previousHousehold = await tx.get('households/${citizen['householdId']}');

    final current = identityKeys(person);
    final old = plan.privateData == null ? null : identityKeys({...plan.privateData!, 'fullName': citizen!['fullName'], 'dob': citizen['dob']});
    for (final key in {current.strong, current.weak, old?.strong, old?.weak}.whereType<String>()) {
      plan.keys[key] = List<String>.from((await tx.get('identity_keys/$key'))?['citizenIds'] ?? const []);
    }
    List<String> others(String? key) => (plan.keys[key] ?? const []).where((id) => id != citizenId).toList();
    plan.strongDuplicates = others(current.strong);
    plan.weakDuplicates = others(current.weak);
    return plan;
  }

  Json directoryEntry(Json person, String householdId) => {
        'fullName': person['fullName'],
        'nameLower': '${person['fullName']}'.toLowerCase(),
        'dob': person['dob'],
        'gender': person['gender'],
        'phoneHash': '${person['phone']}'.isEmpty ? '' : digest('phone|${phoneDigits(person['phone'])}'),
        'phoneLast4': '${person['phone']}'.isEmpty ? '' : phoneDigits(person['phone']).substring(6),
        'referenceHash': '${person['govIdRef']}'.isEmpty ? '' : digest('ref|${normalise(person['govIdRef'])}'),
        'householdId': householdId,
        'localBodyId': person['localBodyId'],
        'wardId': person['wardId'],
      };

  void writeCitizen(Tx tx, CitizenPlan plan, {Json camp = const {}}) {
    final person = plan.person;
    final id = plan.citizenId;
    final record = {...person}..removeWhere((key, _) => _privateFields.contains(key) || _healthFields.contains(key));
    final scope = {'localBodyId': person['localBodyId'], 'householdId': plan.householdId};
    final stamp = plan.citizen == null ? created('verified') : updated();

    final current = identityKeys(person);
    for (final entry in plan.keys.entries) {
      final ids = entry.value.where((c) => c != id).toList();
      if (entry.key == current.strong || entry.key == current.weak) ids.add(id);
      tx.set('identity_keys/${entry.key}', {'citizenIds': ids, ...updated()}, merge: true);
    }

    tx.set('citizens/$id', {...record, 'nameLower': '${record['fullName']}'.toLowerCase(), 'phoneDigits': phoneDigits(record['phone']), 'householdId': plan.householdId, ...camp, ...stamp}, merge: true);
    tx.set('citizen_directory/$id', {...directoryEntry(person, plan.householdId), ...camp, ...stamp}, merge: true);
    tx.set('citizen_private/$id', {for (final f in _privateFields) f: person[f], ...scope, ...stamp}, merge: true);
    tx.set('citizen_health/$id', {for (final f in _healthFields) f: person[f], ...scope, ...stamp}, merge: true);

    final household = plan.household;
    if (household == null) {
      tx.set('households/${plan.householdId}', {
        'localBodyId': person['localBodyId'],
        'wardId': person['wardId'],
        'headName': person['fullName'],
        'memberIds': [id],
        'memberCount': 1,
        ...created('active'),
      });
    } else {
      final members = {...List<String>.from(household['memberIds'] ?? const []), id}.toList();
      tx.update('households/${plan.householdId}', {
        'memberIds': members,
        'memberCount': members.length,
        if (person['relationship'] == 'Self') 'headName': person['fullName'],
        ...updated(),
      });
    }
    if (plan.previousHousehold != null) {
      final members = List<String>.from(plan.previousHousehold!['memberIds'] ?? const [])..remove(id);
      tx.update('households/${plan.citizen!['householdId']}', {'memberIds': members, 'memberCount': members.length, ...updated()});
    }
  }

  Future<Json> saveCitizen(Json data) async {
    requireRole([Roles.admin, Roles.officer]);
    final person = parsePerson(data);
    if (actor.role == Roles.officer && !actor.localBodyIds.contains(person['localBodyId'])) fail('This local body is not assigned to you');
    final existing = data['citizenId'] != null;
    final citizenId = existing ? documentId(data, 'citizenId') : newCode('CIT');
    await transaction((tx) async {
      final plan = await readCitizen(tx, citizenId, person, exists: existing);
      plan.rejectDuplicates(data['confirmDistinct'] == true);
      writeCitizen(tx, plan);
      audit(tx, existing ? 'citizen.update' : 'citizen.register', 'citizens/$citizenId');
    });
    return {'citizenId': citizenId};
  }

  Future<Json> searchCitizens(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final query = text(data, 'query', max: 60);
    if (query.length < 3) fail('Enter at least 3 characters');
    final directory = db.collection('citizen_directory');
    final found = <String, Json>{};
    Future<void> add(Query<Json> q) async {
      for (final doc in (await q.get()).docs) {
        found[doc.id] = doc.data();
      }
    }

    if (query.toUpperCase().startsWith('CIT-') && !query.contains('/')) {
      final doc = await directory.doc(query.toUpperCase()).get();
      if (doc.exists) found[doc.id] = doc.data()!;
    } else if (RegExp(r'^[+\d\s-]{10,}$').hasMatch(query)) {
      await add(directory.where('phoneHash', isEqualTo: digest('phone|${phoneDigits(query)}')).limit(20));
    } else {
      final lower = query.toLowerCase();
      await add(directory.where('nameLower', isGreaterThanOrEqualTo: lower).where('nameLower', isLessThan: '$lower\uf8ff').limit(20));
      await add(directory.where('referenceHash', isEqualTo: digest('ref|${normalise(query)}')).limit(5));
    }
    Json minimal(String id, Json c) => {
          'id': id,
          'fullName': c['fullName'],
          'dob': c['dob'],
          'gender': c['gender'],
          'phone': '${c['phoneLast4'] ?? ''}'.isEmpty ? '' : '******${c['phoneLast4']}',
          'householdId': c['householdId'],
          'admitted': c['currentCampId'] != null,
        };
    final results = <Json>[];
    for (final entry in found.entries) {
      final household = await directory.where('householdId', isEqualTo: entry.value['householdId']).limit(25).get();
      results.add({
        ...minimal(entry.key, entry.value),
        'household': [for (final d in household.docs) if (d.id != entry.key) minimal(d.id, d.data())],
      });
    }
    return {'results': results};
  }

  Future<Json> submitCitizenRequest(Json data) async {
    requireRole([Roles.volunteer]);
    final campId = actor.campId;
    if (campId.isEmpty) fail('No camp is assigned to you');
    final person = parsePerson(data);
    final given = text(data, 'admissionReason', required: false);
    final reason = given.isEmpty ? 'Disaster displacement' : given;
    final resubmit = data['id'] != null;
    final requestId = resubmit ? documentId(data, 'id') : 'REQ-${documentId(data, 'requestId')}';
    final keys = identityKeys(person);
    final lockKey = keys.strong ?? keys.weak;

    await transaction((tx) async {
      final previous = await tx.get('citizen_requests/$requestId');
      if (previous != null && !resubmit) return;
      if (resubmit && (previous?['status'] != 'correction_required' || previous?['campId'] != campId)) fail('This request cannot be edited');
      final duplicates = <String>{};
      for (final key in [keys.strong, keys.weak].whereType<String>()) {
        duplicates.addAll(List<String>.from((await tx.get('identity_keys/$key'))?['citizenIds'] ?? const []));
      }
      var memberId = previous?['memberId'] as String?;
      final extra = {'requestId': requestId, 'provisional': true, 'admissionReason': reason};
      if (memberId == null) {
        final admission = await readAdmission(tx, campId, [lockKey]);
        memberId = writeAdmission(tx, admission, [memberRecord(person, person, {...extra, 'lockKey': lockKey})]).single;
      } else {
        final member = (await tx.get('camp_members/$memberId'))!;
        var summary = summaryOf(await tx.get('camp_demand_summaries/$campId'), campId);
        final changed = {...member, ...memberRecord(person, person, extra), 'admittedMillis': member['admittedMillis']};
        if (member['status'] == 'active') summary = applyMember(applyMember(summary, member, -1), changed, 1);
        tx.update('camp_members/$memberId', {...changed, ...updated()});
        writeSummary(tx, summary);
      }
      tx.set('citizen_requests/$requestId', {
        'type': 'registration',
        'campId': campId,
        'memberId': memberId,
        'data': person,
        'fullName': person['fullName'],
        'localBodyId': person['localBodyId'],
        'admissionReason': reason,
        'duplicates': duplicates.toList(),
        'history': [...jsonList(previous?['history']), {'action': previous == null ? 'submitted' : 'resubmitted', 'by': actor.name, 'at': Timestamp.now()}],
        'submittedBy': previous?['submittedBy'] ?? actor.uid,
        'reviewNote': '',
        ...created('pending'),
      });
      notify(tx, 'role:admin', 'New citizen verification request', 'A registration is waiting for review.', 'verification', requestId);
      audit(tx, 'request.submit', 'citizen_requests/$requestId');
    });
    return {'id': requestId};
  }

  Future<Json> reviewCitizenRequest(Json data) async {
    requireRole([Roles.admin]);
    final id = documentId(data, 'id');
    final action = choice(data, 'action', ['under_review', 'approve', 'reject', 'correction']);
    final note = text(data, 'note', required: action == 'reject' || action == 'correction');
    final status = {'under_review': 'under_review', 'approve': 'approved', 'reject': 'rejected', 'correction': 'correction_required'}[action]!;
    await transaction((tx) async {
      final request = await tx.get('citizen_requests/$id');
      if (request == null || request['type'] != 'registration') fail('Request not found');
      if (['approved', 'rejected'].contains(request['status'])) fail('This request is already closed');
      String? citizenId;
      if (action == 'approve') {
        final person = Map<String, dynamic>.from(request['data'] as Map);
        citizenId = newCode('CIT');
        final member = await tx.get('camp_members/${request['memberId']}');
        final campId = member?['campId'] as String?;
        final summary = campId == null ? null : await tx.get('camp_demand_summaries/$campId');
        final plan = await readCitizen(tx, citizenId, person, exists: false);
        plan.rejectDuplicates(data['confirmDistinct'] == true);
        final admitted = member?['status'] == 'active';
        writeCitizen(tx, plan, camp: {'currentCampId': admitted ? campId : null, 'currentMemberId': admitted ? request['memberId'] : null});
        if (member != null) {
          tx.update('camp_members/${request['memberId']}', {'citizenId': citizenId, 'householdId': plan.householdId, 'provisional': false, ...updated()});
          if (admitted) {
            final current = summaryOf(summary, campId!);
            writeSummary(tx, {...current, 'provisional': ((current['provisional'] as num).toInt() - 1).clamp(0, 1 << 31)});
          }
        }
      }
      tx.update('citizen_requests/$id', {
        'status': status,
        'reviewNote': note,
        'citizenId': ?citizenId,
        'history': [...jsonList(request['history']), {'action': status, 'note': note, 'by': actor.name, 'at': Timestamp.now()}],
        ...updated(),
      });
      if (action != 'under_review') {
        notify(tx, 'uid:${request['submittedBy']}', 'Citizen registration ${status.replaceAll('_', ' ')}', 'Open the request to see details.', 'request', id);
      }
      if (citizenId != null) notify(tx, 'citizen:$citizenId', 'Profile verified', 'Your registration was approved.', 'profile', id);
      audit(tx, 'request.$status', 'citizen_requests/$id');
    });
    return {'id': id};
  }

  Future<Json> submitCorrectionRequest(Json data) async {
    requireRole([Roles.citizen]);
    final message = text(data, 'message', max: 1000);
    final id = db.collection('citizen_requests').doc().id;
    await transaction((tx) async {
      tx.set('citizen_requests/$id', {
        'type': 'correction',
        'citizenId': actor.citizenId,
        'fullName': actor.name,
        'message': message,
        'submittedBy': actor.uid,
        'history': <Json>[],
        'reviewNote': '',
        ...created('pending'),
      });
      notify(tx, 'role:admin', 'Profile correction requested', 'A citizen asked for a record correction.', 'verification', id);
    });
    return {'id': id};
  }

  Future<Json> resolveCorrection(Json data) async {
    requireRole([Roles.admin]);
    final id = documentId(data, 'id');
    final status = choice(data, 'status', ['approved', 'rejected']);
    final note = text(data, 'note');
    await transaction((tx) async {
      final request = await tx.get('citizen_requests/$id');
      if (request == null || request['type'] != 'correction' || request['status'] != 'pending') fail('Request not found');
      tx.update('citizen_requests/$id', {'status': status, 'reviewNote': note, ...updated()});
      notify(tx, 'uid:${request['submittedBy']}', 'Profile correction $status', 'Open your profile for details.', 'profile', id);
      audit(tx, 'correction.$status', 'citizen_requests/$id');
    });
    return {'id': id};
  }
}
