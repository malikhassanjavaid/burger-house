import 'dart:convert';

import 'package:flutter_application_1/core/services/cloud_functions_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  CloudFunctionsClient clientFor(
    Future<http.Response> Function(http.Request request) handler, {
    List<bool>? tokenRefreshes,
  }) {
    return CloudFunctionsClient(
      httpClient: MockClient(handler),
      apiBaseUrl: 'https://hungry-spot.example.app/',
      idToken: (forceRefresh) async {
        tokenRefreshes?.add(forceRefresh);
        return forceRefresh ? 'fresh-token' : 'cached-token';
      },
    );
  }

  test(
    'posts callable-style JSON to the Vercel API with the ID token',
    () async {
      late http.Request sent;
      final client = clientFor((request) async {
        sent = request;
        return http.Response(
          jsonEncode({
            'result': {'totalCents': 936},
          }),
          200,
        );
      });

      final result = await client.call('quoteOrder', {'cart': 'x'});

      expect(result, {'totalCents': 936});
      expect(
        sent.url.toString(),
        'https://hungry-spot.example.app/api/quoteOrder',
      );
      expect(sent.method, 'POST');
      expect(sent.headers['Authorization'], 'Bearer cached-token');
      expect(jsonDecode(sent.body), {
        'data': {'cart': 'x'},
      });
    },
  );

  test('server errors keep their code and customer message', () async {
    final client = clientFor(
      (_) async => http.Response(
        jsonEncode({
          'error': {
            'status': 'FAILED_PRECONDITION',
            'message': 'That coupon is only valid on your first order.',
          },
        }),
        400,
      ),
    );

    expect(
      () => client.call('quoteOrder', {}),
      throwsA(
        isA<CloudFunctionException>()
            .having((e) => e.code, 'code', 'failed-precondition')
            .having(
              (e) => e.message,
              'message',
              'That coupon is only valid on your first order.',
            ),
      ),
    );
  });

  test('an expired token is refreshed and the call retried once', () async {
    final refreshes = <bool>[];
    var calls = 0;
    final client = clientFor((request) async {
      calls++;
      if (request.headers['Authorization'] == 'Bearer cached-token') {
        return http.Response(
          jsonEncode({
            'error': {'status': 'UNAUTHENTICATED', 'message': 'expired'},
          }),
          401,
        );
      }
      return http.Response(jsonEncode({'result': {}}), 200);
    }, tokenRefreshes: refreshes);

    await client.call('placeOrder', {});

    expect(calls, 2);
    expect(refreshes, [false, true]);
  });

  test('internal errors never show server details to customers', () async {
    final client = clientFor(
      (_) async => http.Response(
        jsonEncode({
          'error': {'status': 'INTERNAL', 'message': 'stack trace here'},
        }),
        500,
      ),
    );

    expect(
      () => client.call('placeOrder', {}),
      throwsA(
        isA<CloudFunctionException>().having(
          (e) => e.message,
          'message',
          'Something went wrong on our side. Please try again.',
        ),
      ),
    );
  });
}
