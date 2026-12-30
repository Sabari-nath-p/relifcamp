import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'services/auth_service.dart';

const useEmulator = bool.fromEnvironment('USE_EMULATOR', defaultValue: kDebugMode);
const emulatorHost = String.fromEnvironment('EMULATOR_HOST');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // if (useEmulator) {
  //   final host = emulatorHost.isNotEmpty
  //       ? emulatorHost
  //       : defaultTargetPlatform == TargetPlatform.android
  //           ? '10.0.2.2'
  //           : '127.0.0.1';
  //   authService.emulatorHost = host;
  // }
  FirebaseFirestore.instance.settings = FirebaseFirestore.instance.settings.copyWith(persistenceEnabled: true);
  runApp(const ReliefCampApp());
}
