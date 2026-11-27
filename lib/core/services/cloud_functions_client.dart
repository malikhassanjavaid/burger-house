import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

/// A user-facing error from a Hungry Spot Cloud Function call.
class CloudFunctionException implements Exception {
  const CloudFunctionException(this.message, {this.code = 'unknown'});

  final String message;

  /// The callable error code, e.g. `failed-precondition` or `unavailable`.
  final String code;

  @override
  String toString() => message;
}

/// Calls Hungry Spot's callable Cloud Functions, with one retry for expired
/// sign-in tokens and transient network failures.
///
/// When the app is started with `--dart-define=USE_FIREBASE_EMULATORS=true`
/// calls go to the local Functions emulator over HTTP instead.
class CloudFunctionsClient {
  CloudFunctionsClient([this._functions]);

  final FirebaseFunctions? _functions;

  static const _callTimeout = Duration(seconds: 30);
  static const _retryDelay = Duration(milliseconds: 650);
  static const _useFunctionsEmulator = bool.fromEnvironment(
    'USE_FIREBASE_EMULATORS',
    defaultValue: false,
  );
  static const _functionsEmulatorHost = String.fromEnvironment(
    'FUNCTIONS_EMULATOR_HOST',
    defaultValue: '127.0.0.1',
  );
  static const _functionsEmulatorPort = int.fromEnvironment(
    'FUNCTIONS_EMULATOR_PORT',
    defaultValue: 5001,
  );

  Future<Map<String, dynamic>> call(
    String name,
    Map<String, dynamic> payload,
  ) async {
    if (_useFunctionsEmulator) {
      return _callEmulatorFunction(name, payload);
    }

    final functions = _functions ?? FirebaseFunctions.instance;
    for (var attempt = 0; ; attempt++) {
      try {
        if (attempt > 0) {
          await FirebaseAuth.instance.currentUser?.getIdToken(true);
          await Future<void>.delayed(_retryDelay);
        }

        final callable = functions.httpsCallable(
          name,
          options: HttpsCallableOptions(timeout: _callTimeout),
        );
        final response = await callable.call<Map<String, dynamic>>(payload);
        return Map<String, dynamic>.from(response.data);
      } on FirebaseFunctionsException catch (error) {
        final canRetry = switch (error.code) {
          'unavailable' || 'deadline-exceeded' || 'unauthenticated' => true,
          _ => false,
        };
        if (attempt == 0 && canRetry) continue;
        throw _mapFunctionsError(error);
      }
    }
  }

  CloudFunctionException _mapFunctionsError(FirebaseFunctionsException error) {
    return switch (error.code) {
      'unauthenticated' => const CloudFunctionException(
        'Your sign-in session expired. Please sign in again and retry.',
        code: 'unauthenticated',
      ),
      'unavailable' || 'deadline-exceeded' => CloudFunctionException(
        'Hungry Spot could not be reached. Check your connection and retry.',
        code: error.code,
      ),
      'internal' => const CloudFunctionException(
        'Something went wrong on our side. Please try again.',
        code: 'internal',
      ),
      _ => CloudFunctionException(
        error.message ?? 'Something went wrong. Please try again.',
        code: error.code,
      ),
    };
  }

  Future<Map<String, dynamic>> _callEmulatorFunction(
    String name,
    Map<String, dynamic> payload,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const CloudFunctionException(
        'Please sign in again before continuing.',
        code: 'unauthenticated',
      );
    }

    final projectId = Firebase.app().options.projectId;
    final endpoint = Uri.parse(
      'http://$_functionsEmulatorHost:$_functionsEmulatorPort/'
      '$projectId/us-central1/$name',
    );

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final idToken = await user.getIdToken(attempt > 0);
        if (idToken == null || idToken.isEmpty) {
          throw const CloudFunctionException(
            'Your sign-in session expired. Please sign in again and retry.',
            code: 'unauthenticated',
          );
        }

        final response = await http
            .post(
              endpoint,
              headers: {
                'Authorization': 'Bearer $idToken',
                'Content-Type': 'application/json; charset=utf-8',
              },
              body: jsonEncode({'data': payload}),
            )
            .timeout(_callTimeout);

        final decoded = response.body.isEmpty
            ? <String, dynamic>{}
            : Map<String, dynamic>.from(
                jsonDecode(response.body) as Map<dynamic, dynamic>,
              );
        final functionError = decoded['error'];
        final isUnauthenticated =
            response.statusCode == 401 ||
            (functionError is Map &&
                functionError['status'] == 'UNAUTHENTICATED');

        if (isUnauthenticated && attempt == 0) {
          await user.getIdToken(true);
          await Future<void>.delayed(_retryDelay);
          continue;
        }

        if (response.statusCode < 200 ||
            response.statusCode >= 300 ||
            functionError != null) {
          final message = functionError is Map
              ? functionError['message'] as String?
              : null;
          final status = functionError is Map
              ? (functionError['status'] as String?)
              : null;
          throw CloudFunctionException(
            message ?? 'The local Functions emulator is unavailable.',
            code: status?.toLowerCase().replaceAll('_', '-') ?? 'unknown',
          );
        }

        final result = decoded['result'] ?? decoded['data'];
        if (result is! Map) {
          throw const CloudFunctionException(
            'The local Functions emulator returned an invalid response.',
          );
        }
        return Map<String, dynamic>.from(result);
      } on TimeoutException {
        throw const CloudFunctionException(
          'The local Functions emulator timed out. Keep the phone connected '
          'by USB and restart the local test service.',
          code: 'deadline-exceeded',
        );
      } on http.ClientException {
        throw const CloudFunctionException(
          'The local Functions emulator cannot be reached. Keep the phone '
          'connected by USB and start the app with run_hot_reload.ps1.',
          code: 'unavailable',
        );
      } on FormatException {
        throw const CloudFunctionException(
          'The local Functions emulator returned an invalid response.',
        );
      }
    }

    throw const CloudFunctionException(
      'Your sign-in session expired. Please sign in again and retry.',
      code: 'unauthenticated',
    );
  }
}
