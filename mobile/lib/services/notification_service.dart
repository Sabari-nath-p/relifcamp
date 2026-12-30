import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../core/constants/constants.dart';
import 'auth_service.dart';

class NotificationService {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;

  Future<List<String>> audiences() async {
    final current = session;
    final list = ['uid:${current.uid}', 'role:${current.role}'];
    if (current.role == Roles.volunteer && current.campId.isNotEmpty) list.add('camp:${current.campId}');
    if (current.role == Roles.citizen) {
      final citizen = (await FirebaseFirestore.instance.doc('citizens/${current.citizenId}').get()).data();
      list.add('citizen:${current.citizenId}');
      if (current.householdId.isNotEmpty) list.add('household:${current.householdId}');
      if (citizen?['currentCampId'] != null) list.add('members:${citizen!['currentCampId']}');
    }
    return list;
  }

  Query<Map<String, dynamic>> query(List<String> audiences) =>
      FirebaseFirestore.instance.collection('notifications').where('audience', whereIn: audiences).orderBy('createdAt', descending: true).limit(100);

  Future<void> start(GlobalKey<ScaffoldMessengerState> messenger, void Function(String route, String refId) open) async {
    await stop();
    var first = true;
    final uid = session.uid;
    _subscription = query(await audiences()).snapshots().listen((snapshot) {
      if (first) {
        first = false;
        return;
      }
      for (final change in snapshot.docChanges) {
        final data = change.doc.data();
        if (change.type != DocumentChangeType.added || data == null || data['createdBy'] == uid) continue;
        messenger.currentState?.showSnackBar(SnackBar(
          content: Text('${data['title']}'),
          action: SnackBarAction(label: 'Open', onPressed: () => open('${data['route']}', '${data['refId']}')),
        ));
      }
    }, onError: (Object error) => debugPrint('Notifications unavailable: $error'));
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

final notificationService = NotificationService();
