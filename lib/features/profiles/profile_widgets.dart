import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/theme.dart';
import '../../sync/simkl.dart';
import '../../widgets/effects.dart';

/// A round avatar: the profile's gradient with its initial, a glass rim and
/// an optional halo in the profile's own colour.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.profile,
    this.size = 42,
    this.glow = 0,
  });

  final Profile profile;
  final double size;

  /// 0 = no halo, 1 = full halo (focused or selected).
  final double glow;

  @override
  Widget build(BuildContext context) {
    final colors = ProfileColors.of(profile.color);
    return AnimatedContainer(
      duration: Motion.base,
      curve: Motion.emphasized,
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
          color: Colors.white.withValues(alpha: 0.18 + 0.5 * glow),
          width: size > 80 ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.55 * glow),
            blurRadius: size * 0.45,
            spreadRadius: size * 0.02,
          ),
          BoxShadow(
            color: colors.first.withValues(alpha: 0.35 * glow),
            blurRadius: size * 0.9,
            spreadRadius: -size * 0.1,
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
          height: 1,
          shadows: const [Shadow(color: Color(0x55000000), blurRadius: 8)],
        ),
      ),
    );
  }
}

/// The current profile's avatar as a button that opens the switcher. Shown
/// in the desktop toolbar and in page headers on phones. A small dot marks
/// a profile that syncs with Simkl.
class ProfileButton extends ConsumerStatefulWidget {
  const ProfileButton({super.key, this.size = 42});
  final double size;

  @override
  ConsumerState<ProfileButton> createState() => _ProfileButtonState();
}

class _ProfileButtonState extends ConsumerState<ProfileButton> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final simkl = ref.watch(simklProvider);
    final synced = simkl == null
        ? ''
        : ', synced with Simkl as ${simkl.user ?? 'Simkl'}';
    void open() => showProfileSwitcher(context);
    return Tooltip(
      message: 'Profile: ${profile.name}$synced',
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: 'Switch profile, current ${profile.name}',
        excludeSemantics: true,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (v) => setState(() => _hot = v),
          onShowFocusHighlight: (v) => setState(() => _hot = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => open(),
            ),
          },
          child: GestureDetector(
            onTap: open,
            child: AnimatedScale(
              scale: _hot ? 1.06 : 1,
              duration: Motion.fast,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ProfileAvatar(
                    profile: profile,
                    size: widget.size,
                    glow: _hot ? 1 : 0.25,
                  ),
                  if (simkl != null)
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: widget.size * 0.3,
                        height: widget.size * 0.3,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.green,
                          border: Border.all(
                            color: AppColors.background,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Switches to [profile], asking for its PIN first when it has one.
/// Returns whether the switch happened.
Future<bool> switchToProfile(
  BuildContext context,
  WidgetRef ref,
  Profile profile,
) async {
  if (profile.id == ref.read(currentProfileIdProvider)) return true;
  if (profile.locked) {
    final ok = await askProfilePin(context, profile);
    if (!ok) return false;
  }
  ref.read(profilesProvider.notifier).select(profile.id);
  return true;
}

/// A glass popover listing the profiles, with "Manage profiles" at the end.
/// Anchored under the toolbar on wide screens, a bottom panel on phones.
Future<void> showProfileSwitcher(BuildContext context) {
  final wide = context.isWide;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close profiles',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: Motion.base,
    pageBuilder: (ctx, _, _) {
      final top = MediaQuery.paddingOf(ctx).top;
      return SafeArea(
        child: Align(
          alignment: wide ? Alignment.topRight : Alignment.bottomCenter,
          child: Padding(
            padding: wide
                ? EdgeInsets.only(top: 76 - top + 4, right: ctx.gutter - 8)
                : const EdgeInsets.all(Space.x4),
            child: const _SwitcherPanel(),
          ),
        ),
      );
    },
    transitionBuilder: (_, a, _, child) {
      final c = CurvedAnimation(parent: a, curve: Motion.emphasized);
      return FadeTransition(
        opacity: c,
        child: ScaleTransition(
          alignment: wide ? Alignment.topRight : Alignment.bottomCenter,
          scale: Tween(begin: 0.94, end: 1.0).animate(c),
          child: child,
        ),
      );
    },
  );
}

class _SwitcherPanel extends ConsumerWidget {
  const _SwitcherPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(profilesProvider);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Glass(
        radius: Radii.xl,
        opacity: 0.1,
        glow: AppColors.indigo,
        padding: const EdgeInsets.symmetric(vertical: Space.x2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x5,
                Space.x3,
                Space.x5,
                Space.x2,
              ),
              child: Text('PROFILES', style: AppText.eyebrow),
            ),
            for (final (i, p) in s.profiles.indexed)
              _SwitcherRow(
                    profile: p,
                    current: p.id == s.currentId,
                    autofocus: p.id == s.currentId,
                    onTap: () async {
                      final nav = Navigator.of(context);
                      if (await switchToProfile(context, ref, p)) {
                        nav.pop();
                      }
                    },
                  )
                  .animate()
                  .fadeIn(delay: (30 * i).ms, duration: Motion.base)
                  .moveX(begin: 8, end: 0, curve: Motion.emphasized),
            const Divider(
              height: Space.x4,
              indent: Space.x5,
              endIndent: Space.x5,
            ),
            _SwitcherAction(
              icon: Icons.manage_accounts_rounded,
              label: 'Manage profiles',
              onTap: () {
                Navigator.of(context).pop();
                GoRouter.of(context).push('/profiles');
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitcherRow extends StatefulWidget {
  const _SwitcherRow({
    required this.profile,
    required this.current,
    required this.onTap,
    this.autofocus = false,
  });
  final Profile profile;
  final bool current;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  State<_SwitcherRow> createState() => _SwitcherRowState();
}

class _SwitcherRowState extends State<_SwitcherRow> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: widget.current,
    label: widget.profile.name,
    excludeSemantics: true,
    child: FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hot = v),
      onShowFocusHighlight: (v) => setState(() => _hot = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          margin: const EdgeInsets.symmetric(horizontal: Space.x2),
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x3,
            vertical: Space.x2,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.md),
            color: Colors.white.withValues(alpha: _hot ? 0.1 : 0),
          ),
          child: Row(
            children: [
              ProfileAvatar(
                profile: widget.profile,
                size: 36,
                glow: widget.current || _hot ? 0.8 : 0,
              ),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Text(
                  widget.profile.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.headline,
                ),
              ),
              if (widget.profile.locked)
                const Padding(
                  padding: EdgeInsets.only(left: Space.x2),
                  child: Icon(
                    Icons.lock_rounded,
                    size: 16,
                    color: AppColors.textDim,
                  ),
                ),
              if (widget.current)
                const Padding(
                  padding: EdgeInsets.only(left: Space.x2),
                  child: Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: AppColors.ice,
                    shadows: [Shadow(color: AppColors.ice, blurRadius: 10)],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SwitcherAction extends StatelessWidget {
  const _SwitcherAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.x2),
    child: ListTile(
      dense: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      leading: Icon(icon, color: AppColors.textDim),
      title: Text(label, style: AppText.callout),
      onTap: onTap,
    ),
  );
}

/// Asks for [profile]'s PIN. Returns true when it matches.
Future<bool> askProfilePin(BuildContext context, Profile profile) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (_) => PinDialog(
      title: 'Enter PIN for ${profile.name}',
      check: (v) => v == profile.pin,
    ),
  );
  return ok ?? false;
}

/// Four-dot PIN entry. With [check] it verifies and pops true; without it,
/// it pops the entered PIN (for setting one).
class PinDialog extends StatefulWidget {
  const PinDialog({super.key, required this.title, this.check});
  final String title;
  final bool Function(String pin)? check;

  @override
  State<PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<PinDialog> {
  final _c = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _changed(String v) {
    setState(() => _wrong = false);
    if (v.length < 4) return;
    final check = widget.check;
    if (check == null) {
      Navigator.of(context).pop(v);
    } else if (check(v)) {
      Navigator.of(context).pop(true);
    } else {
      HapticFeedback.heavyImpact();
      setState(() => _wrong = true);
      _c.clear();
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Glass(
        radius: Radii.xl,
        opacity: 0.12,
        glow: _wrong ? AppColors.pink : AppColors.indigo,
        padding: const EdgeInsets.all(Space.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_rounded, color: AppColors.ice, size: 28),
            const SizedBox(height: Space.x3),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: AppText.title3,
            ),
            const SizedBox(height: Space.x5),
            // The field is invisible; the dots show progress.
            Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: 0,
                  child: SizedBox(
                    width: 160,
                    child: TextField(
                      controller: _c,
                      autofocus: true,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: _changed,
                      decoration: const InputDecoration(counterText: ''),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: ValueListenableBuilder(
                    valueListenable: _c,
                    builder: (_, v, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 4; i++)
                          AnimatedContainer(
                            duration: Motion.fast,
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < v.text.length
                                  ? AppColors.ice
                                  : Colors.white.withValues(alpha: 0.12),
                              boxShadow: [
                                if (i < v.text.length)
                                  const BoxShadow(
                                    color: AppColors.ice,
                                    blurRadius: 10,
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.x3),
            AnimatedOpacity(
              opacity: _wrong ? 1 : 0,
              duration: Motion.fast,
              child: Text(
                'Wrong PIN, try again',
                style: AppText.footnote.copyWith(color: AppColors.pink),
              ),
            ),
            const SizedBox(height: Space.x2),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
}
