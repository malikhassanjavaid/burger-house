import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../home/data/sample_menu.dart';
import '../../kitchen/services/kitchen_service.dart';

/// Dashboard palette. The red is a step deeper than the mobile brand red so
/// white text on it stays readable.
abstract final class DashboardColors {
  static const red = Color(0xFFD81F32);
  static const redDeep = Color(0xFFB81226);
  static const redArea = Color(0xFFC41A2C);
  static const redLine = Color(0xFFE24A59);
  static const yellow = AppColors.brandYellow;
  static const ink = AppColors.dark;
  static const page = Color(0xFFF6F4F5);
  static const line = Color(0xFFEDE7E9);
  static const muted = Color(0xFF695F62);
  static const soft = Color(0xFFF3EEF0);
  static const blush = Color(0xFFFFF0F2);
  static const late = Color(0xFFC01227);
  static const green = Color(0xFF17703D);
}

/// The app theme without the extra letter spacing meant for phone text.
ThemeData dashboardTheme() {
  final base = AppTheme.light;
  TextStyle? plain(TextStyle? style) => style?.copyWith(letterSpacing: 0);
  final text = base.textTheme;
  return base.copyWith(
    textTheme: text.copyWith(
      bodyLarge: plain(text.bodyLarge),
      bodyMedium: plain(text.bodyMedium),
      bodySmall: plain(text.bodySmall),
      labelLarge: plain(text.labelLarge),
    ),
  );
}

/// Page margins, shared by every dashboard page.
const dashboardPagePadding = EdgeInsets.fromLTRB(28, 22, 28, 20);

/// Whether a page can show everything at once instead of scrolling.
bool fitsOneScreen(BoxConstraints page) =>
    page.maxWidth >= 1100 && page.maxHeight >= 800;

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "6:42 pm"
String clockTime(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${time.hour < 12 ? 'am' : 'pm'}';
}

/// "6pm"
String hourLabel(int hour) {
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h${hour % 24 < 12 ? 'am' : 'pm'}';
}

/// "Saturday 12 December, 6:42 pm"
String longDateTime(DateTime time) =>
    '${_weekdays[time.weekday - 1]} ${time.day} ${_months[time.month - 1]}, '
    '${clockTime(time)}';

String countOf(int count, String noun) =>
    '$count $noun${count == 1 ? '' : 's'}';

/// "8 min", "1 h 5 min" or "3 days"
String waitingFor(Duration waited) {
  final minutes = waited.inMinutes;
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return '$minutes min';
  if (waited.inHours < 24) return '${waited.inHours} h ${minutes % 60} min';
  return countOf(waited.inDays, 'day');
}

/// "Pepperoni Pizza, 2 Cola"
String itemsLine(KitchenOrder order) => order.items
    .map((i) => i.quantity > 1 ? '${i.quantity} ${i.name}' : i.name)
    .join(', ');

String paymentLabel(KitchenOrder order) {
  if (order.paymentStatus == 'refunded') return 'Card, refunded';
  if (order.paidByCard) {
    return order.paymentStatus == 'paid' ? 'Paid by card' : 'Card';
  }
  if (order.paymentStatus == 'paid') return 'Cash, collected';
  if (order.status == OrderStatuses.cancelled) return 'Cash, not collected';
  return 'Cash, to collect';
}

/// Finds an order by its number, customer name or phone.
bool orderMatches(KitchenOrder order, String search) {
  final query = search.trim().toLowerCase();
  if (query.isEmpty) return true;
  final digits = query.replaceAll(' ', '');
  return order.orderNumber.toLowerCase().contains(query) ||
      order.customerName.toLowerCase().contains(query) ||
      order.phone.replaceAll(' ', '').contains(digits);
}

/// "\$4,812.30"
String usd(num amount) {
  final [whole, cents] = amount.toStringAsFixed(2).split('.');
  final grouped = whole.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (match) => '${match[1]},',
  );
  return '\$$grouped.$cents';
}

String compactUsd(num dollars) {
  if (dollars >= 1000) {
    final thousands = dollars / 1000;
    return '\$${thousands.toStringAsFixed(thousands % 1 == 0 ? 0 : 1)}K';
  }
  return '\$${dollars.toStringAsFixed(dollars % 1 == 0 ? 0 : 2)}';
}

/// The logo artwork on its own: the file's empty margins are cropped so it
/// sits directly on the surface behind it.
class DashboardLogo extends StatelessWidget {
  const DashboardLogo({super.key, this.width = 124});

  final double width;

  @override
  Widget build(BuildContext context) {
    final imageWidth = width / .707;
    final imageHeight = imageWidth * .75;
    return SizedBox(
      width: width,
      height: imageHeight * .717,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: imageWidth,
          maxWidth: imageWidth,
          minHeight: imageHeight,
          maxHeight: imageHeight,
          child: Transform.translate(
            offset: Offset(-imageWidth * .155, -imageHeight * .115),
            child: Image.asset(
              'assets/images/hungry_spot_logo.webp',
              semanticLabel: 'Hungry Spot',
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ),
    );
  }
}

/// Page title with an optional second line and trailing controls.
class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 20,
      runSpacing: 14,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  color: DashboardColors.ink,
                  fontSize: 25,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.8,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                color: DashboardColors.muted,
                fontSize: 14,
              ),
            ),
          ],
        ),
        ?trailing,
      ],
    );
  }
}

class DashboardSearchField extends StatelessWidget {
  const DashboardSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    return SizedBox(
      width: 280,
      height: 42,
      child: TextField(
        controller: controller,
        onChanged: (_) => onChanged(),
        style: const TextStyle(fontSize: 14, color: DashboardColors.ink),
        decoration: InputDecoration(
          hintText: 'Search order, name or phone',
          hintStyle: const TextStyle(
            fontSize: 14,
            color: DashboardColors.muted,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 21,
            color: DashboardColors.muted,
          ),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
          contentPadding: EdgeInsets.zero,
          enabledBorder: border(DashboardColors.line),
          focusedBorder: border(DashboardColors.ink, 1.4),
        ),
      ),
    );
  }
}

/// One choice out of a few, shown side by side.
class DashboardSegments<T extends Object> extends StatelessWidget {
  const DashboardSegments({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelect,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) label;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DashboardColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final value in values)
            Semantics(
              button: true,
              selected: value == selected,
              child: Material(
                color: value == selected
                    ? DashboardColors.red
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  onTap: () => onSelect(value),
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      label(value),
                      style: TextStyle(
                        color: value == selected
                            ? Colors.white
                            : DashboardColors.muted,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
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

/// A white section with a title, used for every dashboard block.
class DashboardPanel extends StatelessWidget {
  const DashboardPanel({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(22, 18, 22, 16),
    this.gap = 16,
    this.fill = false,
  });

  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;
  final double gap;

  /// Stretches [child] over the height the panel is given.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DashboardColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title!,
                        style: const TextStyle(
                          color: DashboardColors.ink,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.2,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          style: const TextStyle(
                            color: DashboardColors.muted,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            SizedBox(height: gap),
          ],
          if (fill) Expanded(child: child) else child,
        ],
      ),
    );
  }
}

/// Two panels side by side on wide screens, stacked on narrow ones.
class DashboardColumns extends StatelessWidget {
  const DashboardColumns({
    super.key,
    required this.left,
    required this.right,
    this.rightWidth,
    this.breakpoint = 900,
  });

  final Widget left;
  final Widget right;

  /// Fixed width for the right column; equal halves when null.
  final double? rightWidth;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [left, const SizedBox(height: 18), right],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 18),
            if (rightWidth != null)
              SizedBox(width: rightWidth, child: right)
            else
              Expanded(child: right),
          ],
        );
      },
    );
  }
}

final _photoById = {
  for (final item in sampleMenu) item.id: item.displayAssetPath,
};
final _photoByName = {
  for (final item in sampleMenu) item.name: item.displayAssetPath,
};

/// The menu photo of an ordered item, found by id or name.
class FoodPhoto extends StatelessWidget {
  const FoodPhoto({super.key, this.menuItemId, this.name, this.size = 36});

  final String? menuItemId;
  final String? name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final path = _photoById[menuItemId] ?? _photoByName[name];
    final fallback = Icon(
      Icons.fastfood_rounded,
      size: size * .6,
      color: DashboardColors.muted,
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: path == null
            ? fallback
            : Image.asset(
                path,
                fit: BoxFit.contain,
                cacheWidth:
                    (size * MediaQuery.devicePixelRatioOf(context) * 1.5)
                        .round(),
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

/// Coloured label for an order's stage.
class StagePill extends StatelessWidget {
  const StagePill({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (status) {
      OrderStatuses.placed => (
        const Color(0xFFFFE6E9),
        const Color(0xFFA90F22),
      ),
      OrderStatuses.preparing => (
        const Color(0xFFFFF3C2),
        const Color(0xFF6B4E00),
      ),
      OrderStatuses.outForDelivery || OrderStatuses.readyForPickup => (
        const Color(0xFFE9E6E8),
        const Color(0xFF2B2527),
      ),
      OrderStatuses.delivered || OrderStatuses.collected => (
        const Color(0xFFDDF3E5),
        DashboardColors.green,
      ),
      _ => (DashboardColors.soft, DashboardColors.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        OrderStatuses.label(status),
        maxLines: 1,
        style: TextStyle(
          color: foreground,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Short next-step labels that fit a table button.
String nextStepLabel(String status) => switch (status) {
  OrderStatuses.preparing => 'Start preparing',
  OrderStatuses.outForDelivery => 'Send out',
  OrderStatuses.readyForPickup => 'Mark ready',
  OrderStatuses.delivered => 'Delivered',
  OrderStatuses.collected => 'Collected',
  _ => 'Update',
};

/// Moves an order to its next step. New orders get the red button; later
/// steps are quieter so the eye goes to what is waiting.
class NextStepButton extends StatelessWidget {
  const NextStepButton({
    super.key,
    required this.order,
    required this.updating,
    required this.onMove,
    this.large = false,
  });

  final KitchenOrder order;
  final bool updating;
  final ValueChanged<String> onMove;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final next = order.nextStatus;
    if (next == null) return const SizedBox.shrink();
    final urgent = large || order.status == OrderStatuses.placed;
    final background = urgent ? DashboardColors.red : DashboardColors.soft;
    final foreground = urgent ? Colors.white : DashboardColors.ink;
    return SizedBox(
      height: large ? 48 : 34,
      width: large ? double.infinity : 124,
      child: FilledButton(
        onPressed: updating ? null : () => onMove(next),
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: background,
          overlayColor: urgent ? Colors.white : DashboardColors.ink,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(large ? 12 : 10),
          ),
          textStyle: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: large ? 15 : 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: updating
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: foreground,
                ),
              )
            : Text(
                large ? OrderStatuses.actionLabel(next) : nextStepLabel(next),
                maxLines: 1,
              ),
      ),
    );
  }
}

/// Best sellers with a photo, one figure (sold or earned) and a comparison bar.
class BestSellers extends StatelessWidget {
  const BestSellers({super.key, required this.items});

  final List<
    ({String? id, String name, num value, String label, String tooltip})
  >
  items;

  @override
  Widget build(BuildContext context) {
    final most = items.fold<num>(1, (m, i) => i.value > m ? i.value : m);
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          Tooltip(
            message: items[i].tooltip,
            child: Padding(
              padding: EdgeInsets.only(top: i == 0 ? 2 : 20),
              child: Row(
                children: [
                  FoodPhoto(
                    menuItemId: items[i].id,
                    name: items[i].name,
                    size: 42,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                items[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: DashboardColors.ink,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              items[i].label,
                              style: const TextStyle(
                                color: DashboardColors.ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: SizedBox(
                            height: 6,
                            child: Stack(
                              children: [
                                const Positioned.fill(
                                  child: ColoredBox(
                                    color: DashboardColors.soft,
                                  ),
                                ),
                                FractionallySizedBox(
                                  widthFactor: items[i].value / most,
                                  heightFactor: 1,
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: DashboardColors.red,
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A quiet one-line message inside a panel.
class DashboardEmpty extends StatelessWidget {
  const DashboardEmpty(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Text(
        message,
        style: const TextStyle(
          color: DashboardColors.muted,
          fontSize: 14,
          height: 1.45,
        ),
      ),
    );
  }
}
