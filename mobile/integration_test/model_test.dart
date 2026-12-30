import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:relief_camp/services/priority_model_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bundled model runs on the device and matches the exported predictions', (tester) async {
    final service = PriorityModelService();
    await service.initialize();
    expect(service.failure, isNull);
    expect(service.isReady, isTrue);
    final metadata = jsonDecode(await rootBundle.loadString('assets/models/model_metadata.json')) as Map<String, dynamic>;
    for (final sample in metadata['verificationSamples'] as List) {
      final result = service.score([for (final v in sample['input'] as List) (v as num).toDouble()]);
      expect(result.method, 'model');
      expect(result.value, closeTo((sample['output'] as num).toDouble(), 0.05));
    }
    final watch = Stopwatch()..start();
    for (var i = 0; i < 1000; i++) {
      service.score(List.filled(8, (i % 10) / 10));
    }
    debugPrintSynchronously('Mean inference latency: ${watch.elapsedMicroseconds / 1000} microseconds');
    service.dispose();
  });
}
