import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shrinks the whole dashboard, like browser zoom, so the same one-screen
/// layout fits any laptop. Windows display scaling leaves a 15-inch laptop
/// with a viewport of only about 1280 × 570, far less than the design needs.
class DashboardScale extends StatelessWidget {
  const DashboardScale({super.key, required this.child});

  final Widget child;

  /// The space the one-screen layout is designed for.
  static const designWidth = 1440.0;
  static const designHeight = 850.0;

  /// Below this, text would be hard to read; pages scroll instead.
  static const smallest = .62;

  static double factorFor(Size size) {
    if (size.width < 700) return 1; // Phones get the normal scrolling layout.
    final fit = math.min(size.width / designWidth, size.height / designHeight);
    return fit.clamp(smallest, 1.0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final factor = factorFor(constraints.biggest);
      return _ScaleInfo(
        factor: factor,
        child: _Scaled(factor: factor, child: child),
      );
    },
  );
}

/// Shows [child] at normal size inside a [DashboardScale], for pages such as
/// sign-in that fit without shrinking.
class DashboardUnscaled extends StatelessWidget {
  const DashboardUnscaled({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final factor =
        context.dependOnInheritedWidgetOfExactType<_ScaleInfo>()?.factor ?? 1;
    return _Scaled(factor: 1 / factor, child: child);
  }
}

class _ScaleInfo extends InheritedWidget {
  const _ScaleInfo({required this.factor, required super.child});

  final double factor;

  @override
  bool updateShouldNotify(_ScaleInfo old) => old.factor != factor;
}

class _Scaled extends StatelessWidget {
  const _Scaled({required this.factor, required this.child});

  final double factor;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest / factor;
      final media = MediaQuery.of(context);
      return FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: media.copyWith(
              size: size,
              // Keeps photos sharp: they are decoded for the real pixels.
              devicePixelRatio: media.devicePixelRatio * factor,
            ),
            child: child,
          ),
        ),
      );
    },
  );
}
