import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../services/menu_availability.dart';

/// Rebuilds when the manager switches this item off or on.
class SoldOutBuilder extends StatelessWidget {
  const SoldOutBuilder({
    super.key,
    required this.menuItemId,
    required this.builder,
  });

  final String menuItemId;
  final Widget Function(BuildContext context, bool soldOut) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: MenuAvailability.soldOut,
    builder: (context, soldOut, _) =>
        builder(context, soldOut.contains(menuItemId)),
  );
}

/// Fades a food picture and labels it while the item is sold out.
class SoldOutPicture extends StatelessWidget {
  const SoldOutPicture({
    super.key,
    required this.menuItemId,
    required this.child,
  });

  final String menuItemId;
  final Widget child;

  @override
  Widget build(BuildContext context) => SoldOutBuilder(
    menuItemId: menuItemId,
    builder: (context, soldOut) => Stack(
      fit: StackFit.passthrough,
      alignment: Alignment.center,
      children: [
        Opacity(opacity: soldOut ? .38 : 1, child: child),
        if (soldOut) const SoldOutLabel(),
      ],
    ),
  );
}

class SoldOutLabel extends StatelessWidget {
  const SoldOutLabel({super.key});

  @override
  Widget build(BuildContext context) => Center(
    widthFactor: 1,
    heightFactor: 1,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.dark,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          'Sold out',
          maxLines: 1,
          style: TextStyle(
            color: Colors.white,
            fontSize: 11,
            height: 1.1,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}
