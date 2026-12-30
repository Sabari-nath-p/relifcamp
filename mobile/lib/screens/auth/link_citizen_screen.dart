import 'package:flutter/material.dart';

import '../../core/utils/format.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';

class LinkCitizenScreen extends StatefulWidget {
  const LinkCitizenScreen({super.key});

  @override
  State<LinkCitizenScreen> createState() => _LinkCitizenScreenState();
}

class _LinkCitizenScreenState extends State<LinkCitizenScreen> {
  final _citizenId = TextEditingController();
  DateTime? _birthDate;

  @override
  void dispose() {
    _citizenId.dispose();
    super.dispose();
  }

  Future<void> _link() async {
    if (_citizenId.text.trim().isEmpty || _birthDate == null) {
      showMessage(context, 'Enter your citizen ID and date of birth');
      return;
    }
    await runAction(context, () async {
      await store.call('linkCitizenAccount', {'citizenId': _citizenId.text.trim(), 'dob': isoDate(_birthDate!)});
    }, success: 'Account linked');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Link your record'), actions: [IconButton(onPressed: authService.signOut, icon: const Icon(Icons.logout), tooltip: 'Sign out')]),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          const Text('Your phone number must match the one on your verified citizen record.'),
          const SizedBox(height: 16),
          TextField(controller: _citizenId, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Citizen ID')),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today),
            label: Text(_birthDate == null ? 'Select date of birth' : formatDate(_birthDate)),
            onPressed: () async {
              final picked = await showDatePicker(context: context, initialDate: DateTime(1990), firstDate: DateTime(1900), lastDate: DateTime.now());
              if (picked != null) setState(() => _birthDate = picked);
            },
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _link, child: const Text('Link account')),
        ]),
      );
}
