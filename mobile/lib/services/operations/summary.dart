import 'dart:convert';

import 'operation.dart';

const _day = 86400000;

Json emptySummary(String campId) => {
      'campId': campId,
      'population': 0,
      'vulnerable': 0,
      'provisional': 0,
      'cohorts': <Json>[],
      'admissionTimes': <int>[],
      'incoming': <String, int>{},
      'version': 0,
    };

Json summaryOf(Json? stored, String campId) => {...emptySummary(campId), ...?stored};

String _key(Json cohort) => jsonEncode([cohort['ageCategory'], cohort['flags'], cohort['restrictions'], cohort['allergies']]);

List<String> _sorted(Object? values) => List<String>.from(values as List? ?? const [])..sort();

Json applyMember(Json summary, Json member, int delta) {
  final cohort = {
    'ageCategory': member['ageCategory'],
    'flags': _sorted(member['flags']),
    'restrictions': _sorted(member['restrictions']),
    'allergies': _sorted(member['allergies']),
  };
  final cohorts = jsonList(summary['cohorts']);
  final index = cohorts.indexWhere((c) => _key(c) == _key(cohort));
  if (index < 0) {
    if (delta > 0) cohorts.add({...cohort, 'count': delta});
  } else {
    final count = (cohorts[index]['count'] as num).toInt() + delta;
    if (count > 0) {
      cohorts[index] = {...cohorts[index], 'count': count};
    } else {
      cohorts.removeAt(index);
    }
  }
  final admitted = (member['admittedMillis'] as num?)?.toInt() ?? 0;
  final cutoff = DateTime.now().millisecondsSinceEpoch - _day;
  final times = [for (final t in (summary['admissionTimes'] as List? ?? const [])) (t as num).toInt()]..removeWhere((t) => t < cutoff);
  if (delta > 0 && admitted >= cutoff) times.add(admitted);
  if (delta < 0) times.remove(admitted);
  int adjust(String field, bool applies) {
    final value = (summary[field] as num? ?? 0).toInt() + (applies ? delta : 0);
    return value < 0 ? 0 : value;
  }

  return {
    ...summary,
    'population': adjust('population', true),
    'vulnerable': adjust('vulnerable', (member['flags'] as List? ?? const []).isNotEmpty),
    'provisional': adjust('provisional', member['provisional'] == true),
    'cohorts': cohorts,
    'admissionTimes': times,
  };
}

Json adjustIncoming(Json summary, Map<String, int> changes) {
  final incoming = Map<String, dynamic>.from(summary['incoming'] as Map? ?? const {});
  for (final change in changes.entries) {
    final value = (incoming[change.key] as num? ?? 0).toInt() + change.value;
    incoming[change.key] = value < 0 ? 0 : value;
  }
  return {...summary, 'incoming': incoming};
}

extension SummaryWrites on OperationBase {
  void writeSummary(Tx tx, Json summary) {
    tx.set('camp_demand_summaries/${summary['campId']}', {
      ...summary,
      'version': (summary['version'] as num? ?? 0).toInt() + 1,
      ...created('current'),
    });
  }
}
