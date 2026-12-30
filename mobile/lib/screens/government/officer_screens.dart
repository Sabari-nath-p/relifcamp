import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/age.dart';
import '../../core/utils/format.dart';
import '../../forms/citizen_fields.dart';
import '../../forms/form_page.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../shared/citizen_views.dart';

JsonQuery citizensInScope(String collection) {
  final query = store.col(collection);
  if (session.role != Roles.officer) return query;
  return query.where('localBodyId', whereIn: session.localBodyIds.isEmpty ? ['none'] : session.localBodyIds);
}

class OfficerDashboard extends StatelessWidget {
  const OfficerDashboard({super.key});

  @override
  Widget build(BuildContext context) => AsyncView(
        load: () async => (
          citizens: await store.map(citizensInScope('citizens')),
          households: await store.map(citizensInScope('households')),
          health: await store.map(citizensInScope('citizen_health')),
          bodies: await store.map(store.col('local_bodies')),
        ),
        builder: (context, data, reload) {
          final ages = <String, num>{for (final label in ageCategoryLabels.keys) label: 0};
          for (final citizen in data.citizens.values) {
            final birth = toDate(citizen['dob']);
            if (birth != null) ages[ageCategory(birth)] = ages[ageCategory(birth)]! + 1;
          }
          final health = data.health.values;
          return ListView(padding: const EdgeInsets.all(12), children: [
            StatList('Population', [
              Stat('Registered citizens', data.citizens.length, Icons.people),
              Stat('Households', data.households.length, Icons.home),
              Stat('Currently in camps', data.citizens.values.where((c) => c['currentCampId'] != null).length, Icons.cabin),
              Stat('Assigned local bodies', session.localBodyIds.length, Icons.location_city),
            ]),
            StatList('Vulnerable groups', [
              Stat('Children', ['infant', 'toddler', 'preschool', 'child', 'adolescent'].fold<num>(0, (t, k) => t + ages[k]!), Icons.child_care),
              Stat('Senior citizens', ages['senior']!, Icons.elderly),
              Stat('Pregnant women', health.where((h) => h['pregnant'] == true).length, Icons.pregnant_woman),
              Stat('With medical conditions', health.where((h) => (h['conditions'] as List? ?? []).isNotEmpty).length, Icons.medical_services_outlined),
            ]),
            BarSummary('Age-wise population', {for (final e in ages.entries) ageCategoryLabels[e.key]!: e.value}),
            const SectionTitle('Assigned local bodies'),
            for (final id in session.localBodyIds) Card(child: ListTile(title: Text(data.bodies[id]?['name'] ?? id), subtitle: Text(data.bodies[id]?['district'] ?? ''))),
          ]);
        },
      );
}

class CitizensScreen extends StatelessWidget {
  const CitizensScreen({super.key, this.createdBy});

  final String? createdBy;

  @override
  Widget build(BuildContext context) => AsyncView(
        load: () async => (
          options: await CitizenFormOptions.load(session.role == Roles.officer ? session.localBodyIds : null),
          health: await store.map(citizensInScope('citizen_health')),
        ),
        builder: (context, data, reload) => Scaffold(
          floatingActionButton: createdBy != null
              ? null
              : FloatingActionButton.extended(
                  icon: const Icon(Icons.person_add),
                  label: const Text('Register'),
                  onPressed: () async {
                    await push(context, citizenForm(data.options));
                    reload();
                  },
                ),
          body: QueryList(
            query: createdBy == null ? citizensInScope('citizens') : store.col('citizens').where('createdBy', isEqualTo: createdBy),
            searchText: (d) => '${d['fullName']} ${d['phone']} ${d['householdId']}',
            sort: (a, b) => '${a['nameLower']}'.compareTo('${b['nameLower']}'),
            filters: [
              ListFilter('Local body', data.options.bodyNames, (_, d, v) => d['localBodyId'] == v),
              ListFilter('Ward', data.options.wardNames, (_, d, v) => d['wardId'] == v),
              ListFilter('Age category', ageCategoryLabels, (_, d, v) => toDate(d['dob']) != null && ageCategory(toDate(d['dob'])!) == v),
              ListFilter('Health', vulnerabilityLabels, (id, _, v) => vulnerabilityFlags(data.health[id] ?? {}).contains(v)),
            ],
            itemBuilder: (context, id, citizen) => RecordTile(
              title: citizen['fullName'],
              subtitle: '$id\n${describePerson(citizen)} · ${data.options.bodyNames[citizen['localBodyId']] ?? ''}',
              status: citizen['currentCampId'] == null ? null : 'active',
              statusLabel: 'In camp',
              onTap: () => push(context, CitizenDetailScreen(citizenId: id, options: data.options)),
            ),
          ),
        ),
      );
}

Widget citizenForm(CitizenFormOptions options, {String? citizenId, Json initial = const {}}) => Builder(builder: (context) {
      return FormPage(
        title: citizenId == null ? 'Register citizen' : 'Update citizen',
        initial: initial,
        draftKey: citizenId == null ? 'citizen_${session.uid}' : null,
        fields: citizenFields(options),
        onSubmit: (values) async {
          final body = {...options.complete(values), 'citizenId': ?citizenId};
          try {
            await store.call('saveCitizen', body);
          } on OperationError catch (error) {
            final possible = error.details is Map && (error.details as Map)['possibleDuplicate'] != null;
            if (!possible || !context.mounted || !await confirm(context, 'Possible duplicate', '${error.message}\n\nRegister as a different person?')) rethrow;
            await store.call('saveCitizen', {...body, 'confirmDistinct': true});
          }
        },
      );
    });

class CitizenDetailScreen extends StatefulWidget {
  const CitizenDetailScreen({super.key, required this.citizenId, required this.options});

  final String citizenId;
  final CitizenFormOptions options;

  @override
  State<CitizenDetailScreen> createState() => _CitizenDetailScreenState();
}

class _CitizenDetailScreenState extends State<CitizenDetailScreen> {
  Future<(Json, Json, Json)> _load() async {
    Future<Json> read(String collection) async => (await store.col(collection).doc(widget.citizenId).get()).data() ?? {};
    return (await read('citizens'), await read('citizen_private'), await read('citizen_health'));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Citizen record')),
        body: AsyncView(
          load: _load,
          builder: (context, data, reload) {
            final (citizen, private, health) = data;
            var history = store.col('camp_members').where('citizenId', isEqualTo: widget.citizenId);
            if (session.role == Roles.officer) history = history.where('localBodyId', isEqualTo: citizen['localBodyId']);
            var household = store.col('citizens').where('householdId', isEqualTo: citizen['householdId']);
            if (session.role == Roles.officer) household = household.where('localBodyId', isEqualTo: citizen['localBodyId']);
            return ListView(padding: const EdgeInsets.all(12), children: [
              InfoCard({
                'Citizen ID': widget.citizenId,
                'Name': citizen['fullName'],
                'Date of birth': '${formatDate(citizen['dob'])} (${describePerson(citizen)})',
                'Phone': citizen['phone'],
                'Alternative phone': private['altPhone'],
                'Emergency contact': private['emergencyContact'],
                'Blood group': private['bloodGroup'],
                'ID': '${govIdTypeLabels[private['govIdType']] ?? ''} ${private['govIdRef'] ?? ''}',
                'Masked Aadhaar': private['maskedAadhaar'],
                'Address': citizen['address'],
                'Local body': widget.options.bodyNames[citizen['localBodyId']],
                'Ward': widget.options.wardNames[citizen['wardId']],
                'Household': citizen['householdId'],
                'Relationship': citizen['relationship'],
                'Current camp': citizen['currentCampId'] ?? 'Not admitted',
                'Registered': formatDateTime(citizen['createdAt']),
                'Last updated': formatDateTime(citizen['updatedAt']),
              }),
              const SectionTitle('Health and diet'),
              InfoCard({
                'Categories': labelList(vulnerabilityFlags(health).toList(), vulnerabilityLabels),
                'Conditions': labelList(health['conditions'], conditionLabels),
                'Allergies': labelList(health['allergies'], allergenLabels),
                'Restrictions': labelList(health['restrictions'], restrictionLabels),
                'Mobility help': health['mobility'] == true ? 'Yes' : 'No',
                'Special nutrition': health['specialNutrition'],
                'Notes': health['notes'],
              }),
              FilledButton.icon(
                icon: const Icon(Icons.edit),
                label: const Text('Update information'),
                onPressed: () async {
                  await push(context, citizenForm(widget.options, citizenId: widget.citizenId, initial: {...citizen, ...private, ...health}));
                  reload();
                },
              ),
              QuerySection(title: 'Household members', query: household, builder: (id, d) => RecordTile(title: d['fullName'], subtitle: '$id · ${d['relationship']} · ${describePerson(d)}')),
              QuerySection(title: 'Camp history', query: history, builder: (_, d) => AdmissionTile(d)),
            ]);
          },
        ),
      );
}

class OfficerLocalBodies extends StatelessWidget {
  const OfficerLocalBodies({super.key});

  @override
  Widget build(BuildContext context) => AsyncView(
        load: () async => (options: await CitizenFormOptions.load(session.localBodyIds), citizens: await store.map(citizensInScope('citizens'))),
        builder: (context, data, reload) => ListView(padding: const EdgeInsets.all(12), children: [
          if (data.options.localBodies.isEmpty) const EmptyState('No local bodies assigned'),
          for (final body in data.options.localBodies.entries)
            Card(
              child: ExpansionTile(
                title: Text(body.value['name']),
                subtitle: Text('${localBodyTypeLabels[body.value['type']] ?? ''} · ${body.value['district']} · ${data.citizens.values.where((c) => c['localBodyId'] == body.key).length} citizens'),
                children: [
                  InfoCard({'Block': body.value['block'], 'Address': body.value['address'], 'Contact': body.value['contact'], 'Responsible officer': body.value['officerName']}),
                  for (final ward in data.options.wards.entries.where((w) => w.value['localBodyId'] == body.key))
                    ListTile(title: Text(ward.value['name']), trailing: Text('${data.citizens.values.where((c) => c['wardId'] == ward.key).length}')),
                ],
              ),
            ),
        ]),
      );
}
