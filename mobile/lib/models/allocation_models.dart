class Item {
  const Item({
    required this.id,
    required this.name,
    required this.unit,
    required this.packageSize,
    this.minStock = 0,
    this.allergens = const {},
    this.suitableFor = const {},
  });

  factory Item.fromMap(String id, Map<String, dynamic> data) => Item(
        id: id,
        name: data['name'] ?? id,
        unit: data['unit'] ?? 'pcs',
        packageSize: (data['packageSize'] as num?)?.toInt() ?? 1,
        minStock: (data['minStock'] as num?)?.toInt() ?? 0,
        allergens: Set<String>.from(data['allergens'] ?? const []),
        suitableFor: Set<String>.from(data['suitableFor'] ?? const []),
      );

  final String id;
  final String name;
  final String unit;
  final int packageSize;
  final int minStock;
  final Set<String> allergens;
  final Set<String> suitableFor;
}

class NutritionRule {
  const NutritionRule({
    required this.itemId,
    required this.dailyRequirement,
    this.ageCategories = const {},
    this.requiredFlags = const {},
    this.excludedFlags = const {},
    this.approved = true,
  });

  factory NutritionRule.fromMap(Map<String, dynamic> data) => NutritionRule(
        itemId: data['itemId'] ?? '',
        dailyRequirement: (data['dailyRequirement'] as num?)?.toInt() ?? 0,
        ageCategories: Set<String>.from(data['ageCategories'] ?? const []),
        requiredFlags: Set<String>.from(data['requiredFlags'] ?? const []),
        excludedFlags: Set<String>.from(data['excludedFlags'] ?? const []),
        approved: data['approved'] == true,
      );

  final String itemId;
  final int dailyRequirement;
  final Set<String> ageCategories;
  final Set<String> requiredFlags;
  final Set<String> excludedFlags;
  final bool approved;
}

class Cohort {
  const Cohort({
    required this.ageCategory,
    required this.count,
    this.flags = const {},
    this.restrictions = const {},
    this.allergies = const {},
  });

  factory Cohort.fromMap(Map<String, dynamic> data) => Cohort(
        ageCategory: data['ageCategory'] ?? 'adult',
        count: (data['count'] as num?)?.toInt() ?? 0,
        flags: Set<String>.from(data['flags'] ?? const []),
        restrictions: Set<String>.from(data['restrictions'] ?? const []),
        allergies: Set<String>.from(data['allergies'] ?? const []),
      );

  final String ageCategory;
  final int count;
  final Set<String> flags;
  final Set<String> restrictions;
  final Set<String> allergies;
}

class StockBatch {
  const StockBatch({required this.id, required this.available, this.expiry});

  final String id;
  final int available;
  final DateTime? expiry;
}

class CampDemand {
  CampDemand({
    required this.campId,
    required this.campName,
    required this.population,
    required this.vulnerablePopulation,
    required this.grossDemand,
    required this.campStock,
    required this.incoming,
    required this.eligibleVulnerable,
    this.urgency = 'normal',
    this.requestedUnfulfilled = 0,
    this.hoursSinceDelivery,
    this.admissionsLastDay = 0,
    this.sourceVersion = 0,
  });

  final String campId;
  final String campName;
  final int population;
  final int vulnerablePopulation;
  final int grossDemand;
  final int campStock;
  final int incoming;
  final int eligibleVulnerable;
  final String urgency;
  final int requestedUnfulfilled;
  final double? hoursSinceDelivery;
  final int admissionsLastDay;
  final int sourceVersion;

  int get netDemand {
    final net = grossDemand - campStock - incoming;
    return net > 0 ? net : 0;
  }
}

class BatchPick {
  const BatchPick(this.batchId, this.quantity);

  final String batchId;
  final int quantity;
}

class AllocationLine {
  AllocationLine({
    required this.demand,
    required this.itemId,
    required this.score,
    required this.scoringMethod,
    required this.quantity,
    required this.batches,
    required this.explanation,
  }) : recommended = quantity;

  final CampDemand demand;
  final String itemId;
  final double score;
  final String scoringMethod;
  final int recommended;
  int quantity;
  List<BatchPick> batches;
  final String explanation;
  String overrideReason = '';

  double get coverage => demand.netDemand == 0 ? 100 : (quantity / demand.netDemand * 100).clamp(0, 100).toDouble();
  int get shortage => demand.netDemand > quantity ? demand.netDemand - quantity : 0;
}
