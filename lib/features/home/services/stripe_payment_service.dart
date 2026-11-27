import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

import '../../../core/services/cloud_functions_client.dart';
import 'order_service.dart';

class StripePaymentResult {
  const StripePaymentResult({
    required this.paymentIntentId,
    required this.amountCents,
  });

  final String paymentIntentId;
  final int amountCents;
}

class StripePaymentException implements Exception {
  const StripePaymentException(this.message, {this.cancelled = false});

  final String message;
  final bool cancelled;

  @override
  String toString() => message;
}

/// A Stripe payment session created by the server for a priced cart.
class _PaymentSession {
  const _PaymentSession({
    required this.clientSecret,
    required this.paymentIntentId,
    required this.amountCents,
  });

  final String clientSecret;
  final String paymentIntentId;
  final int amountCents;
}

/// Runs Stripe payments while keeping the secret key and all pricing on the
/// trusted Firebase Functions backend.
///
/// The app sends the cart (items, options, coupon) and the server decides the
/// amount, so a modified app cannot change what is charged.
class StripePaymentService {
  StripePaymentService({CloudFunctionsClient? functions})
    : _functions = functions ?? CloudFunctionsClient();

  final CloudFunctionsClient _functions;

  static bool get isConfigured {
    try {
      return Stripe.publishableKey.trim().startsWith('pk_test_');
    } catch (_) {
      return false;
    }
  }

  Future<_PaymentSession> _startSession(
    OrderCart cart,
    int? expectedAmountCents,
  ) async {
    if (!isConfigured) {
      throw const StripePaymentException(
        'Stripe test mode is not configured on this device yet.',
      );
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const StripePaymentException('Please sign in again before paying.');
    }

    final nonce = Random.secure().nextInt(1 << 32).toRadixString(16);
    final idempotencyKey =
        '${user.uid}-${DateTime.now().microsecondsSinceEpoch}-$nonce';

    final data = await _functions.call('createPaymentIntent', {
      'cart': cart.toPayload(),
      'idempotencyKey': idempotencyKey,
    });
    final clientSecret = data['paymentIntentClientSecret'] as String?;
    final paymentIntentId = data['paymentIntentId'] as String?;
    final amountCents = (data['amountCents'] as num?)?.toInt();
    if (clientSecret == null ||
        paymentIntentId == null ||
        amountCents == null) {
      throw const StripePaymentException(
        'Stripe did not return a valid payment session.',
      );
    }
    if (expectedAmountCents != null && amountCents != expectedAmountCents) {
      // Never charge an amount the customer has not seen.
      throw const StripePaymentException(
        'Prices have changed. Please go back and review your order total.',
      );
    }
    return _PaymentSession(
      clientSecret: clientSecret,
      paymentIntentId: paymentIntentId,
      amountCents: amountCents,
    );
  }

  Future<StripePaymentResult> _verify(_PaymentSession session) async {
    final verificationData = await _functions.call('verifyPaymentIntent', {
      'paymentIntentId': session.paymentIntentId,
    });
    if (verificationData['status'] != 'succeeded') {
      throw const StripePaymentException(
        'The card payment could not be verified.',
      );
    }
    return StripePaymentResult(
      paymentIntentId: session.paymentIntentId,
      amountCents: session.amountCents,
    );
  }

  StripePaymentException _stripeError(StripeException error) {
    if (error.error.code == FailureCode.Canceled) {
      return const StripePaymentException(
        'Payment was cancelled.',
        cancelled: true,
      );
    }
    return StripePaymentException(
      error.error.localizedMessage ?? 'Stripe could not process the card.',
    );
  }

  /// Pays with Stripe's native PaymentSheet.
  Future<StripePaymentResult> pay({
    required OrderCart cart,
    int? expectedAmountCents,
  }) async {
    try {
      final session = await _startSession(cart, expectedAmountCents);
      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          paymentIntentClientSecret: session.clientSecret,
          merchantDisplayName: 'Hungry Spot',
          primaryButtonLabel:
              'Pay USD ${(session.amountCents / 100).toStringAsFixed(2)}',
          style: ThemeMode.light,
          appearance: const PaymentSheetAppearance(
            colors: PaymentSheetAppearanceColors(
              primary: Color(0xFFF23845),
              background: Colors.white,
              componentBackground: Color(0xFFFFF8F8),
              componentBorder: Color(0xFFF6D9DD),
              componentDivider: Color(0xFFF0E5E7),
              componentText: Color(0xFF15161C),
              primaryText: Color(0xFF15161C),
              secondaryText: Color(0xFF858C98),
              placeholderText: Color(0xFFA0A5AE),
              icon: Color(0xFFF23845),
              error: Color(0xFFC92531),
            ),
            shapes: PaymentSheetShape(borderRadius: 16, borderWidth: 1),
          ),
        ),
      );
      await Stripe.instance.presentPaymentSheet();
      return await _verify(session);
    } on StripeException catch (error) {
      throw _stripeError(error);
    } on CloudFunctionException catch (error) {
      throw StripePaymentException(error.message);
    }
  }

  /// Confirms a card collected by Stripe's PCI-compliant CardFormField.
  ///
  /// Only the cardholder name is supplied by the app. The card number, expiry,
  /// and CVC remain inside Stripe's native SDK and are never available to this
  /// service or written to Firestore.
  Future<StripePaymentResult> payWithCard({
    required OrderCart cart,
    required String cardholderName,
    int? expectedAmountCents,
  }) async {
    try {
      final session = await _startSession(cart, expectedAmountCents);
      await Stripe.instance.confirmPayment(
        paymentIntentClientSecret: session.clientSecret,
        data: PaymentMethodParams.card(
          paymentMethodData: PaymentMethodData(
            billingDetails: BillingDetails(name: cardholderName.trim()),
          ),
        ),
      );
      return await _verify(session);
    } on StripeException catch (error) {
      throw _stripeError(error);
    } on CloudFunctionException catch (error) {
      throw StripePaymentException(error.message);
    }
  }
}
