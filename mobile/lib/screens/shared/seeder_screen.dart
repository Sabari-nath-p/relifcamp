import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../services/seed_service.dart';
import '../../widgets/common.dart';

class SeederScreen extends StatefulWidget {
  const SeederScreen({super.key});

  @override
  State<SeederScreen> createState() => _SeederScreenState();
}

class _SeederScreenState extends State<SeederScreen> {
  final _service = SeedService(FirebaseFirestore.instance, authService.ensureLogin);
  bool _busy = false;
  String _status = '';

  void _report(String message) {
    if (mounted) setState(() => _status = message);
  }

  Future<void> _run(String title, String warning, Future<String> Function() action) async {
    if (!await confirm(context, title, warning)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _status = 'Working';
    });
    try {
      _report(await action());
    } catch (error) {
      _report('Failed: ${errorMessage(error)}');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _seedAdmin() => _run('Seed admin', 'The administrator profile for $adminEmail will be created or overwritten.', () async {
        await _service.seedAdmin();
        return 'Administrator ready\n$adminEmail\n$demoPassword';
      });

  void _loadDemo() => _run('Load demo data', 'All existing data in this project will be deleted and replaced with demonstration data.', () async {
        final result = await _service.loadDemoData(onProgress: _report);
        return 'Loaded ${result.citizens} citizens and ${result.camps} camps.\n\n'
            'Staff password: $demoPassword\n'
            '$adminEmail\nofficer1@demo.test\nvolunteer1@demo.test\nmanager1@demo.test\n\n'
            'Citizen: ${result.citizenPhone}\nCitizen ID: ${result.citizenId}\nDate of birth: ${result.citizenDob}';
      });

  void _loadModel() => _run('Load allocation model', 'The model version and priority weights will be overwritten.', () async {
        await _service.loadModel();
        return 'Allocation model configuration loaded';
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Data seeder'),
          actions: [IconButton(onPressed: _busy ? null : authService.signOut, icon: const Icon(Icons.logout), tooltip: 'Sign out')],
        ),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          FilledButton.icon(onPressed: _busy ? null : _seedAdmin, icon: const Icon(Icons.admin_panel_settings_outlined), label: const Text('Seed admin')),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _busy ? null : _loadDemo, icon: const Icon(Icons.dataset_outlined), label: const Text('Load demo data and users')),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _busy ? null : _loadModel, icon: const Icon(Icons.tune), label: const Text('Load allocation model')),
          const SizedBox(height: 24),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          SelectableText(_status),
        ]),
      );
}
