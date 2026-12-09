import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/services/cloud_functions_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/app_bottom_action_bar.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_primary_button.dart';
import '../../../core/widgets/international_phone_input.dart';
import '../../location/models/delivery_location.dart';
import '../../location/screens/location_setup_screen.dart';
import '../models/cart_item.dart';
import '../models/fulfillment_method.dart';
import '../services/order_service.dart';
import '../services/stripe_payment_service.dart';
import 'order_confirmation_screen.dart';
import 'stripe_card_payment_screen.dart';

enum PaymentMethod { cashOnDelivery, card }

const _checkoutBg = Colors.white;
const _checkoutRed = Color(0xFFF23845);
const _checkoutInk = Color(0xFF15161C);
const _checkoutMuted = Color(0xFF858C98);
const _softBorder = Color(0xFFE5E7EB);
const _locationAccent = _checkoutRed;
const _locationTint = Color(0xFFFFF0F2);

typedef CheckoutProfileLoader = Future<Map<String, dynamic>?> Function();

extension on PaymentMethod {
  String valueFor(FulfillmentMethod fulfillmentMethod) {
    return switch (this) {
      PaymentMethod.cashOnDelivery =>
        fulfillmentMethod.isPickup ? 'cash_at_pickup' : 'cash_on_delivery',
      PaymentMethod.card => 'card_payment',
    };
  }
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.items,
    required this.initialAddress,
    this.initialLocation,
    required this.deliveryFee,
    required this.onOrderPlaced,
    this.fulfillmentMethod = FulfillmentMethod.delivery,
    this.initialDeliveryNotes = '',
    this.serviceFee = 0,
    this.discount = 0,
    this.couponCode,
    this.initialPhoneNumber = '',
    this.profileLoader,
    this.orderService,
  });

  final List<CartItem> items;
  final String initialAddress;
  final DeliveryLocation? initialLocation;
  final double deliveryFee;
  final VoidCallback onOrderPlaced;
  final FulfillmentMethod fulfillmentMethod;
  final String initialDeliveryNotes;
  final double serviceFee;
  final double discount;
  final String? couponCode;
  final String initialPhoneNumber;
  final CheckoutProfileLoader? profileLoader;

  /// Prices and places the order on the server. Injected in tests.
  final OrderService? orderService;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  late final OrderService _orderService = widget.orderService ?? OrderService();

  PaymentMethod? _paymentMethod;
  StripePaymentResult? _completedCardPayment;
  DeliveryLocation? _deliveryLocation;
  bool _isPlacingOrder = false;
  bool _isLoadingProfile = true;
  bool _savePhoneToAccount = true;

  /// The server-calculated price. Until it loads, the cart estimate is shown.
  OrderQuote? _quote;

  /// One id per checkout so a retried cash order is only created once.
  final String _orderRequestId = _newOrderRequestId();

  static String _newOrderRequestId() {
    final random = Random.secure();
    return List.generate(
      24,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
  }

  OrderCart get _cart => OrderCart(
    items: widget.items,
    fulfillmentMethod: widget.fulfillmentMethod,
    couponCode: widget.couponCode,
  );

  double get _estimatedTotal =>
      widget.items.fold<double>(0, (total, item) => total + item.totalPrice) +
      widget.deliveryFee +
      widget.serviceFee -
      widget.discount;
  double get _total => _quote?.total ?? _estimatedTotal;

  @override
  void initState() {
    super.initState();
    if (widget.fulfillmentMethod.isPickup) {
      _paymentMethod = PaymentMethod.card;
    }
    final user = FirebaseAuth.instance.currentUser;
    _nameController.text = user?.displayName ?? '';
    _phoneController.text = widget.initialPhoneNumber;
    _addressController.text = widget.initialAddress;
    _deliveryLocation = widget.initialLocation;
    _loadProfileDetails();
    _loadQuote();
  }

  Future<void> _loadQuote() async {
    try {
      final quote = await _orderService.quote(_cart);
      if (!mounted) return;
      setState(() => _quote = quote);
      if (widget.couponCode != null &&
          quote.couponStatus != CouponStatus.applied) {
        AppNotification.show(
          context,
          message: switch (quote.couponStatus) {
            CouponStatus.notEligible =>
              'Coupon ${widget.couponCode} is only valid on your first order.',
            CouponStatus.notApplicable =>
              'Coupon ${widget.couponCode} is for delivery orders only.',
            _ => 'Coupon ${widget.couponCode} is no longer valid.',
          },
          tone: AppNotificationTone.error,
        );
      }
    } catch (_) {
      // Keep showing the cart estimate. The server still prices the order
      // when it is placed, and card payments show the server amount.
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _loadProfileDetails() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null && widget.profileLoader == null) {
      if (mounted) setState(() => _isLoadingProfile = false);
      return;
    }

    try {
      final data = widget.profileLoader != null
          ? await widget.profileLoader!()
          : (await FirebaseFirestore.instance
                    .collection('users')
                    .doc(user!.uid)
                    .get())
                .data();
      if (data != null) {
        final savedName = (data['name'] as String?)?.trim() ?? '';
        final savedPhone = (data['phone'] as String?)?.trim() ?? '';
        if (savedName.isNotEmpty) _nameController.text = savedName;
        if (savedPhone.isNotEmpty) _phoneController.text = savedPhone;
        // Preselect the method used last time so regulars can just tap
        // Place order. Pickup is always paid by card.
        if (_paymentMethod == null && !widget.fulfillmentMethod.isPickup) {
          _paymentMethod = switch (data['lastPaymentMethod']) {
            'card' => PaymentMethod.card,
            'cash' => PaymentMethod.cashOnDelivery,
            _ => null,
          };
        }
      }
    } catch (_) {
      // Authentication values remain available when the cached profile cannot
      // be loaded. Order placement will still surface any real Firebase error.
    } finally {
      if (mounted) setState(() => _isLoadingProfile = false);
    }
  }

  Future<void> _editDeliveryLocation() async {
    if (widget.fulfillmentMethod.isPickup) return;
    FocusScope.of(context).unfocus();
    final updatedLocation = await Navigator.of(context).push<DeliveryLocation>(
      MaterialPageRoute(
        builder: (_) => LocationSetupScreen(initialLocation: _deliveryLocation),
      ),
    );
    if (updatedLocation == null || !mounted) return;
    setState(() {
      _deliveryLocation = updatedLocation;
      _addressController.text = updatedLocation.formattedAddress;
    });
  }

  Future<void> _showPickupLocations() async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pickup location',
                style: TextStyle(
                  color: AppColors.dark,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Choose where you want to collect your order.',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 22),
              const Row(
                children: [
                  _CheckoutLocationPin(
                    icon: Icons.restaurant_rounded,
                    size: 58,
                  ),
                  SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          HungrySpotPickup.storeName,
                          style: TextStyle(
                            color: AppColors.dark,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          HungrySpotPickup.menuHours,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.red,
                    size: 23,
                  ),
                ],
              ),
              const SizedBox(height: 15),
              const Text(
                'More Hungry Spot pickup locations are coming soon.',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              AppPrimaryButton(
                label: 'USE THIS LOCATION',
                onPressed: () => Navigator.of(sheetContext).pop(),
                height: 50,
                borderRadius: 15,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveContactDetails() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final name = _receiverName;
    final phone = _phoneController.text.trim();
    final profileUpdate = <String, dynamic>{
      'name': name,
      'profileUpdatedAt': FieldValue.serverTimestamp(),
    };
    if (_savePhoneToAccount) profileUpdate['phone'] = phone;
    final method = _paymentMethod;
    if (method != null) {
      profileUpdate['lastPaymentMethod'] = method == PaymentMethod.card
          ? 'card'
          : 'cash';
    }
    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .set(profileUpdate, SetOptions(merge: true));
    if (user.displayName != name) await user.updateDisplayName(name);
  }

  String get _receiverName {
    final savedName = _nameController.text.trim();
    if (savedName.isNotEmpty) return savedName;
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    final emailName = email.split('@').first.trim();
    return emailName.isEmpty ? 'Customer' : emailName;
  }

  Future<void> _placeOrder() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate() || _isPlacingOrder) return;

    if (_paymentMethod == PaymentMethod.card && _completedCardPayment == null) {
      final payment = await Navigator.of(context).push<StripePaymentResult>(
        MaterialPageRoute(
          builder: (_) => StripeCardPaymentScreen(
            amount: _total,
            cart: _cart,
            expectedAmountCents: _quote?.totalCents,
          ),
        ),
      );
      if (payment == null || !mounted) return;
      setState(() => _completedCardPayment = payment);
    }

    setState(() => _isPlacingOrder = true);
    try {
      await _saveContactDetails();
    } catch (_) {
      // Saving the profile is a convenience; it must not block the order.
    }
    if (!mounted) return;

    final isCard = _paymentMethod == PaymentMethod.card;
    try {
      final order = await _orderService.placeOrder(
        PlaceOrderRequest(
          cart: _cart,
          receiverName: _receiverName,
          phone: _phoneController.text.trim(),
          deliveryAddress: widget.fulfillmentMethod.isPickup
              ? '${HungrySpotPickup.storeName}, ${HungrySpotPickup.address}'
              : _addressController.text.trim(),
          paymentMethod: _paymentMethod!.valueFor(widget.fulfillmentMethod),
          paymentIntentId: _completedCardPayment?.paymentIntentId,
          expectedTotalCents: isCard ? null : _quote?.totalCents,
          requestId: isCard ? null : _orderRequestId,
        ),
      );

      if (!mounted) return;
      setState(() => _isPlacingOrder = false);
      widget.onOrderPlaced();
      await Navigator.of(context).pushAndRemoveUntil<void>(
        MaterialPageRoute(
          builder: (_) => OrderConfirmationScreen(order: order),
        ),
        (route) => route.isFirst,
      );
    } on CloudFunctionException catch (error) {
      if (!mounted) return;
      setState(() => _isPlacingOrder = false);
      if (error.code == 'aborted') _loadQuote();
      _showOrderError(error.message, cardPaid: _completedCardPayment != null);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isPlacingOrder = false);
      _showOrderError(
        'The order could not be placed. Please try again.',
        cardPaid: _completedCardPayment != null,
      );
    }
  }

  void _showOrderError(String message, {required bool cardPaid}) {
    AppNotification.show(
      context,
      // A paid card order can be retried safely: the server uses the payment
      // id as the order id, so the customer is never charged twice.
      message: cardPaid
          ? 'Your payment went through, but the order could not be '
                'confirmed yet. Tap the button again to retry.'
          : message,
      tone: AppNotificationTone.error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPickup = widget.fulfillmentMethod.isPickup;
    final itemCount = widget.items.fold<int>(
      0,
      (total, item) => total + item.quantity,
    );

    return Scaffold(
      backgroundColor: _checkoutBg,
      body: AppLoadingOverlay(
        loading: _isPlacingOrder,
        semanticsLabel: isPickup ? 'Confirming pickup' : 'Placing order',
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              _CheckoutHeader(onBack: () => Navigator.pop(context)),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
                  children: [
                    const _CheckoutHeroBanner(),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _CheckoutLocationSection(
                        fulfillmentMethod: widget.fulfillmentMethod,
                        location: _deliveryLocation,
                        addressController: _addressController,
                        onEdit: isPickup
                            ? _showPickupLocations
                            : _editDeliveryLocation,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _ContactDetailsSection(
                        phoneController: _phoneController,
                        loading: _isLoadingProfile,
                        saveToAccount: _savePhoneToAccount,
                        onSavePreferenceChanged: (value) =>
                            setState(() => _savePhoneToAccount = value),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _PaymentMethodSelector(
                        fulfillmentMethod: widget.fulfillmentMethod,
                        value: _paymentMethod,
                        onChanged: (method) => setState(() {
                          if (_paymentMethod != method) {
                            _completedCardPayment = null;
                          }
                          _paymentMethod = method;
                        }),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _OrderSummaryCard(
                        items: widget.items,
                        quote: _quote,
                        isPickup: isPickup,
                        estimatedDeliveryFee: widget.deliveryFee,
                        estimatedServiceFee: widget.serviceFee,
                        estimatedDiscount: widget.discount,
                        couponCode: widget.couponCode,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
              _PlaceOrderBar(
                itemCount: itemCount,
                total: _total,
                loading: _isPlacingOrder,
                isPickup: isPickup,
                onPlaceOrder: _placeOrder,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckoutHeader extends StatelessWidget {
  const _CheckoutHeader({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 7),
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              AppBackButton(onPressed: onBack, tooltip: 'Back to cart'),
              const SizedBox(width: 16),
              Text(
                'Checkout',
                style: AppTypography.pageHeader.copyWith(
                  color: _checkoutInk,
                  letterSpacing: -.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckoutHeroBanner extends StatelessWidget {
  const _CheckoutHeroBanner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Semantics(
        image: true,
        label: 'Almost there. Review your details and place your order.',
        child: AspectRatio(
          key: const ValueKey('checkout-hero-banner'),
          aspectRatio: 16 / 9,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x18304A5C),
                  blurRadius: 18,
                  offset: Offset(0, 7),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              'assets/images/checkout_banner_full_hd.png',
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              alignment: Alignment.center,
              filterQuality: FilterQuality.high,
              cacheWidth: (760 * MediaQuery.devicePixelRatioOf(context))
                  .round(),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckoutLocationSection extends StatelessWidget {
  const _CheckoutLocationSection({
    required this.fulfillmentMethod,
    required this.location,
    required this.addressController,
    required this.onEdit,
  });

  final FulfillmentMethod fulfillmentMethod;
  final DeliveryLocation? location;
  final TextEditingController addressController;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    if (fulfillmentMethod.isPickup) {
      return _CheckoutLocationRow(
        key: const ValueKey('checkout-pickup-location'),
        eyebrow: 'PICKUP FROM',
        title: HungrySpotPickup.storeName,
        subtitle: HungrySpotPickup.address,
        icon: Icons.storefront_rounded,
        semanticsLabel: 'Change pickup location',
        onChangeLocation: onEdit,
      );
    }

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: addressController,
      builder: (context, value, _) {
        final address = value.text.trim();
        final label = location?.label.trim();
        return _CheckoutLocationRow(
          key: const ValueKey('checkout-delivery-location'),
          eyebrow: 'DELIVER TO',
          title: label == null || label.isEmpty ? 'Home' : label,
          subtitle: address.isEmpty
              ? 'Tap to add your delivery location'
              : address,
          icon: Icons.home_rounded,
          semanticsLabel: 'Change delivery location',
          onChangeLocation: onEdit,
        );
      },
    );
  }
}

class _CheckoutLocationRow extends StatelessWidget {
  const _CheckoutLocationRow({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.semanticsLabel,
    required this.onChangeLocation,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final IconData icon;
  final String semanticsLabel;
  final VoidCallback? onChangeLocation;

  @override
  Widget build(BuildContext context) {
    final actionLabel = eyebrow == 'DELIVER TO'
        ? 'Change address'
        : 'Change location';
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        elevation: 5,
        shadowColor: const Color(0x1F304A5C),
        child: InkWell(
          onTap: onChangeLocation,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            constraints: const BoxConstraints(minHeight: 102),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                _CheckoutIconTile(
                  icon: icon,
                  accentColor: _locationAccent,
                  backgroundColor: _locationTint,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        eyebrow,
                        style: const TextStyle(
                          color: _locationAccent,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .35,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _checkoutInk,
                          fontSize: 14,
                          height: 1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _checkoutMuted,
                          fontSize: 10,
                          height: 1.2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 5),
                      _CheckoutActionPill(
                        label: actionLabel,
                        icon: Icons.location_on_outlined,
                        accentColor: _locationAccent,
                        backgroundColor: _locationTint,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: _checkoutInk,
                  size: 17,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckoutIconTile extends StatelessWidget {
  const _CheckoutIconTile({
    required this.icon,
    this.child,
    this.accentColor = _checkoutRed,
    this.backgroundColor = const Color(0xFFFFF0F2),
  });

  final IconData icon;
  final Widget? child;
  final Color accentColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child ?? Icon(icon, color: accentColor, size: 25),
    );
  }
}

class _CheckoutActionPill extends StatelessWidget {
  const _CheckoutActionPill({
    required this.label,
    required this.icon,
    this.accentColor = _checkoutRed,
    this.backgroundColor = const Color(0xFFFFF0F2),
  });

  final String label;
  final IconData icon;
  final Color accentColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: accentColor, size: 13),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: accentColor,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckoutLocationPin extends StatelessWidget {
  const _CheckoutLocationPin({required this.icon, required this.size});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final circleSize = size * .76;
    final pointSize = size * .31;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            top: size * .48,
            child: Transform.rotate(
              angle: .785398,
              child: Container(
                width: pointSize,
                height: pointSize,
                decoration: BoxDecoration(
                  color: AppColors.red,
                  borderRadius: BorderRadius.circular(size * .035),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1F000000),
                      blurRadius: 4,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 1,
            child: Container(
              width: circleSize,
              height: circleSize,
              decoration: const BoxDecoration(
                color: AppColors.red,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Container(
                  width: circleSize * .55,
                  height: circleSize * .55,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: AppColors.red,
                    size: circleSize * .34,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactDetailsSection extends StatelessWidget {
  const _ContactDetailsSection({
    required this.phoneController,
    required this.loading,
    required this.saveToAccount,
    required this.onSavePreferenceChanged,
  });

  final TextEditingController phoneController;
  final bool loading;
  final bool saveToAccount;
  final ValueChanged<bool> onSavePreferenceChanged;

  @override
  Widget build(BuildContext context) {
    return _PhoneNumberSelector(
      key: ValueKey(phoneController.text),
      controller: phoneController,
      loading: loading,
      saveToAccount: saveToAccount,
      onSavePreferenceChanged: onSavePreferenceChanged,
    );
  }
}

class _PhoneEntryResult {
  const _PhoneEntryResult({required this.number, required this.saveToAccount});

  final String number;
  final bool saveToAccount;
}

class _PhoneNumberSelector extends StatelessWidget {
  const _PhoneNumberSelector({
    super.key,
    required this.controller,
    required this.loading,
    required this.saveToAccount,
    required this.onSavePreferenceChanged,
  });

  final TextEditingController controller;
  final bool loading;
  final bool saveToAccount;
  final ValueChanged<bool> onSavePreferenceChanged;

  Future<_PhoneEntryResult?> _showPhoneSheet(BuildContext context) async {
    var phoneNumber = controller.text.trim();
    String? errorText;
    var shouldSave = saveToAccount;

    return showModalBottomSheet<_PhoneEntryResult>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x66000000),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          void save() {
            if (validateInternationalPhoneNumber(phoneNumber) != null) {
              setSheetState(() => errorText = 'Enter a valid phone number');
              return;
            }
            Navigator.of(sheetContext).pop(
              _PhoneEntryResult(number: phoneNumber, saveToAccount: shouldSave),
            );
          }

          return AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Center(child: _CheckoutSheetHandle()),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Phone number',
                                  style: TextStyle(
                                    color: AppColors.dark,
                                    fontSize: 19,
                                    height: 1,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.3,
                                  ),
                                ),
                                SizedBox(height: 5),
                                Text(
                                  'Add a number so the rider can contact you.',
                                  style: TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 10,
                                    height: 1.3,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _CheckoutSheetCloseButton(
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            accentColor: _checkoutRed,
                            backgroundColor: _locationTint,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '* ',
                              style: TextStyle(color: _checkoutRed),
                            ),
                            TextSpan(text: 'Country and phone number'),
                          ],
                        ),
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      InternationalPhoneInput(
                        value: phoneNumber,
                        onChanged: (value) {
                          phoneNumber = value;
                          if (errorText != null) {
                            setSheetState(() => errorText = null);
                          }
                        },
                        countrySelectorKey: const ValueKey(
                          'checkout-phone-country-selector',
                        ),
                        phoneFieldKey: const ValueKey(
                          'checkout-phone-number-input',
                        ),
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => save(),
                        errorText: errorText,
                        countryWidth: 108,
                        countryHeight: 46,
                        countryBackgroundColor: _locationTint,
                        countryBorderColor: const Color(0xFFCFE4FA),
                        countryAccentColor: _checkoutRed,
                        textStyle: const TextStyle(
                          fontFamily: AppTypography.fontFamily,
                          color: AppColors.dark,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .25,
                        ),
                        fieldDecoration: InputDecoration(
                          hintText: 'Phone number',
                          hintStyle: const TextStyle(
                            color: Color(0xFFADB1B8),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          errorStyle: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                          filled: true,
                          fillColor: _locationTint,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 13,
                          ),
                          border: _phoneFieldBorder(_softBorder),
                          enabledBorder: _phoneFieldBorder(_softBorder),
                          focusedBorder: _phoneFieldBorder(
                            _checkoutRed,
                            width: 1.4,
                          ),
                          errorBorder: _phoneFieldBorder(AppColors.red),
                          focusedErrorBorder: _phoneFieldBorder(
                            AppColors.red,
                            width: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Material(
                        color: _locationTint,
                        borderRadius: BorderRadius.circular(13),
                        child: InkWell(
                          onTap: () =>
                              setSheetState(() => shouldSave = !shouldSave),
                          borderRadius: BorderRadius.circular(13),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
                            child: Row(
                              children: [
                                Transform.scale(
                                  scale: .86,
                                  child: Checkbox(
                                    value: shouldSave,
                                    onChanged: (value) => setSheetState(
                                      () => shouldSave = value ?? false,
                                    ),
                                    activeColor: _checkoutRed,
                                    checkColor: Colors.white,
                                    side: const BorderSide(
                                      color: Color(0xFFADB1B8),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                                const Expanded(
                                  child: Text(
                                    'Save this number to my account',
                                    style: TextStyle(
                                      color: AppColors.dark,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      AppPrimaryButton(
                        label: 'SAVE NUMBER',
                        onPressed: save,
                        height: 46,
                        borderRadius: 14,
                        backgroundColor: _checkoutRed,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static OutlineInputBorder _phoneFieldBorder(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FormField<String>(
      initialValue: controller.text,
      validator: validateInternationalPhoneNumber,
      builder: (field) {
        final hasNumber = field.value?.isNotEmpty == true;
        final showError = field.hasError;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              elevation: 5,
              shadowColor: const Color(0x1F304A5C),
              child: InkWell(
                onTap: loading
                    ? null
                    : () async {
                        final result = await _showPhoneSheet(context);
                        if (result == null) return;
                        controller.text = result.number;
                        field.didChange(result.number);
                        field.validate();
                        onSavePreferenceChanged(result.saveToAccount);
                      },
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 92),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: showError
                        ? Border.all(color: _checkoutRed, width: 1.1)
                        : null,
                  ),
                  child: Row(
                    children: [
                      _CheckoutIconTile(
                        icon: Icons.phone_android_rounded,
                        accentColor: _checkoutRed,
                        backgroundColor: _locationTint,
                        child: loading
                            ? const AppLoader(
                                size: 21,
                                strokeWidth: 2.3,
                                color: _checkoutRed,
                              )
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Contact phone number',
                              style: TextStyle(
                                color: _checkoutInk,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              hasNumber
                                  ? field.value!
                                  : 'Add a phone number for rider to contact you',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _checkoutMuted,
                                fontSize: 10,
                                height: 1.2,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 5),
                            _CheckoutActionPill(
                              label: hasNumber
                                  ? 'Change phone number'
                                  : 'Add phone number',
                              icon: hasNumber
                                  ? Icons.edit_outlined
                                  : Icons.add_rounded,
                              accentColor: _checkoutRed,
                              backgroundColor: _locationTint,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        showError
                            ? Icons.report_rounded
                            : Icons.arrow_forward_ios_rounded,
                        color: showError ? _checkoutRed : _checkoutInk,
                        size: showError ? 19 : 17,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (field.errorText != null) ...[
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  field.errorText!,
                  style: const TextStyle(
                    color: _checkoutRed,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CheckoutSheetHandle extends StatelessWidget {
  const _CheckoutSheetHandle();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 4,
      decoration: BoxDecoration(
        color: const Color(0xFFD8DBE0),
        borderRadius: BorderRadius.circular(20),
      ),
    );
  }
}

class _CheckoutSheetCloseButton extends StatelessWidget {
  const _CheckoutSheetCloseButton({
    required this.onPressed,
    this.accentColor = _checkoutRed,
    this.backgroundColor = const Color(0xFFFFF0F2),
  });

  final VoidCallback onPressed;
  final Color accentColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      child: Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(11),
          child: SizedBox.square(
            dimension: 34,
            child: Icon(Icons.close_rounded, color: accentColor, size: 19),
          ),
        ),
      ),
    );
  }
}

class _PaymentMethodSelector extends StatelessWidget {
  const _PaymentMethodSelector({
    required this.fulfillmentMethod,
    required this.value,
    required this.onChanged,
  });

  final FulfillmentMethod fulfillmentMethod;
  final PaymentMethod? value;
  final ValueChanged<PaymentMethod?> onChanged;

  String _labelFor(PaymentMethod method) {
    return switch (method) {
      PaymentMethod.cashOnDelivery =>
        fulfillmentMethod.isPickup ? 'Cash at pickup' : 'Cash on delivery',
      PaymentMethod.card => 'Card payment',
    };
  }

  String _subtitleFor(PaymentMethod method) {
    return switch (method) {
      PaymentMethod.cashOnDelivery =>
        fulfillmentMethod.isPickup
            ? 'Pay when you collect your order'
            : 'Pay the rider when your order arrives',
      PaymentMethod.card => 'Pay securely using your bank card',
    };
  }

  Future<PaymentMethod?> _showOptions(
    BuildContext context,
    PaymentMethod? current,
  ) {
    return showModalBottomSheet<PaymentMethod>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x66000000),
      useSafeArea: true,
      builder: (sheetContext) => DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(child: _CheckoutSheetHandle()),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Payment method',
                            style: TextStyle(
                              color: AppColors.dark,
                              fontSize: 19,
                              height: 1,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.3,
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            'Choose how you would like to pay.',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _CheckoutSheetCloseButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      accentColor: _checkoutRed,
                      backgroundColor: _locationTint,
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                ...(fulfillmentMethod.isPickup
                        ? const [PaymentMethod.card]
                        : PaymentMethod.values)
                    .map(
                      (method) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _PaymentMethodSheetOption(
                          method: method,
                          title: _labelFor(method),
                          subtitle: _subtitleFor(method),
                          selected: current == method,
                          onTap: () => Navigator.of(sheetContext).pop(method),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FormField<PaymentMethod>(
      key: ValueKey(
        'payment-method-${fulfillmentMethod.firestoreValue}-${value?.name}',
      ),
      initialValue: value,
      validator: (method) =>
          method == null ? 'Please select a payment method' : null,
      builder: (field) {
        final selectedMethod = field.value;
        final hasError = field.hasError;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              elevation: 5,
              shadowColor: const Color(0x1F304A5C),
              child: InkWell(
                onTap: () async {
                  final selected = await _showOptions(context, selectedMethod);
                  if (selected == null) return;
                  field.didChange(selected);
                  onChanged(selected);
                },
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 92),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: hasError
                        ? Border.all(color: _checkoutRed, width: 1.1)
                        : null,
                  ),
                  child: Row(
                    children: [
                      _CheckoutIconTile(
                        icon: Icons.account_balance_wallet_outlined,
                        accentColor: _checkoutRed,
                        backgroundColor: _locationTint,
                        child: selectedMethod == null
                            ? null
                            : _PaymentMethodIcon(
                                method: selectedMethod,
                                compact: true,
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Payment method',
                              style: TextStyle(
                                color: _checkoutInk,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              selectedMethod == null
                                  ? 'Select your preferred payment method'
                                  : _labelFor(selectedMethod),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _checkoutMuted,
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 5),
                            _CheckoutActionPill(
                              label: selectedMethod == null
                                  ? 'Select payment method'
                                  : 'Change payment method',
                              icon: selectedMethod == null
                                  ? Icons.add_rounded
                                  : Icons.edit_outlined,
                              accentColor: _checkoutRed,
                              backgroundColor: _locationTint,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        hasError
                            ? Icons.report_rounded
                            : Icons.arrow_forward_ios_rounded,
                        color: hasError ? _checkoutRed : _checkoutInk,
                        size: hasError ? 19 : 17,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (field.errorText != null) ...[
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  field.errorText!,
                  style: const TextStyle(
                    color: _checkoutRed,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _PaymentMethodSheetOption extends StatelessWidget {
  const _PaymentMethodSheetOption({
    required this.method,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final PaymentMethod method;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final feedbackOnTap = AppPressable.withFeedback(
      onTap,
      haptic: AppHaptic.selection,
    );
    return AppPressable(
      child: Material(
        color: selected ? _locationTint : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: feedbackOnTap,
          borderRadius: BorderRadius.circular(16),
          splashColor: _checkoutRed.withValues(alpha: .12),
          highlightColor: _checkoutRed.withValues(alpha: .05),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? _checkoutRed : _softBorder,
                width: selected ? 1.35 : 1,
              ),
              boxShadow: selected
                  ? const [
                      BoxShadow(
                        color: Color(0x26F23845),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                _PaymentMethodIcon(method: method),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.dark,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 9,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_off_rounded,
                    key: ValueKey(selected),
                    color: selected ? _checkoutRed : const Color(0xFFB9BEC6),
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaymentMethodIcon extends StatelessWidget {
  const _PaymentMethodIcon({required this.method, this.compact = false});

  final PaymentMethod method;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 32.0 : 42.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: _locationTint,
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
      ),
      child: Icon(
        method == PaymentMethod.cashOnDelivery
            ? Icons.payments_outlined
            : Icons.credit_card_rounded,
        color: _checkoutRed,
        size: compact ? 18 : 22,
      ),
    );
  }
}

class _PlaceOrderBar extends StatelessWidget {
  const _PlaceOrderBar({
    required this.itemCount,
    required this.total,
    required this.loading,
    required this.isPickup,
    required this.onPlaceOrder,
  });

  final int itemCount;
  final double total;
  final bool loading;
  final bool isPickup;
  final VoidCallback onPlaceOrder;

  @override
  Widget build(BuildContext context) {
    return AppBottomActionBar(
      leading: const Icon(
        Icons.receipt_long_outlined,
        color: AppColors.red,
        size: 24,
      ),
      eyebrow: '$itemCount ITEM${itemCount == 1 ? '' : 'S'}',
      amount: formatUsd(total),
      caption: 'Inclusive of taxes',
      actionLabel: isPickup ? 'CONFIRM PICKUP' : 'PLACE ORDER',
      loading: loading,
      onPressed: loading ? null : onPlaceOrder,
    );
  }
}

/// A receipt the customer reviews before paying: every item, every fee and
/// the total, using the server's prices as soon as they arrive.
class _OrderSummaryCard extends StatefulWidget {
  const _OrderSummaryCard({
    required this.items,
    required this.quote,
    required this.isPickup,
    required this.estimatedDeliveryFee,
    required this.estimatedServiceFee,
    required this.estimatedDiscount,
    required this.couponCode,
  });

  final List<CartItem> items;
  final OrderQuote? quote;
  final bool isPickup;
  final double estimatedDeliveryFee;
  final double estimatedServiceFee;
  final double estimatedDiscount;
  final String? couponCode;

  @override
  State<_OrderSummaryCard> createState() => _OrderSummaryCardState();
}

class _OrderSummaryCardState extends State<_OrderSummaryCard> {
  bool _expanded = true;

  double _lineTotal(int index) {
    final lines = widget.quote?.lineTotalsCents ?? const <int>[];
    return lines.length == widget.items.length
        ? lines[index] / 100
        : widget.items[index].totalPrice;
  }

  @override
  Widget build(BuildContext context) {
    final quote = widget.quote;
    final itemCount = widget.items.fold<int>(0, (n, item) => n + item.quantity);
    final subtotal =
        quote?.subtotal ??
        widget.items.fold<double>(0, (total, item) => total + item.totalPrice);
    final deliveryFee = quote?.deliveryFee ?? widget.estimatedDeliveryFee;
    final serviceFee = quote?.serviceFee ?? widget.estimatedServiceFee;
    final discount = quote?.discount ?? widget.estimatedDiscount;
    final couponCode = quote?.couponCode ?? widget.couponCode;
    final total = subtotal + deliveryFee + serviceFee - discount;

    return Material(
      key: const ValueKey('checkout-order-summary'),
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      elevation: 5,
      shadowColor: const Color(0x1F304A5C),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Row(
                children: [
                  const _CheckoutIconTile(icon: Icons.receipt_long_rounded),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Order summary',
                          style: TextStyle(
                            color: _checkoutInk,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$itemCount item${itemCount == 1 ? '' : 's'}'
                          ' · ${formatUsd(total)}',
                          style: const TextStyle(
                            color: _checkoutMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Semantics(
                    label: _expanded
                        ? 'Hide order details'
                        : 'Show order details',
                    child: AnimatedRotation(
                      turns: _expanded ? .5 : 0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: _checkoutInk,
                        size: 24,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_expanded
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < widget.items.length; i++)
                          _SummaryItemRow(
                            item: widget.items[i],
                            lineTotal: _lineTotal(i),
                          ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Divider(height: 1, color: _softBorder),
                        ),
                        _SummaryAmountRow(label: 'Subtotal', amount: subtotal),
                        if (!widget.isPickup)
                          _SummaryAmountRow(
                            label: 'Delivery fee',
                            amount: deliveryFee,
                          ),
                        _SummaryAmountRow(
                          label: 'Service fee',
                          note: '5% of your food subtotal',
                          amount: serviceFee,
                        ),
                        if (discount > 0)
                          _SummaryAmountRow(
                            label: couponCode == null
                                ? 'Discount'
                                : 'Discount ($couponCode)',
                            amount: -discount,
                          ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Divider(height: 1, color: _softBorder),
                        ),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Total',
                                style: TextStyle(
                                  color: _checkoutInk,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              formatUsd(total),
                              style: const TextStyle(
                                color: _checkoutInk,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        if (quote == null) ...[
                          const SizedBox(height: 6),
                          const Text(
                            'Confirming the final price…',
                            style: TextStyle(
                              color: _checkoutMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SummaryItemRow extends StatelessWidget {
  const _SummaryItemRow({required this.item, required this.lineTotal});

  final CartItem item;
  final double lineTotal;

  @override
  Widget build(BuildContext context) {
    final details = [
      if (item.size != 'Regular') item.size,
      ...item.addOns,
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '${item.quantity}×',
              style: const TextStyle(
                color: _checkoutRed,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.menuItem.name,
                  style: const TextStyle(
                    color: _checkoutInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    details,
                    style: const TextStyle(
                      color: _checkoutMuted,
                      fontSize: 11,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            formatUsd(lineTotal),
            style: const TextStyle(
              color: _checkoutInk,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryAmountRow extends StatelessWidget {
  const _SummaryAmountRow({
    required this.label,
    required this.amount,
    this.note,
  });

  final String label;
  final double amount;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final isCredit = amount < 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: _checkoutInk,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (note != null)
                  Text(
                    note!,
                    style: const TextStyle(
                      color: _checkoutMuted,
                      fontSize: 10.5,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            isCredit ? '−${formatUsd(-amount)}' : formatUsd(amount),
            style: TextStyle(
              color: isCredit ? const Color(0xFF15803D) : _checkoutInk,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
