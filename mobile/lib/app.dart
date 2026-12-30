import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'core/constants/constants.dart';
import 'core/routes/routes.dart';
import 'core/theme/app_theme.dart';
import 'screens/auth/link_citizen_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/shared/home_shell.dart';
import 'screens/shared/seeder_screen.dart';
import 'services/auth_service.dart';
import 'services/seed_service.dart';
import 'widgets/common.dart';

class ReliefCampApp extends StatelessWidget {
  const ReliefCampApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Relief Camp Management',
        theme: buildTheme(),
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        debugShowCheckedModeBanner: false,
        home: const AuthGate(),
      );
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _auth = FirebaseAuth.instance.authStateChanges();

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: _auth,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const _Splash();
          final user = snapshot.data;
          if (user == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) => navigatorKey.currentState?.popUntil((route) => route.isFirst));
          }
          if (user == null) return const LoginScreen();
          if (seederEnabled && user.email == seederEmail) return const SeederScreen();
          return ProfileGate(key: ValueKey(user.uid), user: user);
        },
      );
}

class ProfileGate extends StatefulWidget {
  const ProfileGate({super.key, required this.user});

  final User user;

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  late final _profile = FirebaseFirestore.instance.doc('users/${widget.user.uid}').snapshots();
  Future<Map<String, dynamic>>? _citizen;

  Future<Map<String, dynamic>> _citizenRecord(String citizenId) async =>
      (await FirebaseFirestore.instance.doc('citizens/$citizenId').get()).data() ?? const {};

  Widget _blocked(String message) => Scaffold(
        body: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          EmptyState(message, icon: Icons.lock_outline),
          OutlinedButton(onPressed: authService.signOut, child: const Text('Sign out')),
        ]),
      );

  @override
  Widget build(BuildContext context) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _profile,
        builder: (context, snapshot) {
          if (snapshot.hasError) return _blocked(errorMessage(snapshot.error!));
          if (!snapshot.hasData) return const _Splash();
          final data = snapshot.data!.data();
          if (data == null) {
            if (widget.user.phoneNumber != null) return const LinkCitizenScreen();
            return _blocked('No profile is set up for this account. Contact the administrator.');
          }
          final current = Session(widget.user.uid, data);
          if (!current.active) return _blocked('This account has been deactivated.');
          final key = ValueKey('${current.role}${current.campId}${current.godownIds.join()}${current.localBodyIds.join()}');
          if (current.role != Roles.citizen) {
            sessionNotifier.value = current;
            return HomeShell(key: key);
          }
          _citizen ??= _citizenRecord(current.citizenId);
          return FutureBuilder<Map<String, dynamic>>(
            future: _citizen,
            builder: (context, citizen) {
              if (citizen.hasError) return _blocked(errorMessage(citizen.error!));
              if (!citizen.hasData) return const _Splash();
              sessionNotifier.value = Session(current.uid, {
                ...current.data,
                'name': citizen.data!['fullName'] ?? current.data['name'],
                'householdId': citizen.data!['householdId'] ?? '',
              });
              return HomeShell(key: key);
            },
          );
        },
      );
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}
