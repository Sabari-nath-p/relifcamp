import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class MembersScreen extends StatelessWidget {
  const MembersScreen({super.key, this.campId});

  final String? campId;

  @override
  Widget build(BuildContext context) {
    final camp = campId ?? session.campId;
    if (camp.isEmpty) return const EmptyState('No camp is assigned to you yet');
    final volunteer = session.role == Roles.volunteer;
    return Scaffold(
      floatingActionButton: volunteer
          ? FloatingActionButton.extended(icon: const Icon(Icons.person_search), label: const Text('Admit'), onPressed: () => push(context, const AdmitScreen()))
          : null,
      body: Column(children: [
        if (volunteer)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => push(context, const RegistrationRequestsScreen()), child: const Text('Registration requests'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(onPressed: () => push(context, const TransfersScreen()), child: const Text('Incoming transfers'))),
            ]),
          ),
        Expanded(
          child: QueryList(
            query: store.col('camp_members').where('campId', isEqualTo: camp),
            sort: newestFirst,
            searchText: (d) => '${d['name']} ${d['phone']} ${d['citizenId']}',
            filters: [
              ListFilter('Admission status', const {'active': 'Active', 'discharged': 'Discharged', 'transferred': 'Transferred'}, (_, d, v) => d['status'] == v),
              ListFilter('Age category', ageCategoryLabels, (_, d, v) => toDate(d['dob']) != null && ageCategory(toDate(d['dob'])!) == v),
              ListFilter('Category', vulnerabilityLabels, (_, d, v) => (d['flags'] as List? ?? []).contains(v)),
            ],
            emptyText: 'No camp members',
            itemBuilder: (context, id, d) => RecordTile(
              title: d['name'],
              subtitle: '${describePerson(d)}${d['provisional'] == true ? ' · verification pending' : ''}\n${labelList(d['flags'], vulnerabilityLabels)}',
              status: d['status'],
              onTap: () => push(context, MemberDetailScreen(memberId: id)),
            ),
          ),
        ),
      ]),
    );
  }
}

class MemberDetailScreen extends StatelessWidget {
  const MemberDetailScreen({super.key, required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Camp member')),
        body: StreamBuilder(
          stream: store.col('camp_members').doc(memberId).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return ErrorState(snapshot.error!);
            final d = snapshot.data?.data();
            if (d == null) return const Center(child: CircularProgressIndicator());
            final active = d['status'] == 'active';
            final mine = session.role == Roles.admin || d['campId'] == session.campId;
            return ListView(padding: const EdgeInsets.all(12), children: [
              InfoCard({
                'Name': d['name'],
                'Citizen ID': d['citizenId'] ?? 'Provisional admission',
                'Details': describePerson(d),
                'Camp': d['campName'],
                'Admitted': formatDateTime(d['admittedAt']),
                'Reason': d['admissionReason'],
                'Status': d['status'],
                'Categories': labelList(d['flags'], vulnerabilityLabels),
                'Allergies': labelList(d['allergies'], allergenLabels),
                'Dietary restrictions': labelList(d['restrictions'], restrictionLabels),
                'Mobility help': d['mobility'] == true ? 'Yes' : 'No',
                'Special requirements': d['specialRequirements'],
                if (d['transferRequest'] != null) 'Transfer requested to': d['transferRequest']['toCampName'],
                if (!active) 'Left': formatDateTime(d['dischargedAt']),
                if (!active) 'Exit reason': d['dischargeReason'],
              }),
              if (active && mine) ...[
                FilledButton.icon(icon: const Icon(Icons.restaurant), label: const Text('Distribute supplies'), onPressed: () => _distribute(context, d)),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => push(
                    context,
                    FormPage(
                      title: 'Admission details',
                      initial: d,
                      fields: const [
                        FieldSpec('admissionReason', 'Admission reason', required: true),
                        FieldSpec('specialRequirements', 'Special requirements', type: FieldType.multiline),
                      ],
                      onSubmit: (values) => store.call('updateAdmission', {...values, 'memberId': memberId}),
                    ),
                  ),
                  child: const Text('Edit admission details'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => push(
                    context,
                    FormPage(
                      title: 'Discharge',
                      submitLabel: 'Discharge',
                      success: 'Discharged',
                      fields: const [FieldSpec('reason', 'Discharge reason', required: true)],
                      onSubmit: (values) => store.call('dischargeMember', {...values, 'memberId': memberId}),
                    ),
                  ),
                  child: const Text('Discharge'),
                ),
                const SizedBox(height: 8),
                if (session.role == Roles.volunteer) OutlinedButton(onPressed: () => _transfer(context, d), child: const Text('Request camp transfer')),
              ],
              QuerySection(
                title: 'Supplies received',
                query: store.col('distributions').where('campId', isEqualTo: d['campId']).where('memberId', isEqualTo: memberId),
                builder: (_, data) => DistributionTile(data),
              ),
            ]);
          },
        ),
      );

  Future<void> _transfer(BuildContext context, Json member) async {
    final camps = await store.names('camps', query: store.col('camps').where('status', isEqualTo: 'active'));
    camps.remove(member['campId']);
    if (!context.mounted) return;
    await push(
      context,
      FormPage(
        title: 'Request transfer',
        submitLabel: 'Send request',
        success: 'Transfer requested',
        fields: [
          FieldSpec('toCampId', 'Destination camp', type: FieldType.choice, options: camps, required: true),
          const FieldSpec('reason', 'Reason', required: true),
        ],
        onSubmit: (values) => store.call('requestTransfer', {...values, 'memberId': memberId}),
      ),
    );
  }

  Future<void> _distribute(BuildContext context, Json member) async {
    final inventory = await store.map(store.col('camp_inventory').where('campId', isEqualTo: member['campId']));
    final stock = {for (final s in inventory.values) s['itemId'] as String: s};
    stock.removeWhere((_, s) => (s['quantity'] as num) <= 0);
    if (!context.mounted) return;
    if (stock.isEmpty) {
      showMessage(context, 'The camp has no stock to distribute');
      return;
    }
    final requestId = store.newRequestId();
    await push(
      context,
      FormPage(
        title: 'Distribute to ${member['name']}',
        submitLabel: 'Record distribution',
        success: 'Distribution recorded',
        initial: const {'type': 'individual'},
        fields: [
          FieldSpec('type', 'Distribution type', type: FieldType.choice, options: distributionTypeLabels, required: true),
          FieldSpec('itemId', 'Item', type: FieldType.choice, required: true, options: {
            for (final s in stock.entries) s.key: '${s.value['itemName']} (${formatQuantity(s.value['quantity'], s.value['unit'])} in camp)',
          }),
          const FieldSpec('quantity', 'Quantity in grams, millilitres or pieces', type: FieldType.integer, required: true),
          const FieldSpec('remarks', 'Remarks'),
        ],
        onSubmit: (values) => store.call('distributeSupplies', {...values, 'requestId': requestId, 'campId': member['campId'], 'memberId': memberId}),
      ),
    );
  }
}

class AdmitScreen extends StatefulWidget {
  const AdmitScreen({super.key});

  @override
  State<AdmitScreen> createState() => _AdmitScreenState();
}

class _AdmitScreenState extends State<AdmitScreen> {
  final _query = TextEditingController();
  final _selected = <String>{};
  List<Json>? _results;
  bool _cached = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.length < 3) {
      showMessage(context, 'Enter at least 3 characters');
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    final key = 'search_${session.uid}_${query.toLowerCase()}';
    List<Json> parse(List<dynamic> list) => list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    try {
      final response = await store.call('searchCitizens', {'query': query});
      await preferences.setString(key, jsonEncode(response['results']));
      if (mounted) {
        setState(() {
          _results = parse(response['results'] as List);
          _cached = false;
          _selected.clear();
        });
      }
    } catch (error) {
      final saved = preferences.getString(key);
      if (!mounted) return;
      if (saved == null) {
        showMessage(context, errorMessage(error), retry: _search);
        return;
      }
      setState(() {
        _results = parse(jsonDecode(saved) as List);
        _cached = true;
      });
    }
  }

  Widget _person(Json person) {
    final admitted = person['admitted'] == true;
    return CheckboxListTile(
      value: _selected.contains(person['id']),
      onChanged: admitted
          ? null
          : (on) => setState(() {
                if (on != true) {
                  _selected.remove(person['id']);
                } else if (_selected.length < 8) {
                  _selected.add(person['id']);
                } else {
                  showMessage(context, 'Admit at most 8 people at a time');
                }
              }),
      title: Text(person['fullName']),
      subtitle: Text('${person['id']} · ${describePerson(person)} ${person['phone']}${admitted ? '\nAlready admitted to a camp' : ''}'),
    );
  }

  Future<void> _admit() async {
    await push(
      context,
      FormPage(
        title: 'Admission of ${_selected.length}',
        submitLabel: 'Admit',
        success: 'Admitted to camp',
        initial: const {'admissionReason': 'Disaster displacement'},
        fields: const [
          FieldSpec('admissionReason', 'Admission reason', required: true),
          FieldSpec('identityVerified', 'I have verified their identity', type: FieldType.toggle),
        ],
        onSubmit: (values) async {
          if (values['identityVerified'] != true) throw StateError('Verify identity before admitting');
          await store.call('admitCitizens', {...values, 'campId': session.campId, 'citizenIds': _selected.toList()});
          if (mounted) {
            setState(() {
              _selected.clear();
              _results = null;
            });
          }
        },
      ),
    );
  }

  Future<void> _register() async {
    try {
      final options = await CitizenFormOptions.load();
      if (mounted) await push(context, registrationForm(options));
    } catch (error) {
      if (mounted) showMessage(context, errorMessage(error), retry: _register);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Admit citizens')),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          TextField(
            controller: _query,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(labelText: 'Citizen ID, name, phone or ID reference', suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search)),
          ),
          if (_cached) const ListTile(leading: Icon(Icons.cloud_off), title: Text('Saved results from an earlier search')),
          if (_results?.isEmpty ?? false) const EmptyState('No verified citizen found'),
          for (final result in _results ?? const <Json>[])
            Card(
              child: Column(children: [
                _person(result),
                if ((result['household'] as List).isNotEmpty)
                  ExpansionTile(
                    title: const Text('Household members'),
                    children: [for (final member in result['household'] as List) _person(Map<String, dynamic>.from(member as Map))],
                  ),
              ]),
            ),
        ]),
        bottomNavigationBar: BottomActions([
          if (_selected.isNotEmpty) ...[
            FilledButton(onPressed: _admit, child: Text('Admit ${_selected.length} selected')),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(icon: const Icon(Icons.person_add), label: const Text('Citizen not found: new registration'), onPressed: _register),
        ]),
      );
}

Widget registrationForm(CitizenFormOptions options, {String? requestId, Json initial = const {}}) {
  final operation = store.newRequestId();
  return FormPage(
    title: requestId == null ? 'New citizen registration' : 'Correct registration',
    submitLabel: 'Submit for verification',
    success: 'Submitted and provisionally admitted',
    initial: initial,
    draftKey: requestId == null ? 'registration_${session.uid}' : null,
    fields: [const FieldSpec('admissionReason', 'Admission reason'), ...citizenFields(options)],
    onSubmit: (values) => store.call('submitCitizenRequest', {...options.complete(values), 'requestId': operation, 'id': ?requestId}),
  );
}

class RegistrationRequestsScreen extends StatelessWidget {
  const RegistrationRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Registration requests')),
        body: QueryList(
          query: store.col('citizen_requests').where('campId', isEqualTo: session.campId),
          sort: newestFirst,
          searchText: (d) => '${d['fullName']}',
          emptyText: 'No requests submitted',
          itemBuilder: (context, id, d) => RecordTile(
            title: d['fullName'],
            subtitle: '${formatDateTime(d['createdAt'])}${'${d['reviewNote']}'.isEmpty ? '' : '\n${d['reviewNote']}'}',
            status: d['status'],
            statusLabel: requestStatusLabels[d['status']],
            onTap: d['status'] != 'correction_required'
                ? null
                : () async {
                    final options = await CitizenFormOptions.load();
                    if (context.mounted) {
                      await push(context, registrationForm(options, requestId: id, initial: {...Map<String, dynamic>.from(d['data']), 'admissionReason': d['admissionReason']}));
                    }
                  },
          ),
        ),
      );
}

class TransfersScreen extends StatelessWidget {
  const TransfersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final admin = session.role == Roles.admin;
    return Scaffold(
      appBar: AppBar(title: const Text('Transfer requests')),
      body: QueryList(
        query: admin
            ? store.col('camp_members').where('status', isEqualTo: 'active')
            : store.col('camp_members').where('transferRequest.toCampId', isEqualTo: session.campId),
        where: (_, d) => d['transferRequest'] != null,
        emptyText: 'No pending transfers',
        itemBuilder: (context, id, d) => Card(
          child: ListTile(
            title: Text(d['name']),
            subtitle: Text('${d['campName']} → ${d['transferRequest']['toCampName']}\n${d['transferRequest']['reason']}'),
            isThreeLine: true,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                icon: const Icon(Icons.check),
                tooltip: 'Accept',
                onPressed: () => runAction(context, () => store.call('decideTransfer', {'memberId': id, 'accept': true}), success: 'Transferred'),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Decline',
                onPressed: () => runAction(context, () => store.call('decideTransfer', {'memberId': id, 'accept': false}), success: 'Declined'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
