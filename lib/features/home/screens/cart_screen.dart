import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/services/cloud_functions_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/app_bottom_action_bar.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/app_primary_button.dart';
import '../../location/models/delivery_location.dart';
import '../data/sample_menu.dart';
import '../models/cart_item.dart';
import '../models/fulfillment_method.dart';
import '../models/menu_item.dart';
import '../services/menu_availability.dart';
import '../services/order_service.dart';
import '../widgets/sold_out.dart';
import 'checkout_screen.dart';
import 'menu_details_screen.dart';

const _cartBg = Colors.white;
const _cartRed = Color(0xFFF23845);
const _cartInk = Color(0xFF15161C);
const _cartMuted = Color(0xFF858C98);

enum CartScreenExit { exploreMenu }

class CartScreen extends StatefulWidget {
  const CartScreen({
    super.key,
    required this.items,
    required this.deliveryAddress,
    required this.onCartChanged,
    this.deliveryLocation,
    this.fulfillmentMethod = FulfillmentMethod.delivery,
    this.orderService,
  });

  final List<CartItem> items;
  final String deliveryAddress;
  final DeliveryLocation? deliveryLocation;
  final FulfillmentMethod fulfillmentMethod;
  final ValueChanged<List<CartItem>> onCartChanged;

  /// Checks coupons and prices orders on the server. Injected in tests.
  final OrderService? orderService;

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  static const _minimumOrder = 5.0;
  static const _deliveryFee = 1.5;
  late List<CartItem> _items;
  late List<MenuItem> _recommendations;
  String _deliveryNotes = '';
  String? _couponCode;
  bool _couponFreeDelivery = false;

  double get _subtotal => _items.fold(0, (sum, item) => sum + item.totalPrice);
  // These are display estimates rounded like the server rounds them. The
  // server recalculates every amount when the order is placed.
  double get _serviceFee => _items.isEmpty ? 0 : _roundToCents(_subtotal * .05);
  double get _discount {
    if (_couponCode == null || _items.isEmpty) return 0;
    if (_couponFreeDelivery) return _effectiveDeliveryFee;
    return _roundToCents(_subtotal * .10);
  }

  double get _effectiveDeliveryFee =>
      widget.fulfillmentMethod.isPickup ? 0 : _deliveryFee;
  double get _total =>
      _subtotal -
      _discount +
      (_items.isEmpty ? 0 : _effectiveDeliveryFee) +
      _serviceFee;
  static double _roundToCents(double value) => (value * 100).round() / 100;
  late final OrderService _orderService = widget.orderService ?? OrderService();
  bool _checkingCoupon = false;

  bool get _meetsMinimum => _subtotal >= _minimumOrder;
  int get _itemCount => _items.fold(0, (sum, item) => sum + item.quantity);

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.items);
    _refreshRecommendations();
    MenuAvailability.soldOut.addListener(_availabilityChanged);
  }

  @override
  void dispose() {
    MenuAvailability.soldOut.removeListener(_availabilityChanged);
    super.dispose();
  }

  void _availabilityChanged() => setState(_refreshRecommendations);

  List<CartItem> get _soldOutItems => [
    for (final item in _items)
      if (MenuAvailability.soldOut.value.contains(item.menuItem.id)) item,
  ];

  void _removeSoldOut() {
    final soldOut = _soldOutItems;
    setState(() {
      _items.removeWhere(soldOut.contains);
      _refreshRecommendations();
    });
    _notifyHome();
  }

  void _refreshRecommendations() {
    final random = Random();
    final categories = <String>['Sides', 'Drinks', 'Chicken']..shuffle(random);
    final selected = <MenuItem>[];
    for (final category in categories) {
      final choices =
          sampleMenu
              .where(
                (item) =>
                    item.category == category &&
                    !MenuAvailability.soldOut.value.contains(item.id) &&
                    !_items.any((cart) => cart.menuItem.id == item.id),
              )
              .toList()
            ..shuffle(random);
      if (choices.isNotEmpty) selected.add(choices.first);
      if (selected.length == 2) break;
    }
    _recommendations = selected;
  }

  void _notifyHome() => widget.onCartChanged(List.of(_items));

  void _changeQuantity(int index, int change) {
    final next = _items[index].quantity + change;
    if (next <= 0) {
      _removeItem(index);
      return;
    }
    setState(() => _items[index] = _items[index].copyWith(quantity: next));
    _notifyHome();
  }

  void _removeItem(int index) {
    final removed = _items[index];
    setState(() {
      _items.removeAt(index);
      _refreshRecommendations();
    });
    _notifyHome();
    AppNotification.show(
      context,
      message: '${removed.menuItem.name} removed',
      actionLabel: 'UNDO',
      onAction: () {
        if (!mounted) return;
        setState(() {
          _items.insert(index.clamp(0, _items.length), removed);
          _refreshRecommendations();
        });
        _notifyHome();
      },
    );
  }

  void _addRecommendation(MenuItem item) {
    setState(() {
      _items.add(CartItem.standard(item));
      _refreshRecommendations();
    });
    _notifyHome();
  }

  Future<void> _showItemDetails(int index) async {
    final item = _items[index];
    final shouldEdit = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetContext) => _CartItemDetailsSheet(item: item),
    );
    if (shouldEdit == true && mounted) await _editCartItem(index);
  }

  Future<void> _editCartItem(int index) async {
    if (index >= _items.length) return;
    final original = _items[index];
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => MenuDetailsScreen(
          item: original.menuItem,
          initialCartItem: original,
          onAddToCart: (updated) {
            if (!mounted || index >= _items.length) return;
            setState(() => _items[index] = updated);
            _notifyHome();
          },
        ),
      ),
    );
  }

  Future<void> _editInstructions() async {
    final controller = TextEditingController(text: _deliveryNotes);
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          22,
          10,
          22,
          MediaQuery.viewInsetsOf(context).bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Center(
              child: SizedBox(width: 42, child: Divider(thickness: 4)),
            ),
            const SizedBox(height: 15),
            Text(
              widget.fulfillmentMethod.isPickup
                  ? 'Pickup instructions'
                  : 'Delivery instructions',
              style: AppTypography.pageHeader,
            ),
            const SizedBox(height: 6),
            Text(
              widget.fulfillmentMethod.isPickup
                  ? 'Add a note for the kitchen or pickup counter.'
                  : 'Help your rider find you and deliver smoothly.',
              style: const TextStyle(color: _cartMuted),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 3,
              maxLength: 150,
              decoration: const InputDecoration(
                hintText: 'Gate colour, floor, or rider instructions...',
              ),
            ),
            const SizedBox(height: 12),
            AppPrimaryButton(
              label: 'SAVE INSTRUCTIONS',
              onPressed: () => Navigator.pop(context, controller.text.trim()),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (result != null && mounted) setState(() => _deliveryNotes = result);
  }

  Future<void> _applyCoupon() async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => const _CouponSheet(),
    );
    if (!mounted || result == null || _checkingCoupon) return;
    final code = result.trim().toUpperCase();
    if (code.isEmpty) return;

    // The server decides whether a coupon is valid for this customer.
    _checkingCoupon = true;
    try {
      final quote = await _orderService.quote(
        OrderCart(
          items: _items,
          fulfillmentMethod: widget.fulfillmentMethod,
          couponCode: code,
        ),
      );
      if (!mounted) return;
      switch (quote.couponStatus) {
        case CouponStatus.applied:
          setState(() {
            _couponCode = quote.couponCode ?? code;
            _couponFreeDelivery = quote.couponFreeDelivery;
          });
          AppNotification.show(
            context,
            message: quote.couponFreeDelivery
                ? '${quote.couponCode ?? code} applied — free delivery!'
                : '${quote.couponCode ?? code} applied — you saved '
                      '${formatUsd(quote.discount)}!',
            tone: AppNotificationTone.success,
          );
        case CouponStatus.notEligible:
          AppNotification.show(
            context,
            message: 'That coupon is only valid on your first order.',
            tone: AppNotificationTone.error,
          );
        case CouponStatus.notApplicable:
          AppNotification.show(
            context,
            message: 'That code is for delivery orders only.',
            tone: AppNotificationTone.error,
          );
        case CouponStatus.invalid || CouponStatus.none:
          AppNotification.show(
            context,
            message: 'That coupon code is not valid.',
            tone: AppNotificationTone.error,
          );
      }
    } on CloudFunctionException catch (error) {
      if (!mounted) return;
      AppNotification.show(
        context,
        message: error.message,
        tone: AppNotificationTone.error,
      );
    } catch (_) {
      if (!mounted) return;
      AppNotification.show(
        context,
        message: 'The coupon could not be checked. Please try again.',
        tone: AppNotificationTone.error,
      );
    } finally {
      _checkingCoupon = false;
    }
  }

  Future<void> _checkout() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CheckoutScreen(
          items: _items,
          initialAddress: widget.deliveryAddress,
          initialLocation: widget.deliveryLocation,
          fulfillmentMethod: widget.fulfillmentMethod,
          initialDeliveryNotes: _deliveryNotes,
          deliveryFee: _effectiveDeliveryFee,
          serviceFee: _serviceFee,
          discount: _discount,
          couponCode: _couponCode,
          orderService: _orderService,
          onOrderPlaced: () {
            if (!mounted) return;
            setState(() => _items.clear());
            _notifyHome();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final soldOut = _soldOutItems;
    return Scaffold(
      backgroundColor: _cartBg,
      body: _items.isEmpty
          ? _EmptyCart(
              onBack: () => Navigator.pop(context),
              onExploreMenu: () =>
                  Navigator.pop(context, CartScreenExit.exploreMenu),
            )
          : Column(
              children: [
                _CartHeader(
                  itemCount: _itemCount,
                  onBack: () => Navigator.pop(context),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
                    children: [
                      ...List.generate(
                        _items.length,
                        (index) => Padding(
                          padding: const EdgeInsets.only(bottom: 13),
                          child: _CartItemCard(
                            item: _items[index],
                            onRemove: () => _changeQuantity(index, -1),
                            onIncrease: () => _changeQuantity(index, 1),
                            onViewDetails: () => _showItemDetails(index),
                          ),
                        ),
                      ),
                      _ActionCard(
                        icon: Icons.edit_note_rounded,
                        title: _deliveryNotes.isEmpty
                            ? widget.fulfillmentMethod.isPickup
                                  ? 'Add Pickup Instructions (Optional)'
                                  : 'Add Delivery Instructions (Optional)'
                            : _deliveryNotes,
                        onTap: _editInstructions,
                      ),
                      const SizedBox(height: 28),
                      const Text(
                        'Complete Your Meal',
                        style: TextStyle(
                          color: _cartInk,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 15),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: List.generate(_recommendations.length, (
                          index,
                        ) {
                          final item = _recommendations[index];
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: index == _recommendations.length - 1
                                    ? 0
                                    : 10,
                              ),
                              child: _RecommendationCard(
                                item: item,
                                onAdd: () => _addRecommendation(item),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 27),
                      _ActionCard(
                        icon: Icons.menu_book_outlined,
                        title: 'Explore Menu',
                        subtitle: 'Add more items in your cart',
                        onTap: () =>
                            Navigator.pop(context, CartScreenExit.exploreMenu),
                      ),
                      const SizedBox(height: 12),
                      _ActionCard(
                        icon: Icons.local_offer_outlined,
                        iconColor: _cartRed,
                        title: _couponCode == null
                            ? 'Apply Coupon'
                            : 'Coupon $_couponCode applied',
                        subtitle: _couponCode == null
                            ? 'Apply coupon & view great offers available'
                            : '10% discount added',
                        onTap: _applyCoupon,
                      ),
                      const SizedBox(height: 12),
                      _TotalsCard(
                        subtotal: _subtotal,
                        delivery: _effectiveDeliveryFee,
                        isPickup: widget.fulfillmentMethod.isPickup,
                        service: _serviceFee,
                        discount: _discount,
                        total: _total,
                      ),
                      if (!_meetsMinimum)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            'Add ${formatUsd(_minimumOrder - _subtotal)} more to reach the minimum order.',
                            style: const TextStyle(
                              color: _cartRed,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (soldOut.isNotEmpty)
                  _SoldOutNotice(items: soldOut, onRemove: _removeSoldOut),
                _CartBottomBar(
                  item: _items.first.menuItem,
                  itemCount: _itemCount,
                  total: _total,
                  enabled: _meetsMinimum && soldOut.isEmpty,
                  onCheckout: _checkout,
                ),
              ],
            ),
    );
  }
}

class _CouponSheet extends StatefulWidget {
  const _CouponSheet();

  @override
  State<_CouponSheet> createState() => _CouponSheetState();
}

class _CouponSheetState extends State<_CouponSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, _controller.text.trim().toUpperCase());
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(
                child: SizedBox(width: 42, child: Divider(thickness: 4)),
              ),
              const SizedBox(height: 15),
              const Text('Apply coupon', style: AppTypography.pageHeader),
              const SizedBox(height: 6),
              const Text(
                'Try BURGER10 for 10% off your food subtotal.',
                style: TextStyle(color: _cartMuted),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _controller,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Coupon code',
                  prefixIcon: Icon(Icons.local_offer_outlined),
                ),
              ),
              const SizedBox(height: 16),
              AppPrimaryButton(label: 'APPLY COUPON', onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartHeader extends StatelessWidget {
  const _CartHeader({required this.itemCount, required this.onBack});
  final int itemCount;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: SizedBox(
      height: 82,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            AppBackButton(onPressed: onBack, tooltip: 'Back'),
            const SizedBox(width: 15),
            Text(
              'Cart',
              style: AppTypography.pageHeader.copyWith(color: _cartInk),
            ),
            const SizedBox(width: 9),
            Text(
              '($itemCount Item${itemCount == 1 ? '' : 's'})',
              style: const TextStyle(color: _cartInk, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CartItemCard extends StatelessWidget {
  const _CartItemCard({
    required this.item,
    required this.onRemove,
    required this.onIncrease,
    required this.onViewDetails,
  });
  final CartItem item;
  final VoidCallback onRemove;
  final VoidCallback onIncrease;
  final VoidCallback onViewDetails;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      boxShadow: const [
        BoxShadow(
          color: Color(0x160C3955),
          blurRadius: 17,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 76,
          height: 76,
          padding: const EdgeInsets.all(4),
          child: SoldOutPicture(
            menuItemId: item.menuItem.id,
            child: Image.asset(
              item.menuItem.displayAssetPath,
              fit: BoxFit.contain,
            ),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.menuItem.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _cartInk,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    formatUsd(item.totalPrice),
                    style: const TextStyle(
                      color: _cartInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                [item.size, ...item.addOns.take(1)].join(' | '),
                style: const TextStyle(color: _cartInk, fontSize: 11),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  InkWell(
                    onTap: onViewDetails,
                    borderRadius: BorderRadius.circular(8),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Text(
                            'View Details',
                            style: TextStyle(
                              color: _cartRed,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Icon(
                            Icons.keyboard_double_arrow_down_rounded,
                            color: _cartRed,
                            size: 15,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  _SquareButton(
                    icon: item.quantity > 1
                        ? Icons.remove_rounded
                        : Icons.delete_outline_rounded,
                    label: item.quantity > 1
                        ? 'Decrease ${item.menuItem.name} quantity'
                        : 'Remove ${item.menuItem.name}',
                    color: const Color(0xFFF1F2F4),
                    iconColor: _cartInk,
                    onTap: onRemove,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '${item.quantity}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _SquareButton(
                    icon: Icons.add_rounded,
                    label: 'Increase ${item.menuItem.name} quantity',
                    color: _cartRed,
                    onTap: onIncrease,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CartItemDetailsSheet extends StatelessWidget {
  const _CartItemDetailsSheet({required this.item});

  final CartItem item;

  @override
  Widget build(BuildContext context) {
    final configuration = <String>[
      if (item.size.trim().isNotEmpty) item.size,
      ...item.addOns,
    ];

    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
              decoration: const BoxDecoration(
                color: _cartBg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD2DBE1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    item.menuItem.name,
                    style: const TextStyle(
                      color: _cartInk,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatUsd(item.totalPrice),
                    style: const TextStyle(
                      color: _cartMuted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (configuration.isNotEmpty) ...[
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: configuration
                            .map(
                              (value) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F7FB),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  value,
                                  style: const TextStyle(
                                    color: _cartInk,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 15),
                    ],
                    Text(
                      item.menuItem.description,
                      style: const TextStyle(
                        color: Color(0xFF4F5660),
                        fontSize: 13,
                        height: 1.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              decoration: const BoxDecoration(
                color: _cartBg,
                border: Border(top: BorderSide(color: Color(0xFFE3EBF0))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _cartInk,
                        backgroundColor: Colors.white,
                        side: BorderSide.none,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Edit',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: AppPrimaryButton(
                      label: 'Close',
                      onPressed: () => Navigator.pop(context, false),
                      height: 48,
                      borderRadius: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SquareButton extends StatelessWidget {
  const _SquareButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.iconColor = Colors.white,
  });
  final IconData icon;
  final String label;
  final Color color;
  final Color iconColor;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
    ),
  );
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.iconColor = const Color(0xFF2F3B48),
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color iconColor;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(13),
    elevation: 5,
    shadowColor: const Color(0x180C3955),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 24),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: subtitle == null ? _cartMuted : _cartInk,
                      fontSize: subtitle == null ? 13 : 15,
                      fontWeight: subtitle == null
                          ? FontWeight.w500
                          : FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: const TextStyle(color: _cartMuted, fontSize: 11),
                    ),
                  ],
                ],
              ),
            ),
            if (subtitle != null)
              const Icon(
                Icons.arrow_forward_ios_rounded,
                color: _cartInk,
                size: 17,
              ),
          ],
        ),
      ),
    ),
  );
}

class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({required this.item, required this.onAdd});
  final MenuItem item;
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      boxShadow: const [
        BoxShadow(
          color: Color(0x160C3955),
          blurRadius: 17,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 84,
          width: double.infinity,
          child: Image.asset(item.displayAssetPath, fit: BoxFit.contain),
        ),
        const SizedBox(height: 10),
        Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _cartInk,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              formatUsd(item.price),
              style: const TextStyle(
                color: _cartInk,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text('Add', style: TextStyle(fontSize: 11)),
              style: TextButton.styleFrom(
                foregroundColor: _cartRed,
                padding: const EdgeInsets.symmetric(horizontal: 2),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({
    required this.subtotal,
    required this.delivery,
    required this.isPickup,
    required this.service,
    required this.discount,
    required this.total,
  });
  final double subtotal;
  final double delivery;
  final bool isPickup;
  final double service;
  final double discount;
  final double total;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
    color: Colors.white,
    child: Column(
      children: [
        _TotalRow(label: 'Sub Total', value: subtotal),
        const SizedBox(height: 13),
        _TotalRow(
          label: isPickup ? 'Pickup from store' : 'Delivery',
          value: delivery,
        ),
        const SizedBox(height: 13),
        _TotalRow(label: 'Service fee (5%)', value: service),
        if (discount > 0) ...[
          const SizedBox(height: 13),
          _TotalRow(label: 'Coupon discount', value: -discount, discount: true),
        ],
        const SizedBox(height: 18),
        _TotalRow(label: 'Total', value: total, strong: true),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Inclusive of applicable taxes',
            style: TextStyle(
              color: _cartMuted,
              fontSize: 11,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      ],
    ),
  );
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.value,
    this.strong = false,
    this.discount = false,
  });
  final String label;
  final double value;
  final bool strong;
  final bool discount;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: strong ? _cartInk : _cartMuted,
            fontSize: strong ? 14 : 12,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
      Text(
        '${discount ? '− ' : ''}${formatUsd(value.abs())}',
        style: TextStyle(
          color: discount ? const Color(0xFF58A72E) : _cartInk,
          fontSize: strong ? 14 : 12,
          fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
    ],
  );
}

/// Explains why checkout is off and fixes it in one tap.
class _SoldOutNotice extends StatelessWidget {
  const _SoldOutNotice({required this.items, required this.onRemove});

  final List<CartItem> items;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final names = {for (final item in items) item.menuItem.name};
    return Container(
      key: const ValueKey('cart-sold-out'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.blush,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              names.length == 1
                  ? '${names.first} has sold out. Remove it to check out.'
                  : '${names.length} items have sold out. Remove them to '
                        'check out.',
              style: const TextStyle(
                color: _cartInk,
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('cart-remove-sold-out'),
            onPressed: onRemove,
            style: TextButton.styleFrom(foregroundColor: _cartRed),
            child: const Text(
              'Remove',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartBottomBar extends StatelessWidget {
  const _CartBottomBar({
    required this.item,
    required this.itemCount,
    required this.total,
    required this.enabled,
    required this.onCheckout,
  });
  final MenuItem item;
  final int itemCount;
  final double total;
  final bool enabled;
  final VoidCallback onCheckout;
  @override
  Widget build(BuildContext context) => AppBottomActionBar(
    leading: Image.asset(item.displayAssetPath, fit: BoxFit.contain),
    eyebrow: '$itemCount ITEM${itemCount == 1 ? '' : 'S'}',
    amount: formatUsd(total),
    caption: 'Inclusive of taxes',
    actionLabel: 'CHECKOUT',
    onPressed: enabled ? onCheckout : null,
  );
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart({required this.onBack, required this.onExploreMenu});

  final VoidCallback onBack;
  final VoidCallback onExploreMenu;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          SizedBox(
            height: 82,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  AppBackButton(onPressed: onBack, tooltip: 'Back to menu'),
                  const SizedBox(width: 15),
                  Text(
                    'Cart',
                    style: AppTypography.pageHeader.copyWith(color: _cartInk),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final imageSize = (constraints.maxWidth * .64)
                    .clamp(205.0, 270.0)
                    .toDouble();
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 36),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - 68)
                          .clamp(0.0, double.infinity)
                          .toDouble(),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        Image.asset(
                          'assets/images/empty_cart_illustration.webp',
                          key: const ValueKey('empty-cart-illustration'),
                          width: imageSize,
                          height: imageSize,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 25),
                        const Text(
                          'Your Cart is Empty',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _cartInk,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.35,
                          ),
                        ),
                        const SizedBox(height: 13),
                        const Text(
                          'Please add some items from the menu.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _cartMuted,
                            fontSize: 14,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 25),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: AppPrimaryButton(
                            label: 'Explore Menu',
                            onPressed: onExploreMenu,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
