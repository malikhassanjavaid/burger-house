import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_pressable.dart';
import '../models/cart_item.dart';
import '../models/menu_item.dart';
import 'menu_cart_summary_bar.dart';
import 'menu_page_header.dart';
import 'sold_out.dart';

const _menuBackground = Colors.white;
const _menuBorder = Color(0xFFE4EAF0);
const _menuMuted = Color(0xFF737D8B);

class RestaurantMenuTab extends StatefulWidget {
  const RestaurantMenuTab({
    super.key,
    required this.controller,
    required this.searchFocusNode,
    required this.searchText,
    required this.selectedCategory,
    required this.items,
    required this.favourites,
    required this.onChanged,
    required this.onClear,
    required this.onCategorySelected,
    required this.onOpenItem,
    required this.onFavourite,
    required this.cartItems,
    required this.onBack,
    required this.onViewCart,
  });

  final TextEditingController controller;
  final FocusNode searchFocusNode;
  final String searchText;
  final String selectedCategory;
  final List<MenuItem> items;
  final Set<String> favourites;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final ValueChanged<String> onCategorySelected;
  final ValueChanged<MenuItem> onOpenItem;
  final ValueChanged<MenuItem> onFavourite;
  final List<CartItem> cartItems;
  final VoidCallback onBack;
  final VoidCallback onViewCart;

  @override
  State<RestaurantMenuTab> createState() => _RestaurantMenuTabState();

  static const categories = [
    'Burgers',
    'Pizzas',
    'Chicken',
    'Sides',
    'Wraps',
    'Drinks',
    'Desserts',
    'Deals',
  ];

  Widget _buildContent(
    BuildContext context, {
    required bool searchVisible,
    required VoidCallback onSearch,
    required VoidCallback onCloseSearch,
  }) {
    final searching = searchText.trim().isNotEmpty;
    final orderedCategories = <String>[
      selectedCategory,
      ...categories.where((category) => category != selectedCategory),
    ];
    final categorySections = orderedCategories
        .map(
          (category) => MapEntry(
            category,
            items.where((item) => item.category == category).toList(),
          ),
        )
        .where((section) => section.value.isNotEmpty)
        .toList();

    final cartItemCount = cartItems.fold<int>(
      0,
      (total, item) => total + item.quantity,
    );
    final cartTotal = cartItems.fold<double>(
      0,
      (total, item) => total + item.totalPrice,
    );

    return ColoredBox(
      color: _menuBackground,
      child: Column(
        children: [
          MenuPageHeader(onBack: onBack, onSearch: onSearch),
          Expanded(
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (searchVisible)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 0),
                      child: _MenuSearchField(
                        controller: controller,
                        focusNode: searchFocusNode,
                        onChanged: onChanged,
                        onClose: onCloseSearch,
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(height: searchVisible ? 22 : 20),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Categories',
                            style: AppTypography.sectionTitle,
                          ),
                        ),
                        if (searching)
                          TextButton(
                            onPressed: () {
                              controller.clear();
                              onClear();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.red,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text(
                              'Clear search',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 96,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      scrollDirection: Axis.horizontal,
                      itemCount: categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 13),
                      itemBuilder: (_, index) {
                        final category = categories[index];
                        return _MenuCategory(
                          label: category,
                          selected: !searching && category == selectedCategory,
                          assetPath: _categoryAsset(category),
                          onTap: () {
                            FocusScope.of(context).unfocus();
                            if (searching) {
                              controller.clear();
                              onClear();
                            }
                            onCategorySelected(category);
                          },
                        );
                      },
                    ),
                  ),
                ),
                if (searching && items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _NoMenuMatches(
                      searchText: searchText,
                      onClear: () {
                        controller.clear();
                        onClear();
                      },
                    ),
                  )
                else if (searching)
                  SliverToBoxAdapter(
                    child: _MenuHorizontalSection(
                      title: 'Search results',
                      description: 'Matches for "${searchText.trim()}"',
                      rowKey: 'menu-search-results',
                      items: items,
                      favourites: favourites,
                      onOpenItem: onOpenItem,
                      onFavourite: onFavourite,
                    ),
                  )
                else
                  for (final section in categorySections)
                    SliverToBoxAdapter(
                      child: _MenuHorizontalSection(
                        title: section.key,
                        description: _categoryDescription(section.key),
                        rowKey: 'menu-${section.key.toLowerCase()}',
                        items: section.value,
                        favourites: favourites,
                        onOpenItem: onOpenItem,
                        onFavourite: onFavourite,
                      ),
                    ),
                const SliverToBoxAdapter(child: SizedBox(height: 30)),
              ],
            ),
          ),
          if (cartItems.isNotEmpty)
            MenuCartSummaryBar(
              previewItem: cartItems.first,
              itemCount: cartItemCount,
              total: cartTotal,
              onViewCart: onViewCart,
            ),
        ],
      ),
    );
  }

  static String _categoryAsset(String category) {
    return switch (category) {
      'Burgers' => 'assets/images/beefburger-cutout.webp',
      'Pizzas' => 'assets/images/cheese_pizza-cutout.webp',
      'Chicken' => 'assets/images/Spicy_glazed_wings-cutout.webp',
      'Sides' => 'assets/images/fries-cutout.webp',
      'Wraps' => 'assets/images/chicken_wrap-cutout.webp',
      'Drinks' => 'assets/images/strawberry_frappe-cutout.webp',
      'Desserts' => 'assets/images/cheesecake_slice-cutout.webp',
      _ => 'assets/images/duo_deal-cutout.webp',
    };
  }

  static String _categoryDescription(String category) {
    return switch (category) {
      'Burgers' => 'Juicy signatures stacked fresh for you',
      'Pizzas' => 'Oven-hot favourites with generous toppings',
      'Chicken' => 'Crispy, glazed and made to share',
      'Sides' => 'The perfect extras for every meal',
      'Wraps' => 'Freshly wrapped, filling and full of flavour',
      'Drinks' => 'Cold classics, shakes and frappes',
      'Desserts' => 'A sweet finish to your Hungry Spot order',
      _ => 'More food, more value, one easy order',
    };
  }
}

class _RestaurantMenuTabState extends State<RestaurantMenuTab> {
  late bool _searchVisible;

  @override
  void initState() {
    super.initState();
    _searchVisible = widget.searchText.trim().isNotEmpty;
  }

  @override
  void didUpdateWidget(covariant RestaurantMenuTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_searchVisible && widget.searchText.trim().isNotEmpty) {
      _searchVisible = true;
    }
  }

  void _showSearch() {
    if (!_searchVisible) setState(() => _searchVisible = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.searchFocusNode.requestFocus();
    });
  }

  void _closeSearch() {
    widget.controller.clear();
    widget.onClear();
    widget.searchFocusNode.unfocus();
    if (_searchVisible) setState(() => _searchVisible = false);
  }

  @override
  Widget build(BuildContext context) {
    return widget._buildContent(
      context,
      searchVisible: _searchVisible,
      onSearch: _showSearch,
      onCloseSearch: _closeSearch,
    );
  }
}

const _compactCardPosterAspectRatio = 942 / 1672;
const _compactCardViewportHeight = 252.0;

double _compactMenuCardWidth(double availableWidth) {
  final targetWidth = math.min(availableWidth * .37, 140.0);
  final availableHeight = _compactCardViewportHeight - 20;
  return math.min(targetWidth, availableHeight * _compactCardPosterAspectRatio);
}

class _MenuHorizontalSection extends StatelessWidget {
  const _MenuHorizontalSection({
    required this.title,
    required this.description,
    required this.rowKey,
    required this.items,
    required this.favourites,
    required this.onOpenItem,
    required this.onFavourite,
  });

  final String title;
  final String description;
  final String rowKey;
  final List<MenuItem> items;
  final Set<String> favourites;
  final ValueChanged<MenuItem> onOpenItem;
  final ValueChanged<MenuItem> onFavourite;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = _compactMenuCardWidth(constraints.maxWidth);
        final cardHeight = cardWidth / .68;

        return Column(
          key: ValueKey('$rowKey-section'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 24, 18, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppTypography.sectionTitle.copyWith(
                            letterSpacing: -.35,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _menuMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                    style: const TextStyle(
                      color: _menuMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: cardHeight,
              child: ListView.separated(
                key: PageStorageKey<String>(rowKey),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                scrollDirection: Axis.horizontal,
                primary: false,
                physics: const ClampingScrollPhysics(),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return RepaintBoundary(
                    child: SizedBox(
                      key: ValueKey('$rowKey-${item.id}'),
                      width: cardWidth,
                      child: RestaurantMenuCard(
                        item: item,
                        favourite: favourites.contains(item.id),
                        onTap: () => onOpenItem(item),
                        onFavourite: () => onFavourite(item),
                        compact: true,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MenuSearchField extends StatelessWidget {
  const _MenuSearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _menuBorder),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF25344A).withValues(alpha: .07),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: (_) => FocusScope.of(context).unfocus(),
        textInputAction: TextInputAction.search,
        style: const TextStyle(
          color: AppColors.dark,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        decoration: InputDecoration(
          hintText: 'Search burgers, pizza, drinks...',
          hintStyle: const TextStyle(
            color: Color(0xFF929BA7),
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: AppColors.dark,
            size: 23,
          ),
          suffixIcon: IconButton(
            tooltip: 'Close search',
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 18),
        ),
      ),
    );
  }
}

class _MenuCategory extends StatelessWidget {
  const _MenuCategory({
    required this.label,
    required this.assetPath,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String assetPath;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final displayLabel = switch (label) {
      'Burgers' => 'Burger',
      'Pizzas' => 'Pizza',
      'Desserts' => 'Dessert',
      _ => label,
    };
    final feedbackOnTap = AppPressable.withFeedback(
      onTap,
      haptic: AppHaptic.selection,
    );

    return SizedBox(
      width: 66,
      child: AppPressable(
        child: InkWell(
          onTap: feedbackOnTap,
          borderRadius: BorderRadius.circular(34),
          splashColor: AppColors.red.withValues(alpha: .10),
          highlightColor: AppColors.red.withValues(alpha: .04),
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: 62,
                height: 62,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? AppColors.red : const Color(0xFFE9E9E9),
                    width: selected ? 1.7 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: selected
                          ? AppColors.red.withValues(alpha: .15)
                          : const Color(0x0F000000),
                      blurRadius: selected ? 12 : 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Image.asset(
                  assetPath,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                displayLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? AppColors.red : AppColors.dark,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RestaurantMenuCard extends StatelessWidget {
  const RestaurantMenuCard({
    required this.item,
    required this.favourite,
    required this.onTap,
    required this.onFavourite,
    this.compact = false,
    super.key,
  });

  final MenuItem item;
  final bool favourite;
  final VoidCallback onTap;
  final VoidCallback onFavourite;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final imageCacheWidth = compact
        ? (180 * MediaQuery.devicePixelRatioOf(context)).round()
        : null;
    final artwork = Image.asset(
      item.displayAssetPath,
      fit: BoxFit.contain,
      filterQuality: compact ? FilterQuality.medium : FilterQuality.high,
      cacheWidth: imageCacheWidth,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) =>
          Center(child: Text(item.emoji, style: const TextStyle(fontSize: 66))),
    );
    final openWithFeedback = AppPressable.withFeedback(
      onTap,
      haptic: AppHaptic.selection,
    );
    final favouriteWithFeedback = AppPressable.withFeedback(
      onFavourite,
      haptic: AppHaptic.light,
    );

    return AppPressable(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(23),
        child: InkWell(
          onTap: openWithFeedback,
          borderRadius: BorderRadius.circular(23),
          splashColor: AppColors.red.withValues(alpha: .10),
          highlightColor: AppColors.red.withValues(alpha: .04),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(23),
              border: Border.all(color: _menuBorder),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF25344A).withValues(alpha: .07),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: compact ? 10 : 12,
                  child: Container(
                    margin: EdgeInsets.all(compact ? 6 : 7),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(compact ? 15 : 18),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Padding(
                          padding: EdgeInsets.all(compact ? 7 : 9),
                          child: SoldOutPicture(
                            menuItemId: item.id,
                            child: compact
                                ? artwork
                                : Hero(
                                    tag: 'menu-art-${item.id}',
                                    child: artwork,
                                  ),
                          ),
                        ),
                        Positioned(
                          top: compact ? 5 : 7,
                          right: compact ? 5 : 7,
                          child: Material(
                            color: Colors.white,
                            shape: const CircleBorder(),
                            elevation: 2,
                            child: InkWell(
                              onTap: favouriteWithFeedback,
                              customBorder: const CircleBorder(),
                              splashColor: AppColors.red.withValues(alpha: .14),
                              child: SizedBox(
                                width: compact ? 28 : 32,
                                height: compact ? 28 : 32,
                                child: Icon(
                                  favourite
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: compact ? 16 : 18,
                                  color: favourite
                                      ? AppColors.red
                                      : AppColors.dark,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: compact ? 11 : 9,
                  child: Padding(
                    padding: compact
                        ? const EdgeInsets.fromLTRB(10, 5, 10, 7)
                        : const EdgeInsets.fromLTRB(13, 7, 13, 13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.dark,
                            fontSize: compact ? 12.5 : 15.5,
                            height: compact ? 1.08 : 1.12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.25,
                          ),
                        ),
                        SizedBox(height: compact ? 2 : 4),
                        Row(
                          children: [
                            Icon(
                              Icons.star_rounded,
                              color: Color(0xFFFFB313),
                              size: compact ? 13 : 15,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${item.rating}',
                              style: TextStyle(
                                color: _menuMuted,
                                fontSize: compact ? 9 : 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                formatUsd(item.price),
                                maxLines: 1,
                                style: TextStyle(
                                  color: AppColors.dark,
                                  fontSize: compact ? 14.5 : 18,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -.4,
                                ),
                              ),
                            ),
                            SizedBox(width: compact ? 3 : 5),
                            OutlinedButton(
                              onPressed: openWithFeedback,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.dark,
                                overlayColor: AppColors.red.withValues(
                                  alpha: .10,
                                ),
                                side: const BorderSide(
                                  color: AppColors.red,
                                  width: 1.5,
                                ),
                                minimumSize: Size(
                                  compact ? 54 : 64,
                                  compact ? 28 : 34,
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 6 : 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    compact ? 9 : 11,
                                  ),
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'VIEW',
                                    style: TextStyle(
                                      fontSize: compact ? 8 : 9,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: .25,
                                    ),
                                  ),
                                  SizedBox(width: compact ? 1 : 2),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    size: compact ? 12 : 14,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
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
}

class _NoMenuMatches extends StatelessWidget {
  const _NoMenuMatches({required this.searchText, required this.onClear});

  final String searchText;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 14, 30, 120),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.search_off_rounded,
                color: AppColors.red,
                size: 35,
              ),
            ),
            const SizedBox(height: 17),
            const Text(
              'No menu items found',
              style: TextStyle(
                color: AppColors.dark,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              'We could not find anything matching "${searchText.trim()}".',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _menuMuted,
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 15),
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(foregroundColor: AppColors.red),
              child: const Text(
                'Browse burgers',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
