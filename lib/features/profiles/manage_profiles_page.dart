import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import 'profile_widgets.dart';

/// Add, edit and delete profiles. Reached from the profile switcher and
/// the "Who's watching?" picker.
class ManageProfilesPage extends ConsumerWidget {
  const ManageProfilesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(profilesProvider);
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    final gutter = context.gutter;
    final canAdd = s.profiles.length < ProfilesNotifier.maxProfiles;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
          SafeArea(
            child: ListView(
              padding: EdgeInsets.fromLTRB(gutter, Space.x4, gutter, Space.x12),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: GlassButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    onPressed: () =>
                        context.canPop() ? context.pop() : context.go('/home'),
                  ),
                ),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      children: [
                        const SizedBox(height: Space.x6),
                        const PageHeader(
                          title: 'Profiles',
                          subtitle:
                              'Each profile has its own Library, Continue watching, '
                              'Simkl account, recent searches, trailer sound and '
                              'track languages. Addons, TorBox and indexers are shared.',
                          showProfile: false,
                        ),
                        const SizedBox(height: Space.x8),
                        for (final (i, p) in s.profiles.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Space.x3),
                            child: _ProfileCard(
                              profile: p,
                              current: p.id == s.currentId,
                              canDelete: s.profiles.length > 1,
                            ),
                          ).animate().fadeIn(
                            delay: (40 * i).ms,
                            duration: Motion.slow,
                          ),
                        const SizedBox(height: Space.x3),
                        if (canAdd)
                          GlowButton(
                            icon: Icons.add_rounded,
                            label: 'Add profile',
                            onPressed: () async {
                              final draft = await showProfileEditor(
                                context,
                                Profile(
                                  id: '',
                                  name: '',
                                  color:
                                      s.profiles.length %
                                      ProfileColors.all.length,
                                ),
                              );
                              if (draft == null) return;
                              ref
                                  .read(profilesProvider.notifier)
                                  .add(
                                    draft.name,
                                    color: draft.color,
                                    pin: draft.pin,
                                  );
                            },
                          )
                        else
                          Text(
                            'You can have up to '
                            '${ProfilesNotifier.maxProfiles} profiles.',
                            style: AppText.footnote,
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
    );
  }
}

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard({
    required this.profile,
    required this.current,
    required this.canDelete,
  });
  final Profile profile;
  final bool current;
  final bool canDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(profilesProvider.notifier);
    return Glass(
      radius: Radii.lg,
      opacity: current ? 0.1 : 0.06,
      glow: current ? ProfileColors.of(profile.color).last : null,
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        children: [
          ProfileAvatar(profile: profile, size: 56, glow: current ? 0.7 : 0),
          const SizedBox(width: Space.x4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.title3,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (current) 'Watching now',
                    if (profile.locked) 'PIN on',
                  ].join(' · '),
                  style: AppText.footnote,
                ),
              ],
            ),
          ),
          if (!current)
            Padding(
              padding: const EdgeInsets.only(left: Space.x2),
              child: GlassButton(
                icon: Icons.play_arrow_rounded,
                tooltip: 'Switch to ${profile.name}',
                onPressed: () => switchToProfile(context, ref, profile),
              ),
            ),
          const SizedBox(width: Space.x2),
          GlassButton(
            icon: Icons.edit_rounded,
            tooltip: 'Edit ${profile.name}',
            onPressed: () async {
              if (profile.locked && !await askProfilePin(context, profile)) {
                return;
              }
              if (!context.mounted) return;
              final edited = await showProfileEditor(context, profile);
              if (edited != null) notifier.update(edited);
            },
          ),
          if (canDelete) ...[
            const SizedBox(width: Space.x2),
            GlassButton(
              icon: Icons.delete_outline_rounded,
              tooltip: 'Delete ${profile.name}',
              onPressed: () async {
                if (profile.locked && !await askProfilePin(context, profile)) {
                  return;
                }
                if (!context.mounted) return;
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('Delete ${profile.name}?'),
                    content: const Text(
                      "This removes the profile's Library, watch history "
                      'and Simkl sign-in from this device. It cannot be undone.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.pink,
                        ),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (ok == true) await notifier.delete(profile.id);
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Edits a profile's name, colour and PIN. Returns the edited profile, or
/// null when cancelled. [profile] with an empty id means a new profile.
Future<Profile?> showProfileEditor(BuildContext context, Profile profile) =>
    showDialog<Profile>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => _ProfileEditor(profile: profile),
    );

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor({required this.profile});
  final Profile profile;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  late final _name = TextEditingController(text: widget.profile.name);
  late int _color = widget.profile.color;
  late String? _pin = widget.profile.pin;

  bool get _isNew => widget.profile.id.isEmpty;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      widget.profile.copyWith(
        name: name,
        color: _color,
        pin: _pin,
        clearPin: _pin == null,
      ),
    );
  }

  Future<void> _togglePin(bool on) async {
    if (!on) return setState(() => _pin = null);
    final pin = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => const PinDialog(title: 'Choose a 4-digit PIN'),
    );
    if (pin != null && pin.length == 4) setState(() => _pin = pin);
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.profile.copyWith(
      name: _name.text.isEmpty ? '?' : _name.text,
      color: _color,
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Glass(
            radius: Radii.xl,
            opacity: 0.12,
            glow: ProfileColors.of(_color).last,
            padding: const EdgeInsets.all(Space.x6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ProfileAvatar(profile: preview, size: 88, glow: 1),
                ),
                const SizedBox(height: Space.x5),
                Text(
                  _isNew ? 'New profile' : 'Edit profile',
                  textAlign: TextAlign.center,
                  style: AppText.title3,
                ),
                const SizedBox(height: Space.x4),
                TextField(
                  controller: _name,
                  autofocus: _isNew,
                  maxLength: 24,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    counterText: '',
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: Space.x5),
                Text('COLOUR', style: AppText.eyebrow),
                const SizedBox(height: Space.x3),
                Wrap(
                  spacing: Space.x3,
                  runSpacing: Space.x3,
                  children: [
                    for (var i = 0; i < ProfileColors.all.length; i++)
                      _Swatch(
                        index: i,
                        selected: i == _color,
                        onTap: () => setState(() => _color = i),
                      ),
                  ],
                ),
                const SizedBox(height: Space.x4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Require a PIN'),
                  subtitle: const Text('Asked when switching to this profile'),
                  value: _pin != null,
                  onChanged: _togglePin,
                ),
                const SizedBox(height: Space.x4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: Space.x2),
                    GlowButton(
                      label: _isNew ? 'Add' : 'Save',
                      onPressed: _name.text.trim().isEmpty ? null : _save,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.index,
    required this.selected,
    required this.onTap,
  });
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ProfileColors.of(index);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Colour ${index + 1}',
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: AnimatedContainer(
          duration: Motion.fast,
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: colors),
            border: Border.all(
              color: selected ? Colors.white : Colors.transparent,
              width: 2,
            ),
            boxShadow: [
              if (selected)
                BoxShadow(
                  color: colors.last.withValues(alpha: 0.7),
                  blurRadius: 14,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
