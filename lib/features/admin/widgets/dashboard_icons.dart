import 'package:flutter/widgets.dart';

/// The line icons used in the sidebar, from Lucide (lucide.dev, ISC licence).
/// The font file holds only these eight; add more with Flutter's font-subset.
abstract final class DashboardIcons {
  static const _family = 'Lucide Dashboard';

  static const liveOrders = IconData(57793, fontFamily: _family);
  static const analytics = IconData(58019, fontFamily: _family);
  static const history = IconData(57845, fontFamily: _family);
  static const profile = IconData(58472, fontFamily: _family);
  static const camera = IconData(57444, fontFamily: _family);
  static const signOut = IconData(57614, fontFamily: _family);
  static const openMenu = IconData(57873, fontFamily: _family);
  static const remove = IconData(57742, fontFamily: _family);
}
