import '../core/utils/format.dart';
import '../models/allocation_models.dart';
import 'priority_model_service.dart';

class AllocationService {
  const AllocationService(this.model);

  final PriorityModelService model;

  List<StockBatch> usableBatches(Iterable<StockBatch> batches, int packageSize, DateTime expectedDelivery) {
    final delivery = DateTime(expectedDelivery.year, expectedDelivery.month, expectedDelivery.day);
    final usable = batches
        .where((b) => b.available >= packageSize && (b.expiry == null || !b.expiry!.isBefore(delivery)))
        .toList()
      ..sort((a, b) {
        if (a.expiry == null || b.expiry == null) {
          if (a.expiry == b.expiry) return a.id.compareTo(b.id);
          return a.expiry == null ? 1 : -1;
        }
        final order = a.expiry!.compareTo(b.expiry!);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    return usable;
  }

  List<AllocationLine> allocate({
    required Item item,
    required List<CampDemand> camps,
    required List<StockBatch> batches,
    required DateTime expectedDelivery,
    Map<String, double> weights = defaultWeights,
  }) {
    final size = item.packageSize < 1 ? 1 : item.packageSize;
    final eligible = camps.where((c) => c.netDemand > 0).toList()..sort((a, b) => a.campId.compareTo(b.campId));
    final scores = {for (final c in eligible) c.campId: model.score(buildFeatures(c), weights)};
    eligible.sort((a, b) {
      var order = scores[b.campId]!.value.compareTo(scores[a.campId]!.value);
      if (order == 0) {
        order = (b.hoursSinceDelivery ?? missingDeliveryHours).compareTo(a.hoursSinceDelivery ?? missingDeliveryHours);
      }
      return order != 0 ? order : a.campId.compareTo(b.campId);
    });

    final usable = usableBatches(batches, size, expectedDelivery);
    final supply = usable.fold(0, (total, b) => total + b.available ~/ size);
    final caps = [for (final c in eligible) (c.netDemand + size - 1) ~/ size];
    final units = _split(supply, eligible, caps, [for (final c in eligible) scores[c.campId]!.value]);

    final remaining = {for (final b in usable) b.id: b.available ~/ size};
    return [
      for (var i = 0; i < eligible.length; i++)
        AllocationLine(
          demand: eligible[i],
          itemId: item.id,
          score: scores[eligible[i].campId]!.value,
          scoringMethod: scores[eligible[i].campId]!.method,
          quantity: units[i] * size,
          batches: _pick(usable, remaining, units[i], size),
          explanation: _explain(eligible[i], item, units[i] * size),
        ),
    ];
  }

  List<BatchPick> pickForQuantity(List<StockBatch> usable, Map<String, int> remainingUnits, int quantity, int size) =>
      _pick(usable, remainingUnits, quantity ~/ size, size);

  List<BatchPick> _pick(List<StockBatch> usable, Map<String, int> remaining, int units, int size) {
    final picks = <BatchPick>[];
    var needed = units;
    for (final batch in usable) {
      if (needed == 0) break;
      final available = remaining[batch.id] ?? 0;
      if (available == 0) continue;
      final take = available < needed ? available : needed;
      remaining[batch.id] = available - take;
      needed -= take;
      picks.add(BatchPick(batch.id, take * size));
    }
    return picks;
  }

  List<int> _split(int supply, List<CampDemand> camps, List<int> caps, List<double> scores) {
    final count = camps.length;
    final units = List<int>.filled(count, 0);
    if (count == 0 || supply <= 0) return units;
    if (supply >= caps.fold(0, (a, b) => a + b)) return List<int>.from(caps);
    if (supply < count) {
      for (var i = 0; i < supply; i++) {
        units[i] = 1;
      }
      return units;
    }
    units.fillRange(0, count, 1);
    var left = supply - count;
    final minimumPool = supply ~/ 2 - count;
    if (minimumPool > 0) {
      left -= _distribute(minimumPool, units, caps, [for (final c in camps) c.netDemand.toDouble()]);
    }
    while (left > 0) {
      final used = _distribute(left, units, caps, [
        for (var i = 0; i < count; i++) camps[i].netDemand * (scores[i] + 1),
      ]);
      if (used == 0) break;
      left -= used;
    }
    return units;
  }

  int _distribute(int pool, List<int> units, List<int> caps, List<double> weights) {
    final open = [
      for (var i = 0; i < units.length; i++)
        if (units[i] < caps[i]) i,
    ];
    final total = open.fold(0.0, (sum, i) => sum + weights[i]);
    if (open.isEmpty || total <= 0) return 0;
    var used = 0;
    final remainders = <int, double>{};
    for (final i in open) {
      final share = pool * weights[i] / total;
      final whole = share.floor().clamp(0, caps[i] - units[i]);
      units[i] += whole;
      used += whole;
      remainders[i] = share - share.floor();
    }
    final order = [...open]..sort((a, b) {
        final compared = remainders[b]! - remainders[a]!;
        if (compared.abs() > 1e-9) return compared.sign.toInt();
        return units[a] != units[b] ? units[a].compareTo(units[b]) : a.compareTo(b);
      });
    for (final i in order) {
      if (used >= pool) break;
      if (units[i] < caps[i]) {
        units[i]++;
        used++;
      }
    }
    return used;
  }

  String _explain(CampDemand camp, Item item, int quantity) {
    final reasons = [
      'net need ${formatQuantity(camp.netDemand, item.unit)} of ${formatQuantity(camp.grossDemand, item.unit)}',
      'population ${camp.population}',
      if (camp.eligibleVulnerable > 0) '${camp.eligibleVulnerable} eligible with special requirements',
      if (camp.urgency != 'normal') '${camp.urgency} request',
      if (camp.hoursSinceDelivery == null)
        'no delivery history (72 h assumed)'
      else
        '${camp.hoursSinceDelivery!.round()} h since last delivery',
      if (camp.campStock + camp.incoming > 0)
        '${formatQuantity(camp.campStock + camp.incoming, item.unit)} already in camp or on the way',
    ];
    final outcome = quantity >= camp.netDemand
        ? 'Need fully covered'
        : quantity == 0
            ? 'No stock available for this camp'
            : 'Partial share of limited stock';
    return '$outcome: ${reasons.join(', ')}.';
  }
}
