import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'seed_service.dart';

const seederEnabled = bool.fromEnvironment('ENABLE_SEEDER', defaultValue: kDebugMode);

class Session {
  Session(this.uid, this.data);

  final String uid;
  final Map<String, dynamic> data;

  String get role => data['role'] ?? '';
  String get name => data['name'] ?? '';
  String get campId => data['campId'] ?? '';
  String get citizenId => data['citizenId'] ?? '';
  String get householdId => data['householdId'] ?? '';
  List<String> get godownIds => List<String>.from(data['godownIds'] ?? const []);
  List<String> get localBodyIds => List<String>.from(data['localBodyIds'] ?? const []);
  bool get active => data['status'] == 'active';
}

final sessionNotifier = ValueNotifier<Session?>(null);

Session get session => sessionNotifier.value!;

class AuthService {
  final FirebaseAuth auth = FirebaseAuth.instance;

  Future<void> signInStaff(String email, String password) async {
    try {
      await auth.signInWithEmailAndPassword(email: email.trim(), password: password);
    } on FirebaseAuthException catch (error) {
      if (!seederEnabled || email.trim() != seederEmail || password != seederPassword) rethrow;
      try {
        await auth.createUserWithEmailAndPassword(email: seederEmail, password: seederPassword);
      } on FirebaseAuthException {
        throw error;
      }
    }
  }

  String? emulatorHost;
  FirebaseAuth? _staffCreator;

  Future<FirebaseAuth> _creator() async {
    if (_staffCreator == null) {
      final app = await Firebase.initializeApp(name: 'staffCreator', options: Firebase.app().options);
      final creator = FirebaseAuth.instanceFor(app: app);
      if (emulatorHost != null) await creator.useAuthEmulator(emulatorHost!, 9099);
      _staffCreator = creator;
    }
    return _staffCreator!;
  }

  Future<String> ensureLogin(String email, String password) async {
    final creator = await _creator();
    try {
      return (await creator.createUserWithEmailAndPassword(email: email, password: password)).user!.uid;
    } on FirebaseAuthException catch (error) {
      if (error.code != 'email-already-in-use') rethrow;
      try {
        return (await creator.signInWithEmailAndPassword(email: email, password: password)).user!.uid;
      } on FirebaseAuthException {
        throw StateError('$email already exists with a different password. Delete it in the Firebase console and retry.');
      }
    } finally {
      await creator.signOut();
    }
  }

  Future<String> createLogin(String email, String password) async {
    await _creator();
    try {
      final created = await _staffCreator!.createUserWithEmailAndPassword(email: email, password: password);
      return created.user!.uid;
    } on FirebaseAuthException catch (error) {
      if (error.code != 'email-already-in-use') rethrow;
      final existing = await _staffCreator!.signInWithEmailAndPassword(email: email, password: password);
      final profile = await FirebaseFirestore.instance.doc('users/${existing.user!.uid}').get();
      if (profile.exists) rethrow;
      return existing.user!.uid;
    } finally {
      await _staffCreator!.signOut();
    }
  }

  Future<void> resetPassword(String email) => auth.sendPasswordResetEmail(email: email.trim());

  Future<void> requestOtp({
    required String phone,
    required void Function(String verificationId) onCodeSent,
    required void Function(String message) onError,
  }) =>
      auth.verifyPhoneNumber(
        phoneNumber: phone,
        verificationCompleted: (credential) async => auth.signInWithCredential(credential),
        verificationFailed: (error) => onError(error.message ?? 'Verification failed'),
        codeSent: (verificationId, _) => onCodeSent(verificationId),
        codeAutoRetrievalTimeout: (_) {},
      );

  Future<void> confirmOtp(String verificationId, String code) =>
      auth.signInWithCredential(PhoneAuthProvider.credential(verificationId: verificationId, smsCode: code.trim()));

  Future<void> signOut() async {
    await (await SharedPreferences.getInstance()).clear();
    await auth.signOut();
  }
}

final authService = AuthService();
