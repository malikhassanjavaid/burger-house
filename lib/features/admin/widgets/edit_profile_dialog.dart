import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/photo_picker.dart';
import '../services/staff_profile_service.dart';
import 'account_menu.dart';
import 'dashboard_icons.dart';
import 'dashboard_widgets.dart';

/// What to tell someone when choosing or saving a photo fails.
String photoProblem(Object error) => error is PhotoUnreadable
    ? 'That file can’t be opened as a photo. Try a JPG or PNG.'
    : 'The photo could not be saved. Check your internet and try again.';

typedef SaveProfile = Future<void> Function(String name, Uint8List? photo);

/// Edits the name and photo together. [onSave] stores them; the window stays
/// open with a message if that fails.
Future<void> showEditProfile(
  BuildContext context, {
  required StaffProfile profile,
  required PickPhoto pickPhoto,
  required SaveProfile onSave,
}) => showDialog<void>(
  context: context,
  barrierColor: const Color(0x66171315),
  builder: (_) => _EditProfileDialog(
    profile: profile,
    pickPhoto: pickPhoto,
    onSave: onSave,
  ),
);

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({
    required this.profile,
    required this.pickPhoto,
    required this.onSave,
  });

  final StaffProfile profile;
  final PickPhoto pickPhoto;
  final SaveProfile onSave;

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final _name = TextEditingController(text: widget.profile.name);
  late Uint8List? _photo = widget.profile.photo;
  bool _saving = false;
  String? _nameError;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final photo = await widget.pickPhoto();
      if (photo == null || !mounted) return;
      setState(() {
        _photo = photo;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = photoProblem(error));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    setState(() {
      _nameError = name.isEmpty ? 'Enter your name' : null;
      _error = null;
      _saving = name.isNotEmpty;
    });
    if (name.isEmpty) return;
    try {
      await widget.onSave(name, _photo);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'Your profile could not be saved. Check your internet and '
            'try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final photoButton = TextButton.styleFrom(
      foregroundColor: DashboardColors.redDeep,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      minimumSize: const Size(0, 40),
      textStyle: const TextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    const buttonText = TextStyle(
      fontFamily: 'Plus Jakarta Sans',
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
    );
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Edit profile',
                style: TextStyle(
                  color: DashboardColors.ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.4,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  ListenableBuilder(
                    listenable: _name,
                    builder: (_, _) => ProfileAvatar(
                      size: 84,
                      profile: StaffProfile.from(
                        name: _name.text,
                        email: widget.profile.email,
                        photo: _photo,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Wrap(
                      children: [
                        TextButton.icon(
                          key: const ValueKey('profile-pick-photo'),
                          onPressed: _saving ? null : _pick,
                          style: photoButton,
                          icon: const Icon(DashboardIcons.camera, size: 18),
                          label: Text(
                            _photo == null ? 'Add photo' : 'Change photo',
                          ),
                        ),
                        if (_photo != null)
                          TextButton.icon(
                            key: const ValueKey('profile-remove-photo'),
                            onPressed: _saving
                                ? null
                                : () => setState(() => _photo = null),
                            style: photoButton.copyWith(
                              foregroundColor: const WidgetStatePropertyAll(
                                DashboardColors.muted,
                              ),
                            ),
                            icon: const Icon(DashboardIcons.remove, size: 18),
                            label: const Text('Remove'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              TextField(
                key: const ValueKey('profile-name'),
                controller: _name,
                enabled: !_saving,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) => _save(),
                style: const TextStyle(
                  color: DashboardColors.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  labelText: 'Name',
                  helperText: 'Also shown in the Hungry Spot app',
                  errorText: _nameError,
                  counterText: '',
                ),
              ),
              if (widget.profile.email.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Signed in as ${widget.profile.email}',
                  style: const TextStyle(
                    color: DashboardColors.muted,
                    fontSize: 14,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: DashboardColors.late,
                      fontSize: 13.5,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      foregroundColor: DashboardColors.ink,
                      minimumSize: const Size(96, 44),
                      shape: buttonShape,
                      textStyle: buttonText,
                    ),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('profile-save'),
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: DashboardColors.red,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(120, 44),
                      shape: buttonShape,
                      textStyle: buttonText,
                    ),
                    child: Text(_saving ? 'Saving…' : 'Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
