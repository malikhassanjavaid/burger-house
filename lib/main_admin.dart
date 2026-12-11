import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'features/admin/admin_app.dart';
import 'firebase_options.dart';

/// Entry point for the Hungry Spot manager dashboard (desktop web).
///
/// Build it with:
///   flutter build web -t lib/main_admin.dart --output build/admin_web
///     --dart-define-from-file=stripe.config.json
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const AdminApp());
}
