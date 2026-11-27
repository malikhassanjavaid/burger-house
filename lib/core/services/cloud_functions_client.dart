import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

/// A user-facing error from a Hungry Spot server call.
class CloudFunctionException implements Exception {
  const CloudFunctionException(this.message, {this.code = 'unknown'});

  final String message;

  /// The callable error code, e.g. `failed-precondition` or `unavailable`.
  final String code;

  @override
  String toString() => message;
}

/// Returns a Firebase ID token for the signed-in customer, or null.
typedef IdTokenProvider = Future<String?> Function(bool forceRefresh);

/// Calls Hungry Spot's server endpoints (quoteOrder, placeOrder, payments,
/// account deletion), with one retry for expired sign-in tokens and
/// transient network failures.
///
/// Where the server runs is chosen at build time:
/// * `--dart-define=API_BASE_URL=https://...` uses the free Vercel server
///   (`POST <API_BASE_URL>/api/<name>`).
/// * `--dart-define=USE_FIREBASE_EMULATORS=true` uses the local Firebase
///   Functions emulator (`tools/run_hot_reload.ps1`).
/// * Otherwise, deployed Firebase Cloud Functions (needs the Blaze plan).
///
/// The Vercel server and the emulator speak the same callable wire format:
/// `{"data": ...}` in, `{"result": ...}` or `{"error": {...}}` out.
class CloudFunctionsClient {
  CloudFunctionsClient({
    this._functions,
    this._httpClient,
    IdTokenProvider? idToken,
    String? apiBaseUrl,
  }) : _idToken = idToken ?? _currentUserIdToken,
       _apiBaseUrl = apiBaseUrl ?? _configuredApiBaseUrl;

  final FirebaseFunctions? _functions;
  final http.Client? _httpClient;
  final IdTokenProvider _idToken;
  final String _apiBaseUrl;

  static const _configuredApiBaseUrl = String.fromEnvironment('API_BASE_URL');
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

  static Future<String?> _currentUserIdToken(bool forceRefresh) async {
    return FirebaseAuth.instance.currentUser?.getIdToken(forceRefresh);
  }

  Future<Map<String, dynamic>> call(
    String name,
    Map<String, dynamic> payload,
  ) async {
    if (_useFunctionsEmulator) {
      final projectId = Firebase.app().options.projectId;
      return _callHttp(
        Uri.parse(
          'http://$_functionsEmulatorHost:$_functionsEmulatorPort/'
          '$projectId/us-central1/$name',
        ),
        payload,
        isLocalEmulator: true,
      );
    }
    final apiBaseUrl = _apiBaseUrl.trim();
    if (apiBaseUrl.isNotEmpty) {
      final base = apiBaseUrl.endsWith('/')
          ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
          : apiBaseUrl;
      return _callHttp(Uri.parse('$base/api/$name'), payload);
    }
    return _callFirebase(name, payload);
  }

  Future<Map<String, dynamic>> _callFirebase(
    String name,
    Map<String, dynamic> payload,
  ) async {
    final functions = _functions ?? FirebaseFunctions.instance;
    for (var attempt = 0; ; attempt++) {
      try {
        if (attempt > 0) {
          await _idToken(true);
          await Future<void>.delayed(_retryDelay);
        }

        final callable = functions.httpsCallable(
          name,
          options: HttpsCallableOptions(timeout: _callTimeout),
        );
        final response = await callable.call<Map<String, dynamic>>(payload);
        return Map<String, dynamic>.from(response.data);
      } on FirebaseFunctionsException catch (error) {
        if (attempt == 0 && _isRetryable(error.code)) continue;
        throw _friendlyError(error.code, error.message);
      }
    }
  }

  Future<Map<String, dynamic>> _callHttp(
    Uri endpoint,
    Map<String, dynamic> payload, {
    bool isLocalEmulator = false,
  }) async {
    final client = _httpClient ?? http.Client();
    try {
      for (var attempt = 0; ; attempt++) {
        if (attempt > 0) await Future<void>.delayed(_retryDelay);

        final idToken = await _idToken(attempt > 0);
        if (idToken == null || idToken.isEmpty) {
          throw const CloudFunctionException(
            'Please sign in again before continuing.',
            code: 'unauthenticated',
          );
        }

        final http.Response response;
        try {
          response = await client
              .post(
                endpoint,
                headers: {
                  'Authorization': 'Bearer $idToken',
                  'Content-Type': 'application/json; charset=utf-8',
                },
                body: jsonEncode({'data': payload}),
              )
              .timeout(_callTimeout);
        } on TimeoutException {
          if (attempt == 0) continue;
          throw _unreachable(isLocalEmulator, code: 'deadline-exceeded');
        } on http.ClientException {
          if (attempt == 0) continue;
          throw _unreachable(isLocalEmulator, code: 'unavailable');
        }

        final Map<String, dynamic> decoded;
        try {
          decoded = response.body.isEmpty
              ? <String, dynamic>{}
              : Map<String, dynamic>.from(
                  jsonDecode(response.body) as Map<dynamic, dynamic>,
                );
        } on FormatException {
          throw const CloudFunctionException(
            'The server returned an invalid response. Please try again.',
          );
        }

        final error = decoded['error'];
        if (response.statusCode < 200 ||
            response.statusCode >= 300 ||
            error != null) {
          final status = error is Map ? error['status'] as String? : null;
          final code = status != null
              ? status.toLowerCase().replaceAll('_', '-')
              : (response.statusCode == 401 ? 'unauthenticated' : 'internal');
          if (attempt == 0 && _isRetryable(code)) continue;
          throw _friendlyError(
            code,
            error is Map ? error['message'] as String? : null,
          );
        }

        final result = decoded['result'] ?? decoded['data'];
        if (result == null) return <String, dynamic>{};
        if (result is! Map) {
          throw const CloudFunctionException(
            'The server returned an invalid response. Please try again.',
          );
        }
        return Map<String, dynamic>.from(result);
      }
    } finally {
      if (_httpClient == null) client.close();
    }
  }

  static bool _isRetryable(String code) => switch (code) {
    'unavailable' || 'deadline-exceeded' || 'unauthenticated' => true,
    _ => false,
  };

  static CloudFunctionException _unreachable(
    bool isLocalEmulator, {
    required String code,
  }) {
    return CloudFunctionException(
      isLocalEmulator
          ? 'The local server cannot be reached. Keep the phone connected '
                'by USB and start the app with run_hot_reload.ps1.'
          : 'Hungry Spot could not be reached. Check your connection and '
                'retry.',
      code: code,
    );
  }

  static CloudFunctionException _friendlyError(String code, String? message) {
    return switch (code) {
      'unauthenticated' => const CloudFunctionException(
        'Your sign-in session expired. Please sign in again and retry.',
        code: 'unauthenticated',
      ),
      'unavailable' || 'deadline-exceeded' => CloudFunctionException(
        'Hungry Spot could not be reached. Check your connection and retry.',
        code: code,
      ),
      'internal' => const CloudFunctionException(
        'Something went wrong on our side. Please try again.',
        code: 'internal',
      ),
      _ => CloudFunctionException(
        message ?? 'Something went wrong. Please try again.',
        code: code,
      ),
    };
  }
}
