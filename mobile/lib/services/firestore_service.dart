import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/utils/format.dart';
import '../models/allocation_models.dart';
import 'auth_service.dart';
import 'demand_service.dart';
import 'operations/operation.dart';
import 'operations/operations.dart';

export 'operations/operation.dart' show Json, OperationError;

typedef JsonQuery = Query<Map<String, dynamic>>;

class CampContext {
  CampContext(this.id, this.camp, this.summary);

  final String id;
  final Json camp;
  final Json summary;
}

class AllocationInputs {
  AllocationInputs({required this.demands, required this.batches, required this.weights, required this.fromCache});

  final Map<String, List<CampDemand>> demands;
  final Map<String, List<StockBatch>> batches;
  final Map<String, double>? weights;
  final bool fromCache;
}

class FirestoreService {
  FirebaseFirestore get db => FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> col(String name) => db.collection(name);

  String newRequestId() => '${DateTime.now().millisecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';

  Future<bool> save(String collection, String? id, Json data, {String status = 'active'}) async {
    final uid = session.uid;
    final reference = col(collection).doc(id);
    final stamped = {...data, 'status': data['status'] ?? status, 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': uid};
    final write = id == null
        ? reference.set({...stamped, 'createdAt': FieldValue.serverTimestamp(), 'createdBy': uid})
        : reference.update(stamped);
    try {
      await write.timeout(const Duration(seconds: 4));
      return true;
    } on TimeoutException {
      return false;
    }
  }

  Future<Json> call(String name, Json data) {
    final user = FirebaseAuth.instance.currentUser;
    final actor = sessionNotifier.value ?? Session(user!.uid, const {});
    return Operations(db, actor, createLogin: authService.createLogin, phoneNumber: user?.phoneNumber).run(name, data);
  }

  Future<Map<String, Json>> map(JsonQuery query) async {
    final snapshot = await query.get();
    return {for (final doc in snapshot.docs) doc.id: doc.data()};
  }

  Future<Map<String, String>> names(String collection, {String field = 'name', JsonQuery? query}) async {
    final docs = await map(query ?? col(collection));
    final entries = docs.entries.map((e) => MapEntry(e.key, '${e.value[field] ?? e.key}')).toList()..sort((a, b) => a.value.compareTo(b.value));
    return Map.fromEntries(entries);
  }

  Future<int> count(JsonQuery query) async => (await query.count().get()).count ?? 0;

  Future<List<Item>> activeItems() async {
    final docs = await map(col('items').where('status', isEqualTo: 'active'));
    return docs.entries.map((e) => Item.fromMap(e.key, e.value)).toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<AllocationInputs> loadAllocationInputs({
    required String godownId,
    required List<Item> items,
    required List<CampContext> camps,
    required int days,
  }) async {
    var fromCache = false;
    Future<List<QueryDocumentSnapshot<Json>>> read(JsonQuery query) async {
      final snapshot = await query.get();
      fromCache = fromCache || snapshot.metadata.isFromCache;
      return snapshot.docs;
    }

    final rules = (await read(col('nutrition_rules'))).map((d) => NutritionRule.fromMap(d.data())).toList();
    final settings = await col('priority_settings').doc('current').get();
    final perCamp = <String, ({List<Json> inventory, List<Json> requests, Json summary})>{};
    for (final camp in camps) {
      final summary = await col('camp_demand_summaries').doc(camp.id).get();
      fromCache = fromCache || summary.metadata.isFromCache;
      final inventory = await read(col('camp_inventory').where('campId', isEqualTo: camp.id));
      final requests = await read(col('supply_requests').where('campId', isEqualTo: camp.id).where('status', whereIn: ['pending', 'under_review', 'partially_allocated']));
      perCamp[camp.id] = (
        inventory: inventory.map((d) => d.data()).toList(),
        requests: requests.map((d) => d.data()).toList(),
        summary: summary.data() ?? {},
      );
    }

    const demandService = DemandService();
    final demands = <String, List<CampDemand>>{};
    final batches = <String, List<StockBatch>>{};
    for (final item in items) {
      final stock = await read(col('stock_batches').where('godownId', isEqualTo: godownId).where('itemId', isEqualTo: item.id));
      batches[item.id] = [
        for (final d in stock) StockBatch(id: d.id, available: (d['available'] as num).toInt(), expiry: toDate(d['expiryDate'])),
      ];
      demands[item.id] = [
        for (final camp in camps)
          () {
            final data = perCamp[camp.id]!;
            final summary = data.summary;
            final result = demandService.calculate(
              cohorts: [for (final c in (summary['cohorts'] as List? ?? const [])) Cohort.fromMap(Map<String, dynamic>.from(c))],
              item: item,
              rules: rules,
              days: days,
            );
            final inventory = data.inventory.where((i) => i['itemId'] == item.id).firstOrNull;
            var urgency = 'normal';
            var unfulfilled = 0;
            for (final request in data.requests) {
              for (final line in (request['items'] as List)) {
                if (line['itemId'] != item.id) continue;
                unfulfilled += ((line['quantity'] as num) - (line['allocated'] as num)).toInt();
                if (request['urgency'] == 'critical' || (request['urgency'] == 'high' && urgency == 'normal')) urgency = request['urgency'];
              }
            }
            final delivered = toDate(inventory?['lastDeliveryAt']);
            final dayAgo = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch;
            return CampDemand(
              campId: camp.id,
              campName: camp.camp['name'] ?? camp.id,
              population: (summary['population'] as num?)?.toInt() ?? 0,
              vulnerablePopulation: (summary['vulnerable'] as num?)?.toInt() ?? 0,
              grossDemand: result.gross,
              campStock: (inventory?['quantity'] as num?)?.toInt() ?? 0,
              incoming: ((summary['incoming'] as Map?)?[item.id] as num?)?.toInt() ?? 0,
              eligibleVulnerable: result.eligibleVulnerable,
              urgency: urgency,
              requestedUnfulfilled: unfulfilled,
              hoursSinceDelivery: delivered == null ? null : DateTime.now().difference(delivered).inMinutes / 60,
              admissionsLastDay: (summary['admissionTimes'] as List? ?? const []).where((t) => (t as num) >= dayAgo).length,
              sourceVersion: (summary['version'] as num?)?.toInt() ?? 0,
            );
          }(),
      ];
    }
    final weights = settings.data();
    return AllocationInputs(
      demands: demands,
      batches: batches,
      weights: weights == null ? null : {for (final e in weights.entries) if (e.value is num) e.key: (e.value as num).toDouble()},
      fromCache: fromCache,
    );
  }
}

final store = FirestoreService();

Json stampNew() => {
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': session.uid,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': session.uid,
    };
