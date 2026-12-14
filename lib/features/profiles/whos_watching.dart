import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../widgets/effects.dart';
import 'profile_avatar.dart';

/// Full-screen "Who's watching?" picker. Sits above the whole app (the
/// app keeps its state underneath, with tickers and trailers paused).
class WhosWatching extends ConsumerStatefulWidget {
  const WhosWatching({super.key});

  @override
  ConsumerState<WhosWatching> createState() => _WhosWatchingState();
}

class _WhosWatchingState extends ConsumerState<WhosWatching> {
  /// The locked profile whose PIN is being entered.
  Profile? _pinFor;

  void _pick(Profile p) {
    if (p.locked && !(_isCurrent(p) && _switching)) {
      setState(() => _pinFor = p);
      return;
    }
    _enter(p);
  }

  bool get _switching => ref.read(profileGateProvider) == ProfileGate.switching;

  bool _isCurrent(Profile p) => ref.read(currentProfileIdProvider) == p.id;

  void _enter(Profile p) {
    ref.read(profilesProvider.notifier).select(p.id);
    ref.read(profileGateProvider.notifier).close();
  }

  @override
  Widget build(BuildContext context) {
    final profiles = ref.watch(profilesProvider).profiles;
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    final switching = ref.watch(profileGateProvider) == ProfileGate.switching;
    final wide = context.isWide;
    final pin = _pinFor;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (pin != null) {
            setState(() => _pinFor = null);
          } else if (switching) {
            ref.read(profileGateProvider.notifier).close();
          }
        },
      },
      child: Material(
        color: AppColors.background,
        child: Stack(
          children: [
            Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
            Positioned.fill(
              child: SafeArea(
                child: AnimatedSwitcher(
                  duration: Motion.slow,
                  switchInCurve: Motion.emphasized,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.96, end: 1.0).animate(a),
                      child: child,
                    ),
                  ),
                  child: pin == null
                      ? _Grid(
                          key: const ValueKey('grid'),
                          profiles: profiles,
                          wide: wide,
                          onPick: _pick,
                        )
                      : _PinPad(
                          key: ValueKey('pin-${pin.id}'),
                          profile: pin,
                          onCancel: () => setState(() => _pinFor = null),
                          onUnlocked: () => _enter(pin),
                        ),
                ),
              ),
            ),
            if (switching && pin == null)
              Positioned(
                top: MediaQuery.paddingOf(context).top + Space.x4,
                right: context.gutter,
                child: GlassButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Back',
                  onPressed: () =>
                      ref.read(profileGateProvider.notifier).close(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({
    super.key,
    required this.profiles,
    required this.wide,
    required this.onPick,
  });

  final List<Profile> profiles;
  final bool wide;
  final ValueChanged<Profile> onPick;

  @override
  Widget build(BuildContext context) {
    final size = wide ? 128.0 : 88.0;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: context.gutter,
          vertical: Space.x8,
        ),
        child: FocusTraversalGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                    header: true,
                    child: Text(
                      "Who's watching?",
                      textAlign: TextAlign.center,
                      style: wide ? AppText.largeTitle : AppText.title1,
                    ),
                  )
                  .animate()
                  .fadeIn(duration: Motion.slow)
                  .moveY(begin: 10, end: 0),
              SizedBox(height: wide ? Space.x12 : Space.x8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: wide ? Space.x10 : Space.x6,
                runSpacing: Space.x8,
                children: [
                  for (final (i, p) in profiles.indexed)
                    _ProfileTile(
                          profile: p,
                          size: size,
                          autofocus: i == 0,
                          onTap: () => onPick(p),
                        )
                        .animate(delay: (60 * i).ms)
                        .fadeIn(duration: Motion.slow)
                        .scaleXY(begin: 0.9, end: 1, curve: Motion.emphasized),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileTile extends StatefulWidget {
  const _ProfileTile({
    required this.profile,
    required this.size,
    required this.onTap,
    this.autofocus = false,
  });

  final Profile profile;
  final double size;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<_ProfileTile> createState() => _ProfileTileState();
}

class _ProfileTileState extends State<_ProfileTile> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    return Semantics(
      button: true,
      label: p.locked ? '${p.name}, PIN required' : p.name,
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
          child: AnimatedScale(
            scale: _hot ? 1.08 : 1,
            duration: Motion.base,
            curve: Motion.emphasized,
            child: SizedBox(
              width: widget.size + 24,
              child: Column(
                children: [
                  ProfileAvatar(
                    profile: p,
                    size: widget.size,
                    lit: _hot,
                    badge: p.locked ? const _LockBadge() : null,
                  ),
                  const SizedBox(height: Space.x3),
                  AnimatedDefaultTextStyle(
                    duration: Motion.fast,
                    style: AppText.headline.copyWith(
                      color: _hot ? AppColors.label : AppColors.textDim,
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
      ),
    );
  }
}

class _LockBadge extends StatelessWidget {
  const _LockBadge();

  @override
  Widget build(BuildContext context) => Container(
    width: 26,
    height: 26,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: AppColors.surfaceHigher,
      border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
    ),
    child: const Icon(Icons.lock_rounded, size: 14, color: AppColors.label),
  );
}

/// Four-digit PIN entry: on-screen keypad for touch and TV remotes, and
/// the number keys on a keyboard. A wrong PIN shakes the dots.
class _PinPad extends StatefulWidget {
  const _PinPad({
    super.key,
    required this.profile,
    required this.onCancel,
    required this.onUnlocked,
  });

  final Profile profile;
  final VoidCallback onCancel;
  final VoidCallback onUnlocked;

  @override
  State<_PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<_PinPad> {
  final _focus = FocusNode(debugLabel: 'PIN pad');
  String _entered = '';
  int _shake = 0;
  bool _wrong = false;

  @override
  void initState() {
    super.initState();
    // Take keyboard focus once the switch animation has mounted us.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _digit(String d) {
    if (_entered.length >= 4) return;
    setState(() {
      _wrong = false;
      _entered += d;
    });
    if (_entered.length == 4) {
      if (_entered == widget.profile.pin) {
        widget.onUnlocked();
      } else {
        HapticFeedback.mediumImpact();
        setState(() {
          _wrong = true;
          _entered = '';
          _shake++;
        });
      }
    }
  }

  void _back() {
    if (_entered.isEmpty) return;
    setState(() => _entered = _entered.substring(0, _entered.length - 1));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final ch = e.character;
    if (ch != null && ch.length == 1 && '0123456789'.contains(ch)) {
      _digit(ch);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ProfileAvatar(profile: p, size: 84, lit: true),
              const SizedBox(height: Space.x4),
              Text('Enter PIN for ${p.name}', style: AppText.title3),
              const SizedBox(height: Space.x5),
              Semantics(
                liveRegion: true,
                label: _wrong
                    ? 'Wrong PIN, try again'
                    : '${_entered.length} of 4 digits entered',
                child:
                    Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < 4; i++)
                              AnimatedContainer(
                                duration: Motion.fast,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                ),
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i < _entered.length
                                      ? AppColors.label
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: _wrong
                                        ? AppColors.pink
                                        : AppColors.label.withValues(
                                            alpha: 0.6,
                                          ),
                                    width: 1.5,
                                  ),
                                  boxShadow: [
                                    if (i < _entered.length)
                                      BoxShadow(
                                        color: p.colors.first.withValues(
                                          alpha: 0.7,
                                        ),
                                        blurRadius: 12,
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        )
                        .animate(
                          key: ValueKey(_shake),
                          target: _shake == 0 ? 0 : 1,
                        )
                        .shakeX(hz: 6, amount: 6, duration: 360.ms),
              ),
              const SizedBox(height: Space.x2),
              SizedBox(
                height: 20,
                child: _wrong
                    ? Text(
                        'Wrong PIN',
                        style: AppText.footnote.copyWith(color: AppColors.pink),
                      )
                    : null,
              ),
              const SizedBox(height: Space.x4),
              FocusTraversalGroup(
                child: SizedBox(
                  width: 252,
                  child: Wrap(
                    spacing: Space.x3,
                    runSpacing: Space.x3,
                    children: [
                      for (final d in const [
                        '1', '2', '3', '4', '5', '6', '7', '8', '9', //
                      ])
                        _Key(label: d, onTap: () => _digit(d)),
                      _Key(
                        icon: Icons.close_rounded,
                        semantic: 'Cancel',
                        onTap: widget.onCancel,
                      ),
                      _Key(label: '0', onTap: () => _digit('0')),
                      _Key(
                        icon: Icons.backspace_outlined,
                        semantic: 'Delete digit',
                        onTap: _back,
                      ),
                    ],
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

class _Key extends StatefulWidget {
  const _Key({this.label, this.icon, this.semantic, required this.onTap});
  final String? label;
  final IconData? icon;
  final String? semantic;
  final VoidCallback onTap;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.semantic ?? widget.label,
    excludeSemantics: true,
    child: FocusableActionDetector(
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
          width: 76,
          height: 60,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.lg),
            color: _hot
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.06),
            border: Border.all(
              color: _hot
                  ? AppColors.ice.withValues(alpha: 0.6)
                  : Colors.white.withValues(alpha: 0.08),
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.ice.withValues(alpha: _hot ? 0.3 : 0),
                blurRadius: 18,
                spreadRadius: -4,
              ),
            ],
          ),
          child: widget.icon != null
              ? Icon(widget.icon, color: AppColors.label, size: 22)
              : Text(widget.label!, style: AppText.title2),
        ),
      ),
    ),
  );
}

/// Hosts [WhosWatching] above the app's navigator with an [Overlay] of
/// its own, so tooltips and other overlays inside it work.
class WhosWatchingHost extends StatefulWidget {
  const WhosWatchingHost({super.key});

  @override
  State<WhosWatchingHost> createState() => _WhosWatchingHostState();
}

class _WhosWatchingHostState extends State<WhosWatchingHost> {
  late final _entry = OverlayEntry(builder: (_) => const WhosWatching());

  @override
  void dispose() {
    _entry
      ..remove()
      ..dispose();
    super.dispose();
  }

  @override
  // Its own focus scope takes focus from the (now excluded) app, so the
  // first profile and the PIN pad get keyboard and D-pad focus.
  Widget build(BuildContext context) =>
      FocusScope(autofocus: true, child: Overlay(initialEntries: [_entry]));
}
