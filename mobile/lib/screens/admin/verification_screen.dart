import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/age.dart';
import '../../core/utils/format.dart';
import '../../forms/form_page.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../shared/citizen_views.dart';

class VerificationScreen extends StatelessWidget {
  const VerificationScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Citizen verification')),
        body: QueryList(
          query: store.col('citizen_requests'),
          sort: newestFirst,
          searchText: (d) => '${d['fullName']}',
          filters: [ListFilter('Status', requestStatusLabels, (_, d, v) => d['status'] == v)],
          emptyText: 'No verification requests',
          itemBuilder: (context, id, d) => RecordTile(
            title: '${d['fullName']}',
            subtitle: '${d['type'] == 'correction' ? 'Correction request' : 'New registration'} · ${formatDateTime(d['createdAt'])}',
            status: d['status'],
            statusLabel: requestStatusLabels[d['status']],
            onTap: () => push(context, RequestReviewScreen(requestId: id)),
          ),
        ),
      );
}

class RequestReviewScreen extends StatelessWidget {
  const RequestReviewScreen({super.key, required this.requestId});

  final String requestId;

  Future<void> _review(BuildContext context, String action, {bool distinct = false}) async {
    if (action == 'reject' || action == 'correction') {
      await push(
        context,
        FormPage(
          title: action == 'reject' ? 'Reject registration' : 'Request corrections',
          submitLabel: 'Send',
          fields: const [FieldSpec('note', 'Note for the volunteer', type: FieldType.multiline, required: true)],
          onSubmit: (values) => store.call('reviewCitizenRequest', {'id': requestId, 'action': action, 'note': values['note']}),
        ),
      );
      return;
    }
    await runAction(context, () async {
      try {
        await store.call('reviewCitizenRequest', {'id': requestId, 'action': action, 'confirmDistinct': distinct});
      } on OperationError catch (error) {
        final possible = error.details is Map && (error.details as Map)['possibleDuplicate'] != null;
        if (!possible || !context.mounted || !await confirm(context, 'Possible duplicate', '${error.message}\n\nApprove as a different person?')) rethrow;
        await store.call('reviewCitizenRequest', {'id': requestId, 'action': action, 'confirmDistinct': true});
      }
    }, success: 'Request updated');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Review request')),
        body: StreamBuilder(
          stream: store.col('citizen_requests').doc(requestId).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return ErrorState(snapshot.error!);
            final request = snapshot.data?.data();
            if (request == null) return const Center(child: CircularProgressIndicator());
            final correction = request['type'] == 'correction';
            final data = Map<String, dynamic>.from(request['data'] ?? {});
            final open = ['pending', 'under_review', 'correction_required'].contains(request['status']);
            final duplicates = List<String>.from(request['duplicates'] ?? const []);
            final list = ListView(padding: const EdgeInsets.all(12), children: [
              InfoCard({'Status': requestStatusLabels[request['status']], 'Submitted': formatDateTime(request['createdAt']), if (request['citizenId'] != null) 'Citizen ID': request['citizenId']}),
              if (correction) ...[
                const SectionTitle('Requested correction'),
                Card(child: ListTile(title: Text(request['message'] ?? ''))),
                const Text('Edit the citizen record from Management → Citizens before approving.'),
              ] else ...[
                const SectionTitle('Submitted information'),
                InfoCard({
                  'Name': data['fullName'],
                  'Date of birth': formatDate(data['dob']),
                  'Details': describePerson(data),
                  'Phone': data['phone'],
                  'ID': '${govIdTypeLabels[data['govIdType']] ?? ''} ${data['govIdRef'] ?? ''}',
                  'Masked Aadhaar': data['maskedAadhaar'],
                  'Address': data['address'],
                  'Household': data['householdId'],
                  'Categories': labelList(vulnerabilityFlags(data).toList(), vulnerabilityLabels),
                  'Conditions': labelList(data['conditions'], conditionLabels),
                  'Allergies': labelList(data['allergies'], allergenLabels),
                  'Restrictions': labelList(data['restrictions'], restrictionLabels),
                  'Notes': data['notes'],
                }),
                const SectionTitle('Duplicate check'),
                if (duplicates.isEmpty) const Card(child: ListTile(title: Text('No matching records at submission'))),
                for (final id in duplicates)
                  FutureBuilder(
                    future: store.col('citizens').doc(id).get(),
                    builder: (context, s) => RecordTile(title: s.data?.data()?['fullName'] ?? id, subtitle: '$id · ${describePerson(s.data?.data() ?? {})}', status: 'pending', statusLabel: 'Possible duplicate'),
                  ),
              ],
              const SectionTitle('Verification history'),
              for (final entry in (request['history'] as List? ?? const []))
                ListTile(dense: true, title: Text('${entry['action']}'.replaceAll('_', ' ')), subtitle: Text('${entry['by']} · ${formatDateTime(entry['at'])}${entry['note'] == null || entry['note'] == '' ? '' : '\n${entry['note']}'}')),
            ]);
            if (!open) return list;
            return Column(children: [
              Expanded(child: list),
              BottomActions([
                if (correction)
                  FilledButton(
                    onPressed: () => push(
                      context,
                      FormPage(
                        title: 'Resolve correction',
                        submitLabel: 'Send decision',
                        fields: const [
                          FieldSpec('status', 'Decision', type: FieldType.choice, required: true, options: {'approved': 'Approved (record updated)', 'rejected': 'Rejected'}),
                          FieldSpec('note', 'Note', type: FieldType.multiline, required: true),
                        ],
                        onSubmit: (values) => store.call('resolveCorrection', {...values, 'id': requestId}),
                      ),
                    ),
                    child: const Text('Resolve'),
                  )
                else ...[
                  FilledButton(onPressed: () => _review(context, 'approve'), child: const Text('Approve registration')),
                  const SizedBox(height: 8),
                  Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                    if (request['status'] == 'pending') OutlinedButton(onPressed: () => _review(context, 'under_review'), child: const Text('Mark under review')),
                    OutlinedButton(onPressed: () => _review(context, 'correction'), child: const Text('Request corrections')),
                    OutlinedButton(onPressed: () => _review(context, 'reject'), child: const Text('Reject')),
                  ]),
                ],
              ]),
            ]);
          },
        ),
      );
}
