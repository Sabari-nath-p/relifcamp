import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../auth_service.dart';

typedef Json = Map<String, dynamic>;

class OperationError implements Exception {
  OperationError(this.message, {this.details});

  final String message;
  final Object? details;

  @override
  String toString() => message;
}

Never fail(String message, {Object? details}) => throw OperationError(message, details: details);

class ServerTime {
  const ServerTime();
}

const now = ServerTime();

class Union {
  const Union(this.values);

  final List<Object?> values;
}

typedef Recorder = void Function(Session actor, List<String> reads, List<Json> writes);

Object? _encode(Object? value) {
  if (value is ServerTime) return FieldValue.serverTimestamp();
  if (value is Union) return FieldValue.arrayUnion(value.values);
  return value;
}

Json _encodeAll(Json data) => data.map((key, value) => MapEntry(key, _encode(value)));

class Tx {
  Tx(this._db, this._transaction);

  final FirebaseFirestore _db;
  final Transaction _transaction;
  final reads = <String>[];
  final writes = <Json>[];

  Future<Json?> get(String path) async {
    if (writes.isNotEmpty) throw StateError('Read after write: $path');
    reads.add(path);
    return (await _transaction.get(_db.doc(path))).data();
  }

  String newId(String collection) => _db.collection(collection).doc().id;

  void set(String path, Json data, {bool merge = false}) {
    writes.add({'op': merge ? 'merge' : 'set', 'path': path, 'data': data});
    _transaction.set(_db.doc(path), _encodeAll(data), merge ? SetOptions(merge: true) : null);
  }

  void update(String path, Json data) {
    writes.add({'op': 'update', 'path': path, 'data': data});
    _transaction.update(_db.doc(path), _encodeAll(data));
  }

  void delete(String path) {
    writes.add({'op': 'delete', 'path': path});
    _transaction.delete(_db.doc(path));
  }
}

abstract class OperationBase {
  OperationBase(this.db, this.actor, {this.recorder});

  final FirebaseFirestore db;
  final Session actor;
  final Recorder? recorder;

  Future<T> transaction<T>(Future<T> Function(Tx tx) body) async {
    Tx? last;
    final result = await db.runTransaction((transaction) async {
      final tx = last = Tx(db, transaction);
      return body(tx);
    }, timeout: const Duration(seconds: 20));
    recorder?.call(actor, last!.reads, last!.writes);
    return result;
  }

  Future<Json> once(String operation, Json data, Future<Json> Function(Tx tx) body) {
    final path = 'idempotency/${actor.uid}_${operation}_${documentId(data, 'requestId')}';
    return transaction((tx) async {
      final previous = await tx.get(path);
      if (previous != null) return Map<String, dynamic>.from(previous['result'] as Map);
      final result = await body(tx);
      tx.set(path, {'result': result, ...created('done')});
      return result;
    });
  }

  Future<List<String>> ids(Query<Json> query) async => (await query.get()).docs.map((d) => d.id).toList();

  Json created(String status) => {'status': status, 'createdAt': now, 'createdBy': actor.uid, 'updatedAt': now, 'updatedBy': actor.uid};

  Json updated() => {'updatedAt': now, 'updatedBy': actor.uid};

  void audit(Tx tx, String action, String target, [Json details = const {}]) {
    tx.set('audit_logs/${tx.newId('audit_logs')}', {'action': action, 'target': target, 'details': details, 'role': actor.role, ...created('recorded')});
  }

  void notify(Tx tx, String audience, String title, String body, String route, [String refId = '']) {
    tx.set('notifications/${tx.newId('notifications')}', {
      'audience': audience,
      'title': title,
      'body': body,
      'route': route,
      'refId': refId,
      'readBy': <String>[],
      ...created('new'),
    });
  }

  void requireRole(List<String> roles) {
    if (!actor.active || !roles.contains(actor.role)) fail('You are not allowed to do this');
  }

  void requireCamp(String campId) {
    if (actor.role != 'admin' && actor.campId != campId) fail('You are not assigned to this camp');
  }

  void requireGodown(String godownId) {
    if (actor.role != 'admin' && !actor.godownIds.contains(godownId)) fail('You are not assigned to this godown');
  }
}

String text(Json data, String field, {bool required = true, int max = 500}) {
  final value = data[field] ?? '';
  if (value is! String || value.length > max) fail('Invalid $field');
  final trimmed = value.trim();
  if (required && trimmed.isEmpty) fail('$field is required');
  return trimmed;
}

String documentId(Json data, String field) {
  final value = text(data, field, max: 120);
  if (value.contains('/') || value == '.' || value == '..') fail('Invalid $field');
  return value;
}

String choice(Json data, String field, Iterable<String> allowed) {
  final value = text(data, field);
  if (!allowed.contains(value)) fail('Invalid $field');
  return value;
}

int whole(Object? value, String field, {int min = 0}) {
  if (value is! int || value < min) fail('Invalid $field');
  return value;
}

List<Json> jsonList(Object? value) => [for (final entry in (value as List? ?? const [])) Map<String, dynamic>.from(entry as Map)];

String newCode(String prefix) {
  final random = Random.secure();
  return '$prefix-${List.generate(10, (_) => '0123456789ABCDEF'[random.nextInt(16)]).join()}';
}
