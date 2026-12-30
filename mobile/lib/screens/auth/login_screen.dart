import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/auth_service.dart';
import '../../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController(text: '+91');
  final _code = TextEditingController();
  String? _verificationId;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _attempt(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) showMessage(context, errorMessage(error));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _staffLogin() {
    if (!_email.text.contains('@') || _password.text.isEmpty) {
      showMessage(context, 'Enter your email and password');
      return;
    }
    _attempt(() => authService.signInStaff(_email.text, _password.text));
  }

  void _reset() {
    if (!_email.text.contains('@')) {
      showMessage(context, 'Enter your email first');
      return;
    }
    _attempt(() async {
      await authService.resetPassword(_email.text);
      if (mounted) showMessage(context, 'Password reset email sent');
    });
  }

  void _sendCode() {
    final phone = _phone.text.replaceAll(' ', '');
    if (!RegExp(r'^\+\d{11,14}$').hasMatch(phone)) {
      showMessage(context, 'Enter the number with country code');
      return;
    }
    _attempt(() => authService.requestOtp(
          phone: phone,
          onCodeSent: (id) {
            if (mounted) setState(() => _verificationId = id);
          },
          onError: (message) {
            if (mounted) showMessage(context, message);
          },
        ));
  }

  Widget _tab(List<Widget> children) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final child in children) Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
          if (_busy) const LinearProgressIndicator(),
        ]),
      );

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Relief Camp Management'),
            bottom: const TabBar(labelColor: Colors.white, unselectedLabelColor: Colors.white70, indicatorColor: Colors.white, tabs: [Tab(text: 'Staff'), Tab(text: 'Citizen')]),
          ),
          body: TabBarView(children: [
            _tab([
              const Icon(Icons.badge_outlined, size: 56, color: AppColors.primary),
              TextField(controller: _email, keyboardType: TextInputType.emailAddress, autocorrect: false, decoration: const InputDecoration(labelText: 'Email')),
              TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password'), onSubmitted: (_) => _staffLogin()),
              FilledButton(onPressed: _busy ? null : _staffLogin, child: const Text('Sign in')),
              TextButton(onPressed: _busy ? null : _reset, child: const Text('Forgot password?')),
            ]),
            _tab([
              const Icon(Icons.phone_android, size: 56, color: AppColors.primary),
              TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Registered phone number')),
              if (_verificationId == null)
                FilledButton(onPressed: _busy ? null : _sendCode, child: const Text('Send code'))
              else ...[
                TextField(controller: _code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code from SMS')),
                FilledButton(onPressed: _busy ? null : () => _attempt(() => authService.confirmOtp(_verificationId!, _code.text)), child: const Text('Verify and sign in')),
                TextButton(onPressed: () => setState(() => _verificationId = null), child: const Text('Change number')),
              ],
            ]),
          ]),
        ),
      );
}
