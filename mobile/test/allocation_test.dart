import 'package:flutter_test/flutter_test.dart';
import 'package:relief_camp/core/constants/constants.dart';
import 'package:relief_camp/core/utils/age.dart';
import 'package:relief_camp/models/allocation_models.dart';
import 'package:relief_camp/services/allocation_service.dart';
import 'package:relief_camp/services/demand_service.dart';
import 'package:relief_camp/services/priority_model_service.dart';

const rice = Item(id: 'rice', name: 'Rice', unit: 'g', packageSize: 1000, suitableFor: {'vegetarian', 'vegan'});
const milk = Item(id: 'milk', name: 'Milk', unit: 'ml', packageSize: 500, allergens: {'dairy'});

CampDemand camp(String id, int gross, {int population = 100, int stock = 0, String urgency = 'normal', double? hours}) =>
    CampDemand(
      campId: id,
      campName: id,
      population: population,
      vulnerablePopulation: 0,
      grossDemand: gross,
      campStock: stock,
      incoming: 0,
      eligibleVulnerable: 0,
      urgency: urgency,
      hoursSinceDelivery: hours,
    );

void main() {
  final service = AllocationService(PriorityModelService());
  final delivery = DateTime(2026, 6, 10);
  List<AllocationLine> run(List<CampDemand> camps, int stock, {DateTime? expiry}) => service.allocate(
        item: rice,
        camps: camps,
        batches: [StockBatch(id: 'b1', available: stock, expiry: expiry)],
        expectedDelivery: delivery,
      );
  Map<String, int> quantities(List<AllocationLine> lines) => {for (final l in lines) l.demand.campId: l.quantity};

  group('age and categories', () {
    final today = DateTime(2026, 6, 15);
    test('age respects whether the birthday has passed', () {
      expect(ageInYears(DateTime(2000, 6, 15), today), 26);
      expect(ageInYears(DateTime(2000, 6, 16), today), 25);
    });
    test('category boundaries', () {
      final expected = {0: 'infant', 1: 'toddler', 2: 'toddler', 3: 'preschool', 5: 'preschool', 6: 'child', 12: 'child', 13: 'adolescent', 17: 'adolescent', 18: 'adult', 59: 'adult', 60: 'senior'};
      expected.forEach((age, category) => expect(ageCategory(DateTime(2026 - age, 1, 1), today), category, reason: '$age'));
    });
    test('one person can hold several vulnerability categories', () {
      final flags = vulnerabilityFlags({'pregnant': true, 'conditions': ['diabetes'], 'allergies': ['nuts']});
      expect(flags, {'pregnant', 'diabetic', 'chronic', 'specialDiet'});
      expect(vulnerabilityLabels.keys, containsAll(flags));
    });
  });

  group('demand and suitability', () {
    const demand = DemandService();
    const rules = [
      NutritionRule(itemId: 'rice', dailyRequirement: 300),
      NutritionRule(itemId: 'rice', dailyRequirement: 200, ageCategories: {'child'}),
      NutritionRule(itemId: 'milk', dailyRequirement: 200, ageCategories: {'child'}),
      NutritionRule(itemId: 'rice', dailyRequirement: 999, approved: false),
    ];
    const cohorts = [
      Cohort(ageCategory: 'adult', count: 10, flags: {'pregnant', 'chronic'}),
      Cohort(ageCategory: 'child', count: 4, allergies: {'dairy'}),
      Cohort(ageCategory: 'child', count: 2, restrictions: {'vegan'}),
    ];
    test('counts each person once and ignores unapproved rules', () {
      final result = demand.calculate(cohorts: cohorts, item: rice, rules: rules, days: 2);
      expect(result.gross, 16 * 300 * 2);
      expect(result.eligiblePeople, 16);
      expect(result.eligibleVulnerable, 10);
    });
    test('excludes allergic and diet-restricted recipients', () {
      expect(demand.calculate(cohorts: cohorts, item: milk, rules: rules, days: 1).gross, 0);
    });
  });

  group('priority features', () {
    test('order and normalisation', () {
      final features = buildFeatures(CampDemand(campId: 'a', campName: 'a', population: 250, vulnerablePopulation: 50, grossDemand: 1000, campStock: 200, incoming: 50, eligibleVulnerable: 50, urgency: 'high', requestedUnfulfilled: 500, hoursSinceDelivery: 36, admissionsLastDay: 25));
      expect(features, [0.75, 0.2, 0.5, 0.5, 0.5, 0.1, 0.25, 0.5]);
      expect(baselineScore(features), closeTo(51.25, 1e-9));
    });
    test('missing delivery history defaults to 72 hours and zero demand is safe', () {
      final features = buildFeatures(camp('a', 0, population: 0));
      expect(features, [0, 0, 0, 1, 0, 0, 0, 0]);
    });
    test('falls back to the baseline and rejects invalid input', () {
      final score = PriorityModelService().score(List.filled(8, 1));
      expect(score.method, 'baseline');
      expect(score.value, 100);
      expect(() => PriorityModelService().score([double.nan, 0, 0, 0, 0, 0, 0, 0]), throwsArgumentError);
    });
  });

  group('allocation', () {
    test('sufficient stock covers demand, rounded up to packages', () {
      expect(quantities(run([camp('a', 2500), camp('b', 4000)], 20000)), {'a': 3000, 'b': 4000});
    });
    test('insufficient stock is fully used without exceeding demand', () {
      final result = quantities(run([camp('a', 10000), camp('b', 30000)], 20000));
      expect(result['a']! + result['b']!, 20000);
      expect(result['a'], lessThanOrEqualTo(10000));
      expect(result['b'], greaterThan(result['a']!));
      expect(result.values.every((q) => q % 1000 == 0 && q >= 0), isTrue);
    });
    test('equal camps split evenly', () {
      expect(quantities(run([camp('a', 10000), camp('b', 10000)], 10000)), {'a': 5000, 'b': 5000});
    });
    test('fewer packages than camps favours the longest wait', () {
      final result = quantities(run([camp('a', 5000, hours: 72), camp('b', 5000, hours: 500)], 1000));
      expect(result, {'a': 0, 'b': 1000});
    });
    test('critical shortage ranks first', () {
      final lines = run([camp('a', 10000, stock: 8000), camp('b', 10000, urgency: 'critical')], 6000);
      expect(lines.first.demand.campId, 'b');
      expect(lines.first.quantity, greaterThan(lines.last.quantity));
    });
    test('existing supplies reduce need and empty camps get nothing', () {
      expect(quantities(run([camp('a', 5000, stock: 5000), camp('b', 0, population: 0)], 9000)), isEmpty);
    });
    test('partial allocation reports coverage and shortage', () {
      final line = run([camp('a', 4000)], 1000).single;
      expect(line.coverage, 25);
      expect(line.shortage, 3000);
    });
    test('expired batches are excluded and earliest expiry is used first', () {
      expect(run([camp('a', 4000)], 4000, expiry: DateTime(2026, 6, 9)).single.quantity, 0);
      final line = service.allocate(
        item: rice,
        camps: [camp('a', 3000)],
        batches: [
          StockBatch(id: 'late', available: 5000, expiry: DateTime(2027)),
          StockBatch(id: 'soon', available: 2000, expiry: DateTime(2026, 7)),
        ],
        expectedDelivery: delivery,
      ).single;
      expect(line.batches.map((p) => '${p.batchId}:${p.quantity}'), ['soon:2000', 'late:1000']);
    });
  });

  test('shipment stages only move forward', () {
    final order = shipmentStages.keys.toList();
    shipmentTransitions.forEach((from, next) {
      for (final to in next) {
        expect(order.indexOf(to), greaterThanOrEqualTo(order.indexOf(from)));
      }
    });
  });
}
