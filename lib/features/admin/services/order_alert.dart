import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chime_stub.dart'
    if (dart.library.js_interop) 'chime_web.dart'
    as platform;

/// The bell that rings when a new order arrives.
class OrderAlert extends ChangeNotifier {
  OrderAlert({
    this._isReady = platform.chimeReady,
    this._unlock = platform.unlockChime,
    this._play = platform.playChime,
  });

  static const _key = 'dashboard_order_sound';

  final bool Function() _isReady;
  final Future<void> Function() _unlock;
  final void Function() _play;

  bool _on = true;
  bool _disposed = false;

  /// Whether the manager wants to hear new orders. On until switched off.
  bool get on => _on;

  /// After a page refresh the browser allows no sound until the first click.
  bool get ready => _isReady();

  Future<void> load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(_key);
      if (saved != null) _on = saved;
    } catch (_) {
      // Keep the sound on; that is the safer choice for a kitchen.
    }
    _changed();
  }

  /// Call on any click, so one click anywhere is enough.
  Future<void> unlock() async {
    if (ready) return;
    try {
      await _unlock();
    } catch (_) {
      // The browser still refuses; the button keeps saying so.
    }
    _changed();
  }

  void ring() {
    if (!_on || !ready) return;
    try {
      _play();
    } catch (_) {
      // The order is still shown on screen and in the tab title.
    }
  }

  /// Switches the sound on, playing it once so it can be checked, or off.
  Future<void> turn({required bool on}) async {
    _on = on;
    if (on) {
      await unlock();
      ring();
    }
    _changed();
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, on);
    } catch (_) {
      // The choice lasts until the page is closed.
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
