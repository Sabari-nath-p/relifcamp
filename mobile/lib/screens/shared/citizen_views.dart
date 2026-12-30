import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/age.dart';
import '../../core/utils/format.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';

String describePerson(Json data) {
  final birth = toDate(data['dob']);
  final age = birth == null ? '' : '${ageInYears(birth)} yrs';
  return [age, genderLabels[data['gender']] ?? ''].where((v) => v.isNotEmpty).join(' · ');
}

String labelList(Object? values, Map<String, String> labels) => (values as List? ?? const []).map((v) => labels[v] ?? v).join(', ');

String stayDuration(Json member) {
  final from = toDate(member['admittedAt']);
  if (from == null) return '-';
  final days = (toDate(member['dischargedAt']) ?? DateTime.now()).difference(from).inDays;
  return days < 1 ? 'Less than a day' : '$days day(s)';
}

class AdmissionTile extends StatelessWidget {
  const AdmissionTile(this.data, {super.key});

  final Json data;

  @override
  Widget build(BuildContext context) => RecordTile(
        title: '${data['campName']}',
        subtitle: [
          'Admitted ${formatDateTime(data['admittedAt'])}',
          if (data['dischargedAt'] != null) 'Left ${formatDateTime(data['dischargedAt'])}',
          'Stay: ${stayDuration(data)}',
          if (data['transferDestination'] != null) 'Transferred to ${data['transferDestination']}',
          if (data['dischargeReason'] != null) 'Reason: ${data['dischargeReason']}',
        ].join('\n'),
        status: data['status'],
      );
}

class DistributionTile extends StatelessWidget {
  const DistributionTile(this.data, {super.key});

  final Json data;

  @override
  Widget build(BuildContext context) => RecordTile(
        title: '${data['itemName']} · ${formatQuantity(data['quantity'], data['unit'])}',
        subtitle: '${formatDateTime(data['distributedAt'])}\n${data['campName']} · ${data['recipientName']} · ${distributionTypeLabels[data['type']] ?? ''}',
        status: data['status'],
      );
}

class QuerySection extends StatelessWidget {
  const QuerySection({super.key, required this.title, required this.query, required this.builder, this.emptyText = 'None recorded', this.limit = 20});

  final String title;
  final JsonQuery query;
  final Widget Function(String id, Json data) builder;
  final String emptyText;
  final int limit;

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: query.snapshots(),
        builder: (context, snapshot) {
          final docs = [...?snapshot.data?.docs]..sort((a, b) => newestFirst(a.data(), b.data()));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionTitle(title),
            if (snapshot.hasError)
              Text(errorMessage(snapshot.error!))
            else if (!snapshot.hasData)
              const LinearProgressIndicator()
            else if (docs.isEmpty)
              Card(child: ListTile(title: Text(emptyText)))
            else
              for (final doc in docs.take(limit)) builder(doc.id, doc.data()),
          ]);
        },
      );
}
