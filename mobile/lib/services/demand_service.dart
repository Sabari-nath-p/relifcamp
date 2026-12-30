import '../models/allocation_models.dart';

class DemandResult {
  const DemandResult({required this.gross, required this.eligiblePeople, required this.eligibleVulnerable});

  final int gross;
  final int eligiblePeople;
  final int eligibleVulnerable;
}

class DemandService {
  const DemandService();

  int dailyRequirement(Cohort cohort, Item item, Iterable<NutritionRule> rules) {
    if (cohort.allergies.any(item.allergens.contains)) return 0;
    if (!cohort.restrictions.every(item.suitableFor.contains)) return 0;
    var daily = 0;
    for (final rule in rules) {
      if (!rule.approved || rule.itemId != item.id) continue;
      if (rule.ageCategories.isNotEmpty && !rule.ageCategories.contains(cohort.ageCategory)) continue;
      if (rule.requiredFlags.isNotEmpty && !rule.requiredFlags.any(cohort.flags.contains)) continue;
      if (rule.excludedFlags.any(cohort.flags.contains)) continue;
      if (rule.dailyRequirement > daily) daily = rule.dailyRequirement;
    }
    return daily;
  }

  DemandResult calculate({
    required Iterable<Cohort> cohorts,
    required Item item,
    required Iterable<NutritionRule> rules,
    required int days,
  }) {
    var gross = 0;
    var people = 0;
    var vulnerable = 0;
    for (final cohort in cohorts) {
      final daily = dailyRequirement(cohort, item, rules);
      if (daily == 0) continue;
      gross += daily * cohort.count * days;
      people += cohort.count;
      if (cohort.flags.isNotEmpty) vulnerable += cohort.count;
    }
    return DemandResult(gross: gross, eligiblePeople: people, eligibleVulnerable: vulnerable);
  }
}
