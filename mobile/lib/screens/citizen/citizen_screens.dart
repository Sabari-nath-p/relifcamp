import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import '../../forms/form_page.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../shared/citizen_views.dart';

JsonQuery _own(String collection) => store.col(collection).where('citizenId', isEqualTo: session.citizenId);
JsonQuery _household(String collection) => store.col(collection).where('householdId', isEqualTo: session.householdId);

class CitizenHome extends StatelessWidget {
  const CitizenHome({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: store.col('citizens').doc(session.citizenId).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return ErrorState(snapshot.error!);
          final citizen = snapshot.data?.data();
          if (citizen == null) return const Center(child: CircularProgressIndicator());
          final campId = citizen['currentCampId'] as String?;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Card(child: ListTile(leading: const Icon(Icons.person), title: Text(citizen['fullName']), subtitle: Text('${session.citizenId} · ${describePerson(citizen)}'))),
            const SectionTitle('Current camp'),
            if (campId == null)
              const Card(child: ListTile(title: Text('You are not admitted to a camp')))
            else
              CurrentCamp(campId: campId, memberId: citizen['currentMemberId']),
            QuerySection(title: 'Household members', query: _household('citizens'), builder: (id, d) => RecordTile(title: d['fullName'], subtitle: '${d['relationship']} · ${describePerson(d)}')),
            QuerySection(title: 'Recent food distributions', query: _own('distributions'), limit: 5, builder: (_, d) => DistributionTile(d)),
            FutureBuilder(
              future: notificationService.audiences(),
              builder: (context, audiences) => !audiences.hasData ? const SizedBox.shrink() : QuerySection(
                title: 'Recent notifications',
                query: notificationService.query(audiences.data!),
                limit: 5,
                builder: (_, d) => RecordTile(title: d['title'], subtitle: '${d['body']}\n${formatDateTime(d['createdAt'])}'),
              ),
            ),
          ]);
        },
      );
}

class CurrentCamp extends StatelessWidget {
  const CurrentCamp({super.key, required this.campId, required this.memberId});

  final String campId;
  final String memberId;

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: () async {
          return (
          camp: (await store.col('camps').doc(campId).get()).data() ?? {},
          admissions: await store.map(_own('camp_members')),
          );
        }(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return ErrorState(snapshot.error!);
          final data = snapshot.data;
          if (data == null) return const LinearProgressIndicator();
          final admission = data.admissions[memberId] ?? {};
          final volunteers = (data.camp['volunteerContacts'] as List? ?? const []).map((v) => '${v['name']} (${v['phone']})').join('\n');
          return InfoCard({
            'Camp': data.camp['name'],
            'Address': data.camp['address'],
            'Camp contact': data.camp['contact'],
            'Coordinator': data.camp['coordinator'],
            'Admission date': formatDateTime(admission['admittedAt']),
            'Admission status': admission['status'],
            'Facilities': labelList(data.camp['facilities'], facilityLabels),
            'Volunteers': volunteers,
          });
        },
      );
}

class CitizenSupplies extends StatelessWidget {
  const CitizenSupplies({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Column(children: [
          const TabBar(tabs: [Tab(text: 'Mine'), Tab(text: 'Household')]),
          Expanded(
            child: TabBarView(children: [
              for (final query in [_own('distributions'), _household('distributions')])
                QueryList(
                  query: query,
                  sort: newestFirst,
                  searchText: (d) => '${d['itemName']} ${d['campName']}',
                  emptyText: 'No supplies distributed yet',
                  itemBuilder: (context, id, d) => DistributionTile(d),
                ),
            ]),
          ),
        ]),
      );
}

class CitizenHistory extends StatelessWidget {
  const CitizenHistory({super.key});

  @override
  Widget build(BuildContext context) => QueryList(
        query: _own('camp_members'),
        sort: newestFirst,
        emptyText: 'No camp history',
        itemBuilder: (context, id, d) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AdmissionTile(d),
          if (d['status'] != 'active')
            ExpansionTile(
              title: const Text('Food received during this stay'),
              children: [
                QuerySection(title: '', query: _own('distributions').where('memberId', isEqualTo: id), builder: (_, x) => DistributionTile(x)),
              ],
            ),
        ]),
      );
}

class CitizenProfile extends StatelessWidget {
  const CitizenProfile({super.key});

  @override
  Widget build(BuildContext context) => AsyncView(
        load: () async => (
          citizen: (await store.col('citizens').doc(session.citizenId).get()).data() ?? {},
          health: (await store.col('citizen_health').doc(session.citizenId).get()).data() ?? {},
          private: (await store.col('citizen_private').doc(session.citizenId).get()).data() ?? {},
        ),
        builder: (context, data, reload) => ListView(padding: const EdgeInsets.all(12), children: [
          InfoCard({
            'Citizen ID': session.citizenId,
            'Name': data.citizen['fullName'],
            'Date of birth': formatDate(data.citizen['dob']),
            'Gender': genderLabels[data.citizen['gender']],
            'Phone': data.citizen['phone'],
            'Address': data.citizen['address'],
            'Household': data.citizen['householdId'],
            'Blood group': data.private['bloodGroup'],
            'Emergency contact': data.private['emergencyContact'],
            'Conditions': labelList(data.health['conditions'], conditionLabels),
            'Allergies': labelList(data.health['allergies'], allergenLabels),
            'Dietary restrictions': labelList(data.health['restrictions'], restrictionLabels),
          }),
          OutlinedButton.icon(
            icon: const Icon(Icons.report_outlined),
            label: const Text('Request a correction'),
            onPressed: () => push(
              context,
              FormPage(
                title: 'Request a correction',
                submitLabel: 'Submit',
                success: 'Correction request submitted',
                fields: const [FieldSpec('message', 'What is wrong and what should it be?', type: FieldType.multiline, required: true)],
                onSubmit: (values) => store.call('submitCorrectionRequest', values),
              ),
            ),
          ),
          QuerySection(
            title: 'My correction requests',
            query: store.col('citizen_requests').where('submittedBy', isEqualTo: session.uid),
            builder: (_, d) => RecordTile(title: d['message'], subtitle: d['reviewNote'], status: d['status']),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(icon: const Icon(Icons.logout), label: const Text('Sign out'), onPressed: authService.signOut),
        ]),
      );
}
