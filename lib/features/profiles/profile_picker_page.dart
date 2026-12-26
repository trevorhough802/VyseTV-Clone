import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../widgets/effects.dart';
import '../library/library_store.dart';

/// Round gradient avatar with the profile's initial.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.profile,
    this.size = 42,
    this.glow = 0,
  });

  final Profile profile;
  final double size;

  /// 0..1: how strongly the avatar's colour blooms around it.
  final double glow;

  @override
  Widget build(BuildContext context) {
    final colors = ProfilePalette.of(profile.color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12 + 0.5 * glow),
          width: size > 60 ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.55 * glow),
            blurRadius: size * 0.5,
            spreadRadius: size * 0.04,
          ),
        ],
      ),
      child: Text(
        profile.initial,
        style: TextStyle(
          fontFamily: 'InterDisplay',
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          shadows: const [Shadow(color: Color(0x40000000), blurRadius: 8)],
        ),
      ),
    );
  }
}

/// Asks for [p]'s PIN when it has one. Returns true when the profile may
/// be opened (no PIN, or the right PIN was entered).
Future<bool> confirmProfilePin(BuildContext context, Profile p) async {
  if (!p.locked) return true;
  final ok = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (_) => _PinDialog(profile: p),
  );
  return ok == true && context.mounted;
}

/// Full-screen "Who's watching?". At launch ([launch] true) it can't be
/// dismissed without choosing; opened from the toolbar it can. With
/// [manage] it opens straight into editing (from Settings → Profiles).
class ProfilePickerPage extends ConsumerStatefulWidget {
  const ProfilePickerPage({
    super.key,
    this.launch = false,
    this.manage = false,
  });

  final bool launch;
  final bool manage;

  @override
  ConsumerState<ProfilePickerPage> createState() => _ProfilePickerPageState();
}

class _ProfilePickerPageState extends ConsumerState<ProfilePickerPage> {
  late bool _managing = widget.manage;

  /// Asks for [p]'s PIN when it has one. The active profile only needs it
  /// at launch, so whoever is already watching isn't asked again.
  Future<bool> _unlock(Profile p) async {
    if (!p.locked) return true;
    if (!widget.launch && p.id == ref.read(currentProfileIdProvider)) {
      return true;
    }
    return await confirmProfilePin(context, p) && mounted;
  }

  Future<void> _choose(Profile p) async {
    if (_managing) return _edit(p);
    if (!await _unlock(p)) return;
    ref.read(profilesProvider.notifier).select(p.id);
    ref.read(profileChosenProvider.notifier).set();
    _close();
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  Future<void> _edit(Profile? p) async {
    // Editing can remove a PIN, so it needs the PIN too.
    if (p != null && !await _unlock(p)) return;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => ProfileEditorDialog(profile: p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(profilesProvider);
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    final compact = context.isCompact;
    final size = compact ? 96.0 : 132.0;
    final canAdd = state.profiles.length < ProfilesNotifier.maxProfiles;

    final tiles = <Widget>[
      for (final (i, p) in state.profiles.indexed)
        _ProfileTile(
              key: ValueKey(p.id),
              profile: p,
              size: size,
              current: p.id == state.currentId,
              managing: _managing,
              autofocus: p.id == state.currentId,
              onTap: () => _choose(p),
            )
            .animate(delay: (60 * i).ms)
            .fadeIn(duration: Motion.slow)
            .moveY(
              begin: 18,
              end: 0,
              curve: Motion.emphasized,
              duration: Motion.page,
            ),
      if (canAdd)
        _AddTile(size: size, onTap: () => _edit(null))
            .animate(delay: (60 * state.profiles.length).ms)
            .fadeIn(duration: Motion.slow),
    ];

    return PopScope(
      canPop: !widget.launch,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.gutter,
                    vertical: Space.x8,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          _managing ? 'Manage profiles' : 'Who’s watching?',
                          textAlign: TextAlign.center,
                          style: compact ? AppText.title1 : AppText.largeTitle,
                        ),
                      ).animate().fadeIn(duration: Motion.slow),
                      const SizedBox(height: Space.x10),
                      FocusTraversalGroup(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: compact ? Space.x6 : Space.x10,
                          runSpacing: Space.x8,
                          children: tiles,
                        ),
                      ),
                      const SizedBox(height: Space.x12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: Space.x3,
                        runSpacing: Space.x3,
                        children: [
                          GlassButton(
                            icon: _managing
                                ? Icons.check_rounded
                                : Icons.edit_outlined,
                            label: _managing ? 'Done' : 'Manage profiles',
                            active: _managing,
                            onPressed: () =>
                                setState(() => _managing = !_managing),
                          ),
                          if (!widget.launch)
                            GlassButton(
                              icon: Icons.close_rounded,
                              label: 'Close',
                              onPressed: _close,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileTile extends StatefulWidget {
  const _ProfileTile({
    super.key,
    required this.profile,
    required this.size,
    required this.current,
    required this.managing,
    required this.onTap,
    this.autofocus = false,
  });

  final Profile profile;
  final double size;
  final bool current;
  final bool managing;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  State<_ProfileTile> createState() => _ProfileTileState();
}

class _ProfileTileState extends State<_ProfileTile> {
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final lit = _hot || (widget.current && !widget.managing);
    return Semantics(
      button: true,
      selected: widget.current,
      label: widget.managing
          ? 'Edit ${p.name}'
          : '${p.name}${p.locked ? ', PIN protected' : ''}',
      excludeSemantics: true,
      child: FocusableActionDetector(
        autofocus: widget.autofocus,
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap(),
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: SizedBox(
            width: widget.size + 24,
            child: Column(
              children: [
                AnimatedScale(
                  scale: _hot ? 1.08 : 1,
                  duration: Motion.base,
                  curve: Motion.emphasized,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: _hot ? 1 : (lit ? 0.45 : 0)),
                        duration: Motion.base,
                        builder: (_, g, _) => ProfileAvatar(
                          profile: p,
                          size: widget.size,
                          glow: g,
                        ),
                      ),
                      if (widget.managing)
                        Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.4,
                                      ),
                                      blurRadius: 10,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.edit_rounded,
                                  color: Colors.black,
                                  size: 18,
                                ),
                              ),
                            )
                            .animate()
                            .fadeIn(duration: Motion.fast)
                            .scaleXY(
                              begin: 0.6,
                              end: 1,
                              curve: Motion.emphasized,
                            ),
                      if (p.locked && !widget.managing)
                        Positioned(
                          right: 2,
                          bottom: 2,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.7),
                              border: Border.all(color: AppColors.separator),
                            ),
                            child: const Icon(
                              Icons.lock_rounded,
                              size: 14,
                              color: AppColors.label,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.x3),
                AnimatedDefaultTextStyle(
                  duration: Motion.fast,
                  style: AppText.headline.copyWith(
                    color: lit ? AppColors.label : AppColors.textDim,
                  ),
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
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

class _AddTile extends StatefulWidget {
  const _AddTile({required this.size, required this.onTap});
  final double size;
  final VoidCallback onTap;

  @override
  State<_AddTile> createState() => _AddTileState();
}

class _AddTileState extends State<_AddTile> {
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Add profile',
    excludeSemantics: true,
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.size + 24,
          child: Column(
            children: [
              AnimatedContainer(
                duration: Motion.base,
                curve: Motion.emphasized,
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: _hot ? 0.12 : 0.05),
                  border: Border.all(
                    color: _hot
                        ? AppColors.ice.withValues(alpha: 0.7)
                        : AppColors.separator,
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.ice.withValues(alpha: _hot ? 0.35 : 0),
                      blurRadius: 30,
                    ),
                  ],
                ),
                child: Icon(
                  Icons.add_rounded,
                  size: widget.size * 0.36,
                  color: _hot ? AppColors.label : AppColors.textDim,
                ),
              ),
              const SizedBox(height: Space.x3),
              Text(
                'Add profile',
                style: AppText.headline.copyWith(
                  color: _hot ? AppColors.label : AppColors.textDim,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Asks for a profile's 4-digit PIN. Pops true when it matches.
class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.profile});
  final Profile profile;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _ctrl = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _changed(String v) {
    if (v.length < 4) {
      if (_wrong) setState(() => _wrong = false);
      return;
    }
    if (v == widget.profile.pin) {
      Navigator.of(context).pop(true);
    } else {
      HapticFeedback.mediumImpact();
      _ctrl.clear();
      setState(() => _wrong = true);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Glass(
        radius: Radii.xl,
        opacity: 0.1,
        glow: ProfilePalette.glow(widget.profile.color),
        padding: const EdgeInsets.all(Space.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ProfileAvatar(profile: widget.profile, size: 64, glow: 0.6),
            const SizedBox(height: Space.x4),
            Text('Enter PIN for ${widget.profile.name}', style: AppText.title3),
            const SizedBox(height: Space.x4),
            TextField(
              controller: _ctrl,
              autofocus: true,
              obscureText: true,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              maxLength: 4,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: AppText.title2.copyWith(letterSpacing: 12),
              decoration: InputDecoration(
                counterText: '',
                errorText: _wrong ? 'Wrong PIN, try again' : null,
              ),
              onChanged: _changed,
            ),
            const SizedBox(height: Space.x4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Adds a profile ([profile] null) or edits one: name, colour, PIN and
/// delete.
class ProfileEditorDialog extends ConsumerStatefulWidget {
  const ProfileEditorDialog({super.key, this.profile});
  final Profile? profile;

  @override
  ConsumerState<ProfileEditorDialog> createState() =>
      _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends ConsumerState<ProfileEditorDialog> {
  late final _name = TextEditingController(text: widget.profile?.name ?? '');
  late final _pin = TextEditingController(text: widget.profile?.pin ?? '');
  late int _color =
      widget.profile?.color ??
      ref.read(profilesProvider).profiles.length %
          ProfilePalette.gradients.length;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  bool get _pinValid => _pin.text.isEmpty || _pin.text.length == 4;

  void _save() {
    if (!_pinValid) return;
    final n = ref.read(profilesProvider.notifier);
    final existing = widget.profile;
    if (existing == null) {
      n.add(_name.text, color: _color, pin: _pin.text);
    } else {
      n.update(
        existing.copyWith(
          name: _name.text.trim().isEmpty ? existing.name : _name.text.trim(),
          color: _color,
          pin: _pin.text,
          clearPin: _pin.text.isEmpty,
        ),
      );
    }
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final p = widget.profile!;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete ${p.name}?'),
        content: const Text(
          'Their Library, Continue watching and Simkl sign-in on this '
          'device are removed. This can’t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text(
              'Delete',
              style: TextStyle(color: AppColors.pink),
            ),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final db = ref.read(databaseProvider);
    await ref
        .read(profilesProvider.notifier)
        .remove(
          p.id,
          onDeleteStores: (name) => stringMapStoreFactory.store(name).drop(db),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.profile;
    final preview = Profile(
      id: existing?.id ?? '_new',
      name: _name.text.isEmpty ? (existing?.name ?? 'New') : _name.text,
      color: _color,
    );
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Glass(
          radius: Radii.xl,
          opacity: 0.1,
          glow: ProfilePalette.glow(_color),
          padding: const EdgeInsets.all(Space.x6),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ProfileAvatar(profile: preview, size: 84, glow: 0.7),
                ),
                const SizedBox(height: Space.x4),
                Text(
                  existing == null ? 'Add profile' : 'Edit profile',
                  textAlign: TextAlign.center,
                  style: AppText.title3,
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
                Text('Colour', style: AppText.footnote),
                const SizedBox(height: Space.x2),
                Wrap(
                  spacing: Space.x3,
                  runSpacing: Space.x2,
                  children: [
                    for (var i = 0; i < ProfilePalette.gradients.length; i++)
                      Semantics(
                        button: true,
                        selected: i == _color,
                        label: 'Colour ${i + 1}',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => setState(() => _color = i),
                          child: AnimatedContainer(
                            duration: Motion.fast,
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: ProfilePalette.of(i),
                              ),
                              border: Border.all(
                                color: i == _color
                                    ? Colors.white
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Space.x4),
                TextField(
                  controller: _pin,
                  obscureText: true,
                  maxLength: 4,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'PIN (optional, 4 digits)',
                    counterText: '',
                    errorText: _pinValid ? null : 'Use exactly 4 digits',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Space.x6),
                Row(
                  children: [
                    if (existing != null && !existing.isDefault)
                      TextButton.icon(
                        onPressed: _delete,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.pink,
                        ),
                        label: const Text(
                          'Delete',
                          style: TextStyle(color: AppColors.pink),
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
                      onPressed: _pinValid ? _save : null,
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
