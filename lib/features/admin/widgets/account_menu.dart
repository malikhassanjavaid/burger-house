import 'package:flutter/material.dart';

import '../services/staff_profile_service.dart';
import 'dashboard_icons.dart';
import 'dashboard_widgets.dart';

/// The manager's picture, or their initials until they add one.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.profile, this.size = 42});

  final StaffProfile profile;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = Container(
      width: size,
      height: size,
      color: DashboardColors.red,
      alignment: Alignment.center,
      child: Text(
        profile.initials,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * .36,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final photo = profile.photo;
    return ExcludeSemantics(
      child: ClipOval(
        child: photo == null
            ? initials
            : Image.memory(
                photo,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => initials,
              ),
      ),
    );
  }
}

/// The bottom of the sidebar: who is signed in. Clicking it opens a small
/// menu above it with the profile actions and sign out.
class AccountMenu extends StatefulWidget {
  const AccountMenu({
    super.key,
    required this.profile,
    required this.compact,
    required this.onEditProfile,
    required this.onChangePhoto,
    required this.onSignOut,
  });

  final StaffProfile profile;

  /// Only the picture fits; the name moves into the menu.
  final bool compact;
  final VoidCallback onEditProfile;
  final VoidCallback onChangePhoto;
  final VoidCallback onSignOut;

  @override
  State<AccountMenu> createState() => _AccountMenuState();
}

class _AccountMenuState extends State<AccountMenu> {
  final _menu = MenuController();
  final _button = FocusNode(debugLabel: 'Account menu');

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  void _choose(VoidCallback action) {
    _menu.close();
    action();
  }

  Widget _name() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        widget.profile.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: DashboardColors.ink,
          fontSize: 14.5,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
      ),
      const Text(
        'Manager',
        style: TextStyle(
          color: DashboardColors.muted,
          fontSize: 13,
          height: 1.35,
        ),
      ),
    ],
  );

  Widget _panel() => Material(
    color: Colors.white,
    elevation: 10,
    shadowColor: const Color(0x55171315),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: DashboardColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.compact) ...[
            Padding(padding: const EdgeInsets.all(11), child: _name()),
            const _MenuRule(),
          ],
          _MenuRow(
            key: const ValueKey('account-edit'),
            icon: DashboardIcons.profile,
            label: 'Edit profile',
            onTap: () => _choose(widget.onEditProfile),
          ),
          _MenuRow(
            key: const ValueKey('account-photo'),
            icon: DashboardIcons.camera,
            label: widget.profile.photo == null ? 'Add photo' : 'Change photo',
            onTap: () => _choose(widget.onChangePhoto),
          ),
          const _MenuRule(),
          _MenuRow(
            key: const ValueKey('account-sign-out'),
            icon: DashboardIcons.signOut,
            label: 'Sign out',
            strong: true,
            onTap: () => _choose(widget.onSignOut),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return RawMenuAnchor(
      controller: _menu,
      childFocusNode: _button,
      overlayBuilder: (context, info) => Positioned(
        left: info.anchorRect.left,
        bottom: info.overlaySize.height - info.anchorRect.top + 8,
        width: widget.compact ? 216 : info.anchorRect.width,
        child: TapRegion(
          groupId: info.tapRegionGroupId,
          onTapOutside: (_) => _menu.close(),
          child: _panel(),
        ),
      ),
      builder: (context, controller, _) => Semantics(
        button: true,
        expanded: controller.isOpen,
        label: 'Account menu, ${widget.profile.name}',
        child: Material(
          color: widget.compact ? Colors.transparent : DashboardColors.page,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: const ValueKey('account-menu'),
            focusNode: _button,
            hoverColor: DashboardColors.soft,
            focusColor: DashboardColors.soft,
            borderRadius: BorderRadius.circular(14),
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: ExcludeSemantics(
              child: Padding(
                padding: EdgeInsets.all(widget.compact ? 8 : 10),
                child: widget.compact
                    ? Center(
                        heightFactor: 1,
                        child: ProfileAvatar(profile: widget.profile),
                      )
                    : Row(
                        children: [
                          ProfileAvatar(profile: widget.profile),
                          const SizedBox(width: 11),
                          Expanded(child: _name()),
                          const SizedBox(width: 6),
                          const Icon(
                            DashboardIcons.openMenu,
                            size: 18,
                            color: DashboardColors.muted,
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRule extends StatelessWidget {
  const _MenuRule();

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 11, thickness: 1, color: DashboardColors.line);
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.strong = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final color = strong ? DashboardColors.redDeep : DashboardColors.ink;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        hoverColor: strong ? DashboardColors.blush : DashboardColors.page,
        focusColor: DashboardColors.soft,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: Row(
            children: [
              Icon(icon, size: 19, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 14.5,
                    fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
