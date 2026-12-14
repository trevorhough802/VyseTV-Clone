import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/theme.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import 'profile_avatar.dart';

/// Add, rename, recolour, lock and delete profiles.
class ManageProfilesPage extends ConsumerWidget {
  const ManageProfilesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(profilesProvider);
    final canAdd = s.profiles.length < ProfilesNotifier.maxProfiles;
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground(animate: false)),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    context.gutter,
                    Space.x4,
                    context.gutter,
                    Space.x12,
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GlassButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Back',
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go('/home'),
                      ),
                    ),
                    const SizedBox(height: Space.x5),
                    const PageHeader(
                      title: 'Profiles',
                      subtitle:
                          'Each profile has its own library, Continue watching, '
                          'recent searches and Simkl account. Addons and '
                          'settings are shared.',
                    ),
                    const SizedBox(height: Space.x6),
                    for (final (i, p) in s.profiles.indexed)
                      Padding(
                            padding: const EdgeInsets.only(bottom: Space.x3),
                            child: _ProfileRow(
                              profile: p,
                              current: p.id == s.currentId,
                            ),
                          )
                          .animate(delay: (40 * i).ms)
                          .fadeIn()
                          .moveY(begin: 8, end: 0),
                    const SizedBox(height: Space.x3),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GlowButton(
                        icon: Icons.add_rounded,
                        label: canAdd
                            ? 'Add profile'
                            : 'Up to ${ProfilesNotifier.maxProfiles} profiles',
                        onPressed: canAdd
                            ? () => showProfileEditor(context, null)
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({required this.profile, required this.current});
  final Profile profile;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final details = [
      if (current) 'Watching now',
      if (profile.locked) 'PIN on',
    ].join(' · ');
    return Glass(
      radius: Radii.lg,
      opacity: 0.05,
      glow: current ? profile.colors.first : null,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Space.x4,
          vertical: Space.x2,
        ),
        leading: ProfileAvatar(profile: profile, size: 48),
        title: Text(
          profile.name,
          style: AppText.headline,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: details.isEmpty
            ? null
            : Text(details, style: AppText.footnote),
        trailing: const Icon(Icons.edit_rounded, color: AppColors.textDim),
        onTap: () => showProfileEditor(context, profile),
      ),
    );
  }
}

/// Edits [profile], or creates a new one when it's null.
Future<void> showProfileEditor(BuildContext context, Profile? profile) =>
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => _EditorDialog(profile: profile),
    );

class _EditorDialog extends ConsumerStatefulWidget {
  const _EditorDialog({required this.profile});
  final Profile? profile;

  @override
  ConsumerState<_EditorDialog> createState() => _EditorDialogState();
}

class _EditorDialogState extends ConsumerState<_EditorDialog> {
  late final _name = TextEditingController(text: widget.profile?.name ?? '');
  late final _pin = TextEditingController(text: widget.profile?.pin ?? '');
  late int _palette =
      widget.profile?.palette ??
      ref.read(profilesProvider).profiles.length % profilePalettes.length;
  bool _confirmDelete = false;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  String? get _pinError {
    final v = _pin.text;
    if (v.isEmpty || RegExp(r'^\d{4}$').hasMatch(v)) return null;
    return 'Use 4 digits, or leave empty for no PIN';
  }

  bool get _valid => _name.text.trim().isNotEmpty && _pinError == null;

  void _save() {
    if (!_valid) return;
    final n = ref.read(profilesProvider.notifier);
    final pin = _pin.text;
    final existing = widget.profile;
    if (existing == null) {
      final added = n.add(_name.text, palette: _palette);
      if (added != null && pin.isNotEmpty) n.update(added.copyWith(pin: pin));
    } else {
      n.update(
        existing.copyWith(
          name: _name.text.trim(),
          palette: _palette,
          pin: pin.isEmpty ? null : pin,
          clearPin: pin.isEmpty,
        ),
      );
    }
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    if (!_confirmDelete) {
      setState(() => _confirmDelete = true);
      return;
    }
    final nav = Navigator.of(context);
    await ref.read(profilesProvider.notifier).delete(widget.profile!.id);
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.profile;
    final count = ref.watch(profilesProvider.select((s) => s.profiles.length));
    final preview = Profile(
      id: existing?.id ?? 'new',
      name: _name.text.isEmpty ? '?' : _name.text,
      palette: _palette,
    );
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ProfileAvatar(profile: preview, size: 84, lit: true),
              ),
              const SizedBox(height: Space.x4),
              Text(
                existing == null ? 'New profile' : 'Edit profile',
                textAlign: TextAlign.center,
                style: AppText.title2,
              ),
              const SizedBox(height: Space.x5),
              TextField(
                controller: _name,
                autofocus: existing == null,
                maxLength: 20,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: Space.x4),
              Text('Colour', style: AppText.subhead),
              const SizedBox(height: Space.x2),
              Wrap(
                spacing: Space.x3,
                runSpacing: Space.x2,
                children: [
                  for (var i = 0; i < profilePalettes.length; i++)
                    _Swatch(
                      colors: profilePalettes[i],
                      selected: i == _palette,
                      index: i,
                      onTap: () => setState(() => _palette = i),
                    ),
                ],
              ),
              const SizedBox(height: Space.x4),
              TextField(
                controller: _pin,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'PIN (optional)',
                  helperText: "Asked for in Who's watching",
                  errorText: _pinError,
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: Space.x6),
              Row(
                children: [
                  if (existing != null && count > 1)
                    TextButton(
                      onPressed: _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.pink,
                      ),
                      child: Text(
                        _confirmDelete ? 'Delete with its data?' : 'Delete',
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: Space.x2),
                  GlowButton(
                    label: existing == null ? 'Add' : 'Save',
                    onPressed: _valid ? _save : null,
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

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.colors,
    required this.selected,
    required this.index,
    required this.onTap,
  });

  final List<Color> colors;
  final bool selected;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: 'Colour ${index + 1}',
    excludeSemantics: true,
    child: InkResponse(
      onTap: onTap,
      radius: 22,
      child: AnimatedContainer(
        duration: Motion.fast,
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
          border: Border.all(
            color: selected
                ? Colors.white
                : Colors.white.withValues(alpha: 0.1),
            width: selected ? 2.5 : 1,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: colors.first.withValues(alpha: 0.6),
                blurRadius: 14,
              ),
          ],
        ),
      ),
    ),
  );
}
