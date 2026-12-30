import '../../core/constants/constants.dart';
import '../../core/utils/age.dart';
import 'operation.dart';
import 'summary.dart';

Json memberRecord(Json person, Json health, Json extra) => {
      'name': person['fullName'],
      'dob': person['dob'],
      'ageCategory': ageCategory(DateTime.parse(person['dob'])),
      'gender': person['gender'],
      'phone': person['phone'] ?? '',
      'flags': vulnerabilityFlags(health).toList(),
      'restrictions': health['restrictions'] ?? <String>[],
      'allergies': health['allergies'] ?? <String>[],
      'mobility': health['mobility'] == true,
      'localBodyId': person['localBodyId'] ?? '',
      ...extra,
    };

class Admission {
  Admission(this.campId, this.camp, this.summary);

  final String campId;
  final Json camp;
  final Json summary;
}

mixin CampOperations on OperationBase {
  Future<Admission> readAdmission(Tx tx, String campId, List<String> lockKeys, {int incoming = 0}) async {
    final camp = await tx.get('camps/$campId');
    if (camp == null) fail('Camp not found');
    final adding = incoming > 0 ? incoming : lockKeys.length;
    if (camp['status'] == 'full' || (camp['occupancy'] as num? ?? 0) + adding > (camp['maxCapacity'] as num)) fail('The camp does not have enough free capacity');
    if (camp['status'] != 'active') fail('The camp is not accepting admissions');
    if (lockKeys.toSet().length != lockKeys.length) fail('The same person is listed twice');
    for (final key in lockKeys) {
      if (await tx.get('active_admissions/$key') != null) fail('This person already has an active camp admission');
    }
    return Admission(campId, camp, summaryOf(await tx.get('camp_demand_summaries/$campId'), campId));
  }

  List<String> writeAdmission(Tx tx, Admission admission, List<Json> records) {
    var summary = admission.summary;
    final ids = <String>[];
    for (final record in records) {
      final id = tx.newId('camp_members');
      final member = {
        ...record,
        'campId': admission.campId,
        'campName': admission.camp['name'],
        'admittedAt': now,
        'admittedMillis': DateTime.now().millisecondsSinceEpoch,
        'registeredBy': actor.uid,
        'transferRequest': null,
      };
      summary = applyMember(summary, member, 1);
      tx.set('camp_members/$id', {...member, ...created('active')});
      tx.set('active_admissions/${record['lockKey']}', {'memberId': id, 'campId': admission.campId, ...created('active')});
      ids.add(id);
    }
    final occupancy = (admission.camp['occupancy'] as num? ?? 0).toInt() + records.length;
    tx.update('camps/${admission.campId}', {
      'occupancy': occupancy,
      'status': occupancy >= (admission.camp['maxCapacity'] as num) ? 'full' : admission.camp['status'],
      ...updated(),
    });
    writeSummary(tx, summary);
    return ids;
  }

  void _release(Tx tx, String campId, Json camp) {
    final occupancy = ((camp['occupancy'] as num? ?? 0).toInt() - 1).clamp(0, 1 << 31);
    tx.update('camps/$campId', {
      'occupancy': occupancy,
      'status': camp['status'] == 'full' && occupancy < (camp['maxCapacity'] as num) ? 'active' : camp['status'],
      ...updated(),
    });
  }

  void _moveCitizen(Tx tx, String citizenId, String? campId, String? memberId) {
    for (final collection in ['citizens', 'citizen_directory']) {
      tx.update('$collection/$citizenId', {'currentCampId': campId, 'currentMemberId': memberId, ...updated()});
    }
  }

  Future<Json> admitCitizens(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final campId = documentId(data, 'campId');
    requireCamp(campId);
    final reason = text(data, 'admissionReason');
    final citizenIds = List<String>.from(data['citizenIds'] as List? ?? const []);
    if (citizenIds.isEmpty || citizenIds.length > 8 || citizenIds.any((id) => id.isEmpty || id.contains('/'))) fail('Select between 1 and 8 citizens at a time');
    if (data['identityVerified'] != true) fail('Confirm that identity was verified');
    await transaction((tx) async {
      final records = <Json>[];
      for (final id in citizenIds) {
        final person = await tx.get('citizen_directory/$id');
        if (person == null) fail('Citizen not found');
        if (person['currentCampId'] != null) fail('${person['fullName']} already has an active camp admission');
        final health = await tx.get('citizen_health/$id') ?? {};
        final last4 = '${person['phoneLast4'] ?? ''}';
        records.add(memberRecord({...person, 'phone': last4.isEmpty ? '' : '******$last4'}, health, {
          'citizenId': id,
          'householdId': person['householdId'],
          'provisional': false,
          'admissionReason': reason,
          'lockKey': id,
        }));
      }
      final admission = await readAdmission(tx, campId, citizenIds);
      final members = writeAdmission(tx, admission, records);
      for (var i = 0; i < citizenIds.length; i++) {
        _moveCitizen(tx, citizenIds[i], campId, members[i]);
        notify(tx, 'citizen:${citizenIds[i]}', 'Camp admission recorded', 'Admitted to ${admission.camp['name']}.', 'home');
      }
      audit(tx, 'camp.admit', 'camps/$campId', {'count': citizenIds.length});
    });
    return {'admitted': citizenIds.length};
  }

  Future<Json> _activeMember(Tx tx, String memberId) async {
    final member = await tx.get('camp_members/$memberId');
    if (member == null || member['status'] != 'active') fail('Active admission not found');
    return member;
  }

  Future<Json> dischargeMember(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final memberId = documentId(data, 'memberId');
    final reason = text(data, 'reason');
    await transaction((tx) async {
      final member = await _activeMember(tx, memberId);
      final campId = member['campId'] as String;
      requireCamp(campId);
      final camp = (await tx.get('camps/$campId'))!;
      final summary = summaryOf(await tx.get('camp_demand_summaries/$campId'), campId);
      tx.update('camp_members/$memberId', {'status': 'discharged', 'dischargedAt': now, 'dischargeReason': reason, 'transferRequest': null, ...updated()});
      tx.delete('active_admissions/${member['lockKey']}');
      final citizenId = member['citizenId'] as String?;
      if (citizenId != null) {
        _moveCitizen(tx, citizenId, null, null);
        notify(tx, 'citizen:$citizenId', 'Camp discharge recorded', 'Discharged from ${camp['name']}.', 'history');
      }
      _release(tx, campId, camp);
      writeSummary(tx, applyMember(summary, member, -1));
      audit(tx, 'camp.discharge', 'camp_members/$memberId');
    });
    return {'memberId': memberId};
  }

  Future<Json> requestTransfer(Json data) async {
    requireRole([Roles.volunteer]);
    final memberId = documentId(data, 'memberId');
    final toCampId = documentId(data, 'toCampId');
    final reason = text(data, 'reason');
    await transaction((tx) async {
      final member = await _activeMember(tx, memberId);
      requireCamp(member['campId']);
      if (member['campId'] == toCampId) fail('Choose a different camp');
      final target = await tx.get('camps/$toCampId');
      if (target == null) fail('Camp not found');
      tx.update('camp_members/$memberId', {'transferRequest': {'toCampId': toCampId, 'toCampName': target['name'], 'reason': reason}, ...updated()});
      for (final audience in ['camp:$toCampId', 'role:admin']) {
        notify(tx, audience, 'Camp transfer requested', 'A transfer is waiting for approval.', 'transfers', memberId);
      }
      audit(tx, 'camp.transfer_request', 'camp_members/$memberId', {'toCampId': toCampId});
    });
    return {'memberId': memberId};
  }

  Future<Json> decideTransfer(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final memberId = documentId(data, 'memberId');
    final accept = data['accept'] == true;
    await transaction((tx) async {
      final member = await _activeMember(tx, memberId);
      if (member['transferRequest'] == null) fail('No transfer is pending');
      final transfer = Map<String, dynamic>.from(member['transferRequest'] as Map);
      final toCampId = transfer['toCampId'] as String;
      requireCamp(toCampId);
      if (!accept) {
        tx.update('camp_members/$memberId', {'transferRequest': null, ...updated()});
        audit(tx, 'camp.transfer_decline', 'camp_members/$memberId');
        return;
      }
      final fromCampId = member['campId'] as String;
      final admission = await readAdmission(tx, toCampId, const [], incoming: 1);
      final source = (await tx.get('camps/$fromCampId'))!;
      final sourceSummary = summaryOf(await tx.get('camp_demand_summaries/$fromCampId'), fromCampId);
      final record = {...member}..removeWhere((key, _) => ['createdAt', 'createdBy', 'updatedAt', 'updatedBy', 'status'].contains(key));
      tx.update('camp_members/$memberId', {
        'status': 'transferred',
        'dischargedAt': now,
        'dischargeReason': transfer['reason'],
        'transferDestination': transfer['toCampName'],
        'transferRequest': null,
        ...updated(),
      });
      final newMemberId = writeAdmission(tx, admission, [{...record, 'admissionReason': 'Transfer from ${source['name']}'}]).single;
      final citizenId = member['citizenId'] as String?;
      if (citizenId != null) {
        _moveCitizen(tx, citizenId, toCampId, newMemberId);
        notify(tx, 'citizen:$citizenId', 'Camp transfer completed', 'You are now registered at ${admission.camp['name']}.', 'home');
      }
      if (member['requestId'] != null) tx.update('citizen_requests/${member['requestId']}', {'memberId': newMemberId, 'campId': toCampId, ...updated()});
      _release(tx, fromCampId, source);
      writeSummary(tx, applyMember(sourceSummary, member, -1));
      audit(tx, 'camp.transfer', 'camp_members/$memberId', {'to': toCampId});
    });
    return {'memberId': memberId};
  }

  Future<Json> updateAdmission(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final memberId = documentId(data, 'memberId');
    final reason = text(data, 'admissionReason');
    final special = text(data, 'specialRequirements', required: false, max: 1000);
    await transaction((tx) async {
      final member = await _activeMember(tx, memberId);
      requireCamp(member['campId']);
      tx.update('camp_members/$memberId', {'admissionReason': reason, 'specialRequirements': special, ...updated()});
      audit(tx, 'camp.admission_update', 'camp_members/$memberId');
    });
    return {'memberId': memberId};
  }

  Future<Json> sendAnnouncement(Json data) async {
    requireRole([Roles.admin, Roles.volunteer]);
    final campId = documentId(data, 'campId');
    requireCamp(campId);
    final message = text(data, 'message', max: 300);
    await transaction((tx) async {
      for (final audience in ['camp:$campId', 'members:$campId']) {
        notify(tx, audience, 'Camp announcement', message, 'notifications');
      }
    });
    return {'sent': true};
  }
}
