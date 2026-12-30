import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../forms/citizen_fields.dart';
import '../../forms/form_page.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';
import '../government/officer_screens.dart';
import 'entity_forms.dart';

class StaffScreen extends StatelessWidget {
  const StaffScreen({super.key, required this.role});

  final String role;

  Future<void> _edit(BuildContext context, String? uid, Json data) async {
    final bodies = await store.names('local_bodies');
    final camps = await store.names('camps');
    final godowns = await store.names('godowns');
    if (!context.mounted) return;
    await push(
      context,
      FormPage(
        title: uid == null ? 'New ${roleLabels[role]}' : 'Edit ${roleLabels[role]}',
        initial: uid == null
            ? const {'status': 'active'}
            : data,
        fields: [
          const FieldSpec('name', 'Full name', required: true),
          const FieldSpec('phone', 'Phone number', required: true, validator: phoneValidator),
          if (uid == null) ...[
            FieldSpec('email', 'Email', required: true, validator: (v) => v.contains('@') ? null : 'Enter a valid email'),
            FieldSpec('password', 'Temporary password', type: FieldType.password, required: true, validator: (v) => v.length >= 8 ? null : 'At least 8 characters'),
          ],
          const FieldSpec('address', 'Address', type: FieldType.multiline),
          const FieldSpec('emergencyContact', 'Emergency contact'),
          const FieldSpec('joiningDate', 'Joining date', type: FieldType.date),
          if (role == Roles.officer) FieldSpec('localBodyIds', 'Assigned local bodies', type: FieldType.multi, options: bodies),
          if (role == Roles.volunteer) FieldSpec('campId', 'Assigned camp', type: FieldType.choice, options: camps),
          if (role == Roles.godown) FieldSpec('godownIds', 'Assigned godowns', type: FieldType.multi, options: godowns),
          if (uid != null) activeStatus,
        ],
        onSubmit: (values) => store.call(uid == null ? 'createStaffAccount' : 'updateStaffAccount', {...values, 'role': role, 'uid': ?uid}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${roleLabels[role]}s')),
        floatingActionButton: FloatingActionButton(onPressed: () => _edit(context, null, const {}), tooltip: 'Add', child: const Icon(Icons.person_add)),
        body: QueryList(
          query: store.col('users').where('role', isEqualTo: role),
          searchText: (d) => '${d['name']} ${d['email']} ${d['phone']}',
          sort: (a, b) => '${a['name']}'.compareTo('${b['name']}'),
          itemBuilder: (context, uid, data) => RecordTile(
            title: data['name'],
            subtitle: '${data['email']}\n${data['phone']}',
            status: data['status'],
            onTap: () => showModalBottomSheet<void>(
              context: context,
              builder: (sheet) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                    leading: const Icon(Icons.edit),
                    title: const Text('Edit, assign or deactivate'),
                    onTap: () {
                      Navigator.pop(sheet);
                      _edit(context, uid, data);
                    },
                  ),
                  if (role == Roles.officer)
                    ListTile(
                      leading: const Icon(Icons.people),
                      title: const Text('Citizens registered by this officer'),
                      onTap: () {
                        Navigator.pop(sheet);
                        push(context, Scaffold(appBar: AppBar(title: Text(data['name'])), body: CitizensScreen(createdBy: uid)));
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: const Text('Activity'),
                    onTap: () {
                      Navigator.pop(sheet);
                      push(context, ActivityScreen(uid: uid, name: data['name']));
                    },
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key, this.uid, this.name});

  final String? uid;
  final String? name;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(name == null ? 'Audit log' : 'Activity: $name')),
        body: QueryList(
          query: uid == null ? store.col('audit_logs').orderBy('createdAt', descending: true).limit(200) : store.col('audit_logs').where('createdBy', isEqualTo: uid).limit(200),
          sort: newestFirst,
          searchText: (d) => '${d['action']} ${d['target']}',
          itemBuilder: (context, id, d) => RecordTile(title: '${d['action']}', subtitle: '${d['target']}\n${(d['createdAt'] as dynamic)?.toDate() ?? ''}'),
        ),
      );
}
