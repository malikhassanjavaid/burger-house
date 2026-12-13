import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/admin/admin_shell.dart';
import 'package:flutter_application_1/features/admin/pages/order_history_page.dart';
import 'package:flutter_application_1/features/admin/services/admin_analytics_service.dart';
import 'package:flutter_application_1/features/admin/services/order_alert.dart';
import 'package:flutter_application_1/features/admin/services/photo_picker.dart';
import 'package:flutter_application_1/features/admin/services/staff_profile_service.dart';
import 'package:flutter_application_1/features/admin/widgets/charts.dart';
import 'package:flutter_application_1/features/admin/widgets/dashboard_scale.dart';
import 'package:flutter_application_1/features/admin/widgets/dashboard_widgets.dart';
import 'package:flutter_application_1/features/home/services/menu_availability.dart';
import 'package:flutter_application_1/features/kitchen/services/kitchen_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeKitchen extends KitchenService {
  _FakeKitchen(this.orders);

  final StreamController<List<KitchenOrder>> orders;
  final updates = <(String, String)>[];

  @override
  Stream<List<KitchenOrder>> watchOrders({int limit = 100}) => orders.stream;

  @override
  Future<void> updateStatus(String orderId, String status) async {
    updates.add((orderId, status));
  }
}

class _FakeAnalytics extends AdminAnalyticsService {
  final ranges = <(DateTime, DateTime)>[];

  @override
  Future<SalesSummary> load({
    required DateTime from,
    required DateTime to,
  }) async {
    ranges.add((from, to));
    return SalesSummary.fromMap({
      'revenueCents': 12550,
      'orders': 5,
      'averageOrderCents': 2510,
      'cancelledOrders': 1,
      'previous': {'revenueCents': 10000, 'orders': 4},
      'cancellationRate': 1 / 6,
      'discountCents': 300,
      'delivery': {'orders': 3, 'revenueCents': 9000},
      'pickup': {'orders': 2, 'revenueCents': 3550},
      'card': {'orders': 4, 'revenueCents': 11000},
      'cash': {'orders': 1, 'revenueCents': 1550},
      'byDay': [
        for (var i = 0; i < 7; i++)
          {'day': '2026-12-0${i + 1}', 'revenueCents': i * 1000, 'orders': i},
      ],
      'byHour': [
        for (var h = 0; h < 24; h++) {'hour': h, 'orders': h == 19 ? 4 : 0},
      ],
      'topItems': [
        {'name': 'Pepperoni Pizza', 'quantity': 3, 'revenueCents': 4947},
      ],
      'coupons': [
        {'code': 'HUNGRY10', 'orders': 2, 'discountCents': 300},
      ],
    });
  }
}

class _FakeProfiles implements StaffProfileService {
  Uint8List? photo;
  String? name;
  bool offline = false;

  @override
  Future<Uint8List?> loadPhoto() async => photo;

  @override
  Future<void> saveName(String value) async => name = value;

  @override
  Future<void> savePhoto(Uint8List? value) async {
    if (offline) throw Exception('offline');
    photo = value;
  }
}

class _FakeMenu extends MenuAvailability {
  final _changes = StreamController<Set<String>>.broadcast();
  Set<String> soldOutNow = {'cola'};
  bool offline = false;

  @override
  Stream<Set<String>> watch() async* {
    yield soldOutNow;
    yield* _changes.stream;
  }

  @override
  Future<void> setSoldOut(String menuItemId, bool soldOut) async {
    if (offline) throw Exception('offline');
    soldOutNow = {...soldOutNow};
    soldOut ? soldOutNow.add(menuItemId) : soldOutNow.remove(menuItemId);
    _changes.add(soldOutNow);
  }
}

/// A one-pixel picture.
final _picture = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

KitchenOrder _order(
  String id, {
  String status = 'placed',
  String name = 'Ayesha',
  DateTime? createdAt,
}) {
  return KitchenOrder.fromMap(id, {
    'orderNumber': 'HS-${id.toUpperCase()}',
    'status': status,
    'fulfillmentMethod': 'delivery',
    'createdAt': Timestamp.fromDate(createdAt ?? DateTime.now()),
    'receiverName': name,
    'phone': '+923001234567',
    'deliveryAddress': '42 Mall Road',
    'paymentMethod': 'cash_on_delivery',
    'paymentStatus': 'pending',
    'subtotalCents': 2500,
    'deliveryFeeCents': 324,
    'totalCents': 2824,
    'items': [
      {'name': 'Pepperoni Pizza', 'quantity': 1, 'size': 'Medium'},
    ],
  });
}

Finder _badge(String count) => find.descendant(
  of: find.byKey(const ValueKey('admin-new-badge')),
  matching: find.text(count),
);

Future<void> _desktop(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1440, 900);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  testWidgets('live page shows today, filters by stage and flags new orders', (
    tester,
  ) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    final kitchen = _FakeKitchen(orders);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: kitchen,
          analyticsService: _FakeAnalytics(),
        ),
      ),
    );
    orders.add([
      _order('a'),
      _order('b', status: 'preparing'),
      _order('c', status: 'out_for_delivery'),
      _order('d', status: 'delivered'),
    ]);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('Active orders'), findsOneWidget);
    expect(find.text('Best sellers'), findsOneWidget);
    expect(find.text('Revenue today'), findsOneWidget);
    // Four orders today, none cancelled: 4 × $28.24.
    expect(find.text('\$112.96'), findsOneWidget);
    expect(_badge('1'), findsOneWidget);
    // Finished orders leave the active list.
    expect(find.text('HS-A'), findsOneWidget);
    expect(find.text('HS-D'), findsNothing);

    // A stage tile narrows the list; clicking it again clears that.
    await tester.tap(find.byKey(const ValueKey('stage-completed')));
    await tester.pump();
    expect(find.text('HS-D'), findsOneWidget);
    expect(find.text('HS-A'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('stage-completed')));
    await tester.pump();

    await tester.enterText(find.byKey(const ValueKey('live-search')), 'hs-b');
    await tester.pump();
    expect(find.text('HS-B'), findsOneWidget);
    expect(find.text('HS-A'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('live-search')), '');
    await tester.pump();

    // A new order arrives while the board is open.
    orders.add([
      _order('e'),
      _order('a'),
      _order('b', status: 'preparing'),
      _order('c', status: 'out_for_delivery'),
      _order('d', status: 'delivered'),
    ]);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(_badge('2'), findsOneWidget);
    expect(find.textContaining('New order HS-E'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('live-advance-a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('live-advance-a')));
    await tester.pump();
    expect(kitchen.updates, [('a', 'preparing')]);

    await tester.pump(const Duration(seconds: 6));
    final problem = tester.takeException();
    expect(
      problem,
      isNull,
      reason: problem is FlutterError ? problem.toStringDeep() : '',
    );
  });

  testWidgets('a new order rings on every page once sound is allowed', (
    tester,
  ) async {
    await _desktop(tester);
    SharedPreferences.setMockInitialValues({});
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    var allowed = false;
    var rings = 0;
    final alert = OrderAlert(
      isReady: () => allowed,
      unlock: () async => allowed = true,
      play: () => rings++,
    );
    addTearDown(alert.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: dashboardTheme(),
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(orders),
          analyticsService: _FakeAnalytics(),
          menuAvailability: _FakeMenu(),
          orderAlert: alert,
        ),
      ),
    );
    final list = [_order('a')];
    Future<void> arrive(String id) async {
      orders.add([...list..insert(0, _order(id))]);
      await tester.pump();
      await tester.pump();
    }

    // Orders already waiting when the page opens are not news.
    orders.add([...list]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Click to turn on sound'), findsOneWidget);
    await arrive('b');
    expect(rings, 0);

    // The button turns the sound on and lets the manager hear it.
    await tester.tap(find.byKey(const ValueKey('order-sound')));
    await tester.pumpAndSettle();
    expect(find.text('Sound on'), findsOneWidget);
    expect(rings, 1);

    // It rings on other pages too, and the message leads to the order.
    await tester.tap(find.byKey(const ValueKey('admin-nav-menu')));
    await tester.pump();
    await tester.pump();
    await arrive('c');
    expect(rings, 2);
    expect(_badge('3'), findsOneWidget);
    expect(find.textContaining('New order HS-C'), findsOneWidget);
    await tester.tap(find.text('VIEW'));
    await tester.pump();
    orders.add([...list]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Active orders'), findsOneWidget);

    // A status change is not a new order.
    list[0] = _order('c', status: 'preparing');
    orders.add([...list]);
    await tester.pump();
    expect(rings, 2);

    // Switched off, it stays quiet and is remembered.
    await tester.tap(find.byKey(const ValueKey('order-sound')));
    await tester.pumpAndSettle();
    expect(find.text('Sound off'), findsOneWidget);
    await arrive('d');
    expect(rings, 2);
    final remembered = OrderAlert(isReady: () => true, play: () {});
    addTearDown(remembered.dispose);
    await remembered.load();
    expect(remembered.on, isFalse);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the menu page switches items off and on', (tester) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    final menu = _FakeMenu();
    await tester.pumpWidget(
      MaterialApp(
        theme: dashboardTheme(),
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(orders),
          analyticsService: _FakeAnalytics(),
          menuAvailability: menu,
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('admin-nav-menu')));
    await tester.pump();
    await tester.pump();
    Finder toggle(String id) => find.descendant(
      of: find.byKey(ValueKey('menu-item-$id')),
      matching: find.byType(Switch),
    );

    expect(find.text('Sold out 1'), findsOneWidget);
    await tester.tap(toggle('classic-smash'));
    await tester.pumpAndSettle();
    expect(menu.soldOutNow, {'cola', 'classic-smash'});
    expect(find.text('Sold out 2'), findsOneWidget);

    await tester.tap(find.text('Sold out 2'));
    await tester.pumpAndSettle();
    expect(toggle('firehouse'), findsNothing);
    await tester.tap(toggle('cola'));
    await tester.pumpAndSettle();
    expect(menu.soldOutNow, {'classic-smash'});
    expect(toggle('cola'), findsNothing);

    // A failed change is explained and the switch stays where it was.
    menu.offline = true;
    await tester.tap(toggle('classic-smash'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be changed'), findsOneWidget);
    expect(tester.widget<Switch>(toggle('classic-smash')).value, isFalse);

    await tester.enterText(find.byKey(const ValueKey('menu-search')), 'wings');
    await tester.tap(find.text('All 35'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('unfinished orders older than a day leave the live page', (
    tester,
  ) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(orders),
          analyticsService: _FakeAnalytics(),
        ),
      ),
    );
    DateTime ago(int hours) => DateTime.now().subtract(Duration(hours: hours));
    final list = [
      _order('a', createdAt: ago(23)),
      _order('b', createdAt: ago(25)),
      _order('c', status: 'preparing', createdAt: ago(24 * 140)),
    ];
    orders.add(list);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('HS-A'), findsOneWidget);
    expect(find.text('HS-B'), findsNothing);
    expect(find.text('HS-C'), findsNothing);
    expect(find.text('1 order'), findsOneWidget);
    expect(_badge('1'), findsOneWidget);

    // They are still in Order history.
    await tester.tap(find.byKey(const ValueKey('admin-nav-history')));
    await tester.pump();
    orders.add(list);
    await tester.pump();
    await tester.pump();
    expect(find.text('HS-B'), findsOneWidget);
    expect(find.text('HS-C'), findsOneWidget);
  });

  testWidgets('the account menu edits the profile and photo', (tester) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    final profiles = _FakeProfiles();
    Uint8List? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: dashboardTheme(),
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(orders),
          analyticsService: _FakeAnalytics(),
          profileService: profiles,
          pickPhoto: () async => chosen ?? (throw const PhotoUnreadable()),
        ),
      ),
    );
    orders.add([]);
    await tester.pump();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> open(String item) async {
      await tester.tap(key('account-menu'));
      await tester.pumpAndSettle();
      await tester.tap(key(item));
      await tester.pumpAndSettle();
    }

    // The menu sits above the button and closes when clicking elsewhere.
    await tester.tap(key('account-menu'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);
    expect(
      tester.getRect(key('account-sign-out')).bottom,
      lessThan(tester.getRect(key('account-menu')).top),
    );
    await tester.tapAt(const Offset(900, 20));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsNothing);

    // A file that isn't a picture is explained, and nothing is saved.
    await open('account-photo');
    expect(find.textContaining('Try a JPG or PNG'), findsOneWidget);
    expect(profiles.photo, isNull);

    chosen = _picture;
    await open('account-photo');
    expect(profiles.photo, _picture);
    expect(find.text('Your new photo is saved.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));

    await open('account-edit');
    await tester.enterText(key('profile-name'), '  ');
    await tester.tap(key('profile-save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your name'), findsOneWidget);

    // A failed save keeps the window open with what was typed.
    profiles.offline = true;
    await tester.enterText(key('profile-name'), 'Malik Hassan');
    await tester.tap(key('profile-remove-photo'));
    await tester.tap(key('profile-save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(profiles.photo, _picture);

    profiles.offline = false;
    await tester.tap(key('profile-save'));
    await tester.pumpAndSettle();
    expect(profiles.photo, isNull);
    expect(profiles.name, 'Malik Hassan');
    expect(find.text('Edit profile'), findsNothing);
    expect(find.text('Malik Hassan'), findsOneWidget);
    expect(find.text('MH'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('profile names fall back to the email', () {
    expect(StaffProfile.from(name: 'Malik Hassan').initials, 'MH');
    expect(StaffProfile.from(name: ' Malik ').initials, 'M');
    expect(StaffProfile.from(email: 'sara@example.com').name, 'sara');
    expect(StaffProfile.from().name, 'Manager');
  });

  testWidgets('clicking an order opens its full details', (tester) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    final kitchen = _FakeKitchen(orders);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: kitchen,
          analyticsService: _FakeAnalytics(),
        ),
      ),
    );
    orders.add([_order('a')]);
    await tester.pump();
    await tester.pump();
    await tester.ensureVisible(find.text('HS-A'));
    await tester.tap(find.text('HS-A'));
    await tester.pumpAndSettle();

    expect(find.text('42 Mall Road'), findsOneWidget);
    expect(find.text('+923001234567'), findsOneWidget);
    expect(find.text('Delivery fee'), findsOneWidget);
    expect(find.text('Cash, to collect'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('details-advance')));
    await tester.pump();
    expect(kitchen.updates, [('a', 'preparing')]);

    // The open panel follows the change.
    orders.add([_order('a', status: 'preparing')]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Send out for delivery'), findsOneWidget);

    // Cancelling asks first.
    await tester.tap(find.byKey(const ValueKey('details-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Cancel HS-A?'), findsOneWidget);
    expect(kitchen.updates, hasLength(1));
    await tester.tap(find.text('Keep order'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('details-close')));
    await tester.pumpAndSettle();
    expect(find.text('42 Mall Road'), findsNothing);

    await tester.pump(const Duration(seconds: 6));
    final problem = tester.takeException();
    expect(
      problem,
      isNull,
      reason: problem is FlutterError ? problem.toStringDeep() : '',
    );
  });

  // A 1920 × 1080 laptop at 150% Windows scaling, in a browser window.
  for (final size in [
    const Size(1280, 552),
    const Size(1366, 650),
    const Size(788, 812),
  ]) {
    testWidgets('everything shows on one ${size.width.round()} × '
        '${size.height.round()} laptop screen', (tester) async {
      await _desktop(tester);
      tester.view.physicalSize = size;
      final orders = StreamController<List<KitchenOrder>>.broadcast();
      addTearDown(orders.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: dashboardTheme(),
          builder: (_, child) => DashboardScale(child: child!),
          home: AdminShell(
            user: null,
            kitchenService: _FakeKitchen(orders),
            analyticsService: _FakeAnalytics(),
          ),
        ),
      );
      orders.add([
        for (var i = 1; i <= 12; i++)
          _order(
            'n$i',
            createdAt: DateTime.now().subtract(Duration(minutes: i)),
          ),
      ]);
      await tester.pump();
      await tester.pump();

      final screen = Offset.zero & size;
      void visible(Finder finder) {
        final rect = tester.getRect(finder);
        expect(
          screen.contains(rect.topLeft) && screen.contains(rect.bottomRight),
          isTrue,
          reason: '$finder at $rect',
        );
      }

      visible(find.text('Revenue today'));
      visible(find.byKey(const ValueKey('stage-completed')));
      visible(find.text('Best sellers'));
      // Longest waiting first: six orders with their buttons, no scrolling.
      for (final id in ['n12', 'n11', 'n10', 'n9', 'n8', 'n7']) {
        visible(find.byKey(ValueKey('live-advance-$id')));
      }

      await tester.tap(find.byKey(const ValueKey('admin-nav-analytics')));
      await tester.pump();
      await tester.pump();
      visible(find.byType(ColumnChart));
      if (size.width > 1000) {
        visible(find.text('HUNGRY10'));
        visible(find.text('Card · 88%'));
      }
      final problem = tester.takeException();
      expect(
        problem,
        isNull,
        reason: problem is FlutterError ? problem.toStringDeep() : '',
      );
    });
  }

  for (final width in [760.0, 1024.0, 1920.0]) {
    testWidgets('every page fits a ${width.round()} px window', (tester) async {
      await _desktop(tester);
      tester.view.physicalSize = Size(width, 800);
      final orders = StreamController<List<KitchenOrder>>.broadcast();
      addTearDown(orders.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: AdminShell(
            user: null,
            kitchenService: _FakeKitchen(orders),
            analyticsService: _FakeAnalytics(),
          ),
        ),
      );
      for (final section in ['live', 'analytics', 'history']) {
        await tester.tap(find.byKey(ValueKey('admin-nav-$section')));
        await tester.pump();
        orders.add([_order('a'), _order('b', status: 'preparing')]);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull, reason: section);
      }
    });
  }

  testWidgets('analytics shows server figures and reloads per range', (
    tester,
  ) async {
    await _desktop(tester);
    final analytics = _FakeAnalytics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(StreamController.broadcast()),
          analyticsService: analytics,
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('admin-nav-analytics')));
    await tester.pump();
    await tester.pump();

    expect(find.text('\$125.50'), findsOneWidget);
    expect(find.text('Pepperoni Pizza'), findsOneWidget);
    expect(find.text('HUNGRY10'), findsOneWidget);
    expect(find.text('Busiest from 7pm to 8pm'), findsOneWidget);
    expect(find.byType(ColumnChart), findsOneWidget);
    expect(find.text('Delivery · 72%'), findsOneWidget);
    expect(
      find.textContaining('more than the 7 days before', findRichText: true),
      findsOneWidget,
    );
    // Last 7 days = the 6 days before today, from midnight, until now.
    final (from, to) = analytics.ranges.single;
    final now = DateTime.now();
    expect(from, DateTime(now.year, now.month, now.day - 6));
    expect(to.difference(now).inMinutes.abs(), lessThan(2));

    await tester.tap(find.text('Last 30 days'));
    await tester.pump();
    await tester.pump();
    expect(analytics.ranges, hasLength(2));
    final problem = tester.takeException();
    expect(
      problem,
      isNull,
      reason: problem is FlutterError ? problem.toStringDeep() : '',
    );
  });

  testWidgets('order history searches and copies CSV', (tester) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(orders),
          analyticsService: _FakeAnalytics(),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('admin-nav-history')));
    await tester.pump();
    orders.add([
      _order('a', name: 'Ayesha'),
      _order('b', name: 'Bilal', status: 'cancelled'),
    ]);
    await tester.pump();
    await tester.pump();

    expect(find.text('HS-A'), findsOneWidget);
    expect(find.text('HS-B'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('history-search')),
      'bilal',
    );
    await tester.pump();
    expect(find.text('HS-A'), findsNothing);
    expect(find.text('HS-B'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('history-export')));
    await tester.pump();
    expect(copied, contains('HS-B'));
    expect(copied, isNot(contains('HS-A')));

    await tester.pump(const Duration(seconds: 6));
  });

  test('CSV quotes commas and quotes', () {
    final csv = ordersToCsv([_order('x', name: 'Doe, "J"')]);
    expect(csv.split('\n').first, startsWith('Order,Placed,Status'));
    expect(csv, contains('"Doe, ""J"""'));
  });

  test('money has thousands separators', () {
    expect(usd(4812.3), '\$4,812.30');
    expect(usd(1234567), '\$1,234,567.00');
    expect(usd(9.5), '\$9.50');
  });

  test('axis maximum rounds up to a clean number', () {
    expect(niceAxisMax(0), 1);
    expect(niceAxisMax(87), 100);
    expect(niceAxisMax(130), 200);
    expect(niceAxisMax(2100), 2500);
  });
}
