import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../forms/form_page.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Session?>(
        valueListenable: sessionNotifier,
        builder: (context, current, _) {
          if (current == null) return const SizedBox.shrink();
          final data = current.data;
          return ListView(padding: const EdgeInsets.all(12), children: [
            InfoCard({
              'Name': current.name,
              'Role': roleLabels[current.role],
              'Email': data['email'],
              'Phone': data['phone'],
              'Address': data['address'],
              'Emergency contact': data['emergencyContact'],
              'Joining date': data['joiningDate'],
            }),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.edit),
              label: const Text('Edit contact details'),
              onPressed: () => push(
                context,
                FormPage(
                  title: 'Edit contact details',
                  initial: data,
                  fields: [
                    FieldSpec('phone', 'Phone', required: true, readOnly: current.role == Roles.citizen),
                    const FieldSpec('address', 'Address', type: FieldType.multiline),
                    const FieldSpec('emergencyContact', 'Emergency contact'),
                  ],
                  onSubmit: (values) => store.save('users', current.uid, {...values, 'status': data['status']}),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (data['email'] != null)
              OutlinedButton.icon(
                icon: const Icon(Icons.lock_reset),
                label: const Text('Reset password by email'),
                onPressed: () => runAction(context, () => authService.resetPassword(data['email']), success: 'Password reset email sent'),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(icon: const Icon(Icons.logout), label: const Text('Sign out'), onPressed: authService.signOut),
          ]);
        },
      );
}
