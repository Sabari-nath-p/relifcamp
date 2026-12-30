import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/constants/constants.dart';
import 'operation.dart';

const _staffRoles = [Roles.officer, Roles.volunteer, Roles.godown];

typedef CreateLogin = Future<String> Function(String email, String password);

mixin AccountOperations on OperationBase {
  CreateLogin get createLogin;
  String? get phoneNumber;

  Json _profile(Json data, String role) {
    List<String> list(Object? value) => value is List ? value.whereType<String>().toList() : [];
    final campId = '${data['campId'] ?? ''}';
    return {
      'name': text(data, 'name', max: 100),
      'phone': text(data, 'phone', max: 20),
      'address': text(data, 'address', required: false),
      'emergencyContact': text(data, 'emergencyContact', required: false, max: 100),
      'joiningDate': text(data, 'joiningDate', required: false, max: 10),
      'localBodyIds': role == Roles.officer ? list(data['localBodyIds']).take(30).toList() : <String>[],
      'campId': role == Roles.volunteer && campId.isNotEmpty ? campId : null,
      'godownIds': role == Roles.godown ? list(data['godownIds']).take(10).toList() : <String>[],
    };
  }

  Future<void> _syncAssignments(String uid, Json before, Json after) async {
    if (after['role'] == Roles.volunteer) {
      for (final campId in {before['campId'], after['campId']}.whereType<String>()) {
        final users = await db.collection('users').where('campId', isEqualTo: campId).get();
        await transaction((tx) async {
          tx.update('camps/$campId', {
            'volunteerContacts': [
              for (final d in users.docs)
                if (d['role'] == Roles.volunteer && d['status'] == 'active') {'name': d['name'], 'phone': d.data()['phone'] ?? ''},
            ],
            ...updated(),
          });
        });
      }
      if (before['campId'] != after['campId'] || before['status'] != after['status']) {
        await transaction((tx) async {
          final assignment = await tx.get('camp_assignments/$uid');
          tx.set('camp_assignments/$uid', {
            'volunteerId': uid,
            'volunteerName': after['name'],
            'campId': after['campId'],
            'history': [...jsonList(assignment?['history']), {'campId': after['campId'], 'status': after['status'], 'at': Timestamp.now()}],
            ...created(after['status']),
          });
        });
      }
    }
    if (after['role'] == Roles.godown) {
      final current = List<String>.from(after['godownIds'] ?? const []);
      final removed = List<String>.from(before['godownIds'] ?? const []).where((id) => !current.contains(id));
      if (removed.isEmpty && current.isEmpty) return;
      await transaction((tx) async {
        for (final id in removed) {
          tx.update('godowns/$id', {'managerId': null, 'managerName': null, ...updated()});
        }
        for (final id in current) {
          tx.update('godowns/$id', {'managerId': uid, 'managerName': after['name'], ...updated()});
        }
      });
    }
  }

  Future<Json> createStaffAccount(Json data) async {
    requireRole([Roles.admin]);
    final role = choice(data, 'role', _staffRoles);
    final email = text(data, 'email', max: 120).toLowerCase();
    final password = text(data, 'password', max: 100);
    if (password.length < 8) fail('The temporary password needs at least 8 characters');
    final record = {..._profile(data, role), 'role': role, 'email': email};
    final uid = await createLogin(email, password);
    await transaction((tx) async {
      tx.set('users/$uid', {...record, ...created('active')});
      audit(tx, 'staff.create', 'users/$uid', {'role': role});
    });
    await _syncAssignments(uid, {}, {...record, 'status': 'active'});
    return {'uid': uid};
  }

  Future<Json> updateStaffAccount(Json data) async {
    requireRole([Roles.admin]);
    final uid = documentId(data, 'uid');
    final before = (await db.doc('users/$uid').get()).data();
    if (before == null || !_staffRoles.contains(before['role'])) fail('Staff account not found');
    final role = data['role'] != null ? choice(data, 'role', _staffRoles) : before['role'] as String;
    final status = data['status'] != null ? choice(data, 'status', ['active', 'inactive']) : before['status'] as String;
    final fields = _profile({...before, ...data}, role);
    await transaction((tx) async {
      tx.update('users/$uid', {...fields, 'role': role, 'status': status, ...updated()});
      audit(tx, 'staff.update', 'users/$uid', {'role': role, 'status': status});
    });
    await _syncAssignments(uid, before, {...before, ...fields, 'role': role, 'status': status});
    return {'uid': uid};
  }

  Future<Json> linkCitizenAccount(Json data) async {
    final phone = phoneNumber;
    if (phone == null) fail('Sign in with your phone number first');
    final citizenId = documentId(data, 'citizenId').toUpperCase();
    final dob = text(data, 'dob', max: 10);
    try {
      await transaction((tx) async {
        tx.set('users/${actor.uid}', {'role': Roles.citizen, 'name': 'Citizen', 'phone': phone, 'citizenId': citizenId, 'dob': dob, ...created('active')});
        tx.update('citizens/$citizenId', {'accountUid': actor.uid, ...updated()});
      });
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied' && error.code != 'not-found') rethrow;
      fail('These details do not match a verified citizen record. Visit your camp or local body office.');
    }
    return {'citizenId': citizenId};
  }
}
