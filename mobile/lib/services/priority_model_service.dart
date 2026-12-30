import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../models/allocation_models.dart';

const featureOrder = [
  'shortageSeverity',
  'vulnerableUnmetNeed',
  'requestUrgency',
  'timeSinceDelivery',
  'populationDemand',
  'recentAdmissions',
  'stockCoverage',
  'outstandingRequestRatio',
];

const defaultWeights = {
  'shortageSeverity': 0.35,
  'vulnerableUnmetNeed': 0.25,
  'requestUrgency': 0.20,
  'timeSinceDelivery': 0.10,
  'populationDemand': 0.10,
};

const missingDeliveryHours = 72.0;

double _unit(num value) => value.isFinite ? value.clamp(0, 1).toDouble() : 0;

List<double> buildFeatures(CampDemand camp) {
  final gross = camp.grossDemand;
  final population = camp.population;
  return [
    gross == 0 ? 0 : _unit(camp.netDemand / gross),
    population == 0 || camp.netDemand == 0 ? 0 : _unit(camp.eligibleVulnerable / population),
    switch (camp.urgency) { 'critical' => 1.0, 'high' => 0.5, _ => 0.0 },
    _unit((camp.hoursSinceDelivery ?? missingDeliveryHours) / 72),
    _unit(population / 500),
    _unit(camp.admissionsLastDay / (population < 1 ? 1 : population)),
    gross == 0 ? 0 : _unit((camp.campStock + camp.incoming) / gross),
    gross == 0 ? 0 : _unit(camp.requestedUnfulfilled / gross),
  ];
}

double baselineScore(List<double> features, [Map<String, double> weights = defaultWeights]) {
  var score = 0.0;
  for (var i = 0; i < featureOrder.length; i++) {
    score += (weights[featureOrder[i]] ?? 0) * features[i];
  }
  return (score * 100).clamp(0, 100).toDouble();
}

bool sameWeights(Map<String, double> a, Map<String, double> b) =>
    featureOrder.every((name) => ((a[name] ?? 0) - (b[name] ?? 0)).abs() < 1e-6);

class PriorityScore {
  const PriorityScore(this.value, this.method);

  final double value;
  final String method;
}

class PriorityModelService {
  Interpreter? _interpreter;
  Future<void>? _loading;
  Map<String, double> _policyWeights = defaultWeights;
  String modelVersion = 'none';
  String? failure;

  bool get isReady => _interpreter != null;

  Future<void> initialize() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final metadata = jsonDecode(await rootBundle.loadString('assets/models/model_metadata.json')) as Map<String, dynamic>;
      final version = metadata['version'].toString();
      if (!version.startsWith('1.') || List<String>.from(metadata['featureOrder']).join(',') != featureOrder.join(',')) {
        throw StateError('Incompatible model version $version');
      }
      final interpreter = await Interpreter.fromAsset('assets/models/priority_model.tflite');
      final input = interpreter.getInputTensor(0);
      final output = interpreter.getOutputTensor(0);
      if (input.shape.join(',') != '1,8' ||
          output.shape.join(',') != '1,1' ||
          input.type != TensorType.float32 ||
          output.type != TensorType.float32) {
        interpreter.close();
        throw StateError('Unexpected model tensors');
      }
      _policyWeights = (metadata['policyWeights'] as Map).map((k, v) => MapEntry(k as String, (v as num).toDouble()));
      modelVersion = version;
      _interpreter = interpreter;
    } catch (error) {
      failure = error.toString();
    }
  }

  PriorityScore score(List<double> features, [Map<String, double> weights = defaultWeights]) {
    final valid = features.length == featureOrder.length && features.every((v) => v.isFinite && v >= 0 && v <= 1);
    if (!valid) throw ArgumentError('Expected eight features between 0 and 1');
    final interpreter = _interpreter;
    if (interpreter != null && sameWeights(weights, _policyWeights)) {
      try {
        final output = [
          [0.0],
        ];
        interpreter.run([features], output);
        final value = output[0][0] * 100;
        if (value.isFinite) return PriorityScore(value.clamp(0, 100).toDouble(), 'model');
      } catch (error) {
        failure = error.toString();
      }
    }
    return PriorityScore(baselineScore(features, weights), 'baseline');
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _loading = null;
  }
}
