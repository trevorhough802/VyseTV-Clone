import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/diagnostics.dart';
import '../../core/friendly_error.dart';
import '../../core/theme.dart';
import '../../sync/simkl.dart';
import '../../widgets/effects.dart';

/// Simkl account row: connect with a device code, or show who is signed in.
class SimklSection extends ConsumerWidget {
  const SimklSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(simklProvider);
    final notifier = ref.read(simklProvider.notifier);
    if (session != null) {
      final lib = ref.watch(simklLibraryProvider);
      final cw = ref.watch(simklPlaybackProvider);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _SimklMark(size: 40),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.user == null
                          ? 'Connected'
                          : 'Signed in as ${session.user}',
                      style: AppText.headline,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (lib.hasValue) '${lib.value!.length} in watchlist',
                        if (cw.hasValue) '${cw.value!.length} in progress',
                        if (lib.isLoading || cw.isLoading) 'Syncing…',
                        if (lib.hasError) 'Library sync failed',
                      ].join('  ·  '),
                      style: AppText.subhead,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Sync now',
                onPressed: () {
                  ref.invalidate(simklLibraryProvider);
                  ref.invalidate(simklPlaybackProvider);
                },
                icon: const Icon(Icons.sync_rounded),
              ),
              TextButton(
                onPressed: notifier.signOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
          const SizedBox(height: Space.x2),
          const Text(
            'Library and Continue watching now come from your Simkl account, '
            'and what you watch here is scrobbled to Simkl.',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
        ],
      );
    }
    final connect = FilledButton(
      onPressed: notifier.hasClientId ? () => showSimklSignIn(context) : null,
      child: const Text('Connect Simkl'),
    );
    const blurb = Text(
      'Track what you watch and keep your watchlist and progress in sync '
      'across devices.',
      style: TextStyle(color: AppColors.textDim, fontSize: 13),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const _SimklMark(size: 40),
            const SizedBox(width: Space.x3),
            const Expanded(child: blurb),
            if (!context.isCompact) ...[
              const SizedBox(width: Space.x3),
              connect,
            ],
          ],
        ),
        if (context.isCompact) ...[const SizedBox(height: Space.x3), connect],
        if (!notifier.hasClientId) ...[
          const SizedBox(height: Space.x2),
          const Text(
            'Add a Simkl client ID below to enable sign-in.',
            style: TextStyle(color: AppColors.textFaint, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _SimklMark extends StatelessWidget {
  const _SimklMark({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: ShapeDecoration(
      color: Colors.white,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
    ),
    alignment: Alignment.center,
    child: Text(
      'S',
      style: TextStyle(
        fontFamily: 'InterDisplay',
        fontWeight: FontWeight.w800,
        fontSize: size * 0.5,
        color: Colors.black,
      ),
    ),
  );
}

Future<void> showSimklSignIn(BuildContext context) => showDialog(
  context: context,
  barrierColor: Colors.black.withValues(alpha: 0.6),
  builder: (_) => const _SignInDialog(),
);

class _SignInDialog extends ConsumerStatefulWidget {
  const _SignInDialog();

  @override
  ConsumerState<_SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends ConsumerState<_SignInDialog> {
  SimklDeviceCode? _code;
  String? _error;
  Timer? _poll;
  DateTime? _deadline;
  Duration _interval = const Duration(seconds: 5);
  bool _done = false;

  /// Network hiccups in a row while polling. A dropped connection for a few
  /// seconds shouldn't throw away a code the user may be typing in right now.
  int _netFailures = 0;
  static const _maxNetFailures = 6;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    // "Try again" must not leave the previous code's poll running.
    _poll?.cancel();
    _done = false;
    _netFailures = 0;
    setState(() {
      _error = null;
      _code = null;
    });
    try {
      final api = ref.read(simklProvider.notifier).api;
      final code = await api.startDevice();
      if (!mounted) return;
      _interval = code.interval;
      _deadline = DateTime.now().add(code.expiresIn);
      setState(() => _code = code);
      _schedule();
    } catch (e) {
      if (mounted) setState(() => _error = describeError(e).message);
    }
  }

  void _schedule() {
    _poll?.cancel();
    _poll = Timer(_interval, _tick);
  }

  Future<void> _tick() async {
    final code = _code;
    if (!mounted || code == null || _done) return;
    if (DateTime.now().isAfter(_deadline!)) {
      setState(() => _error = 'The code expired. Start again.');
      return;
    }
    try {
      final notifier = ref.read(simklProvider.notifier);
      final session = await notifier.api.pollDevice(
        code.deviceCode,
        onSlowDown: () => _interval += const Duration(seconds: 5),
      );
      if (!mounted) return;
      _netFailures = 0;
      if (session == null) return _schedule();
      _done = true;
      await notifier.signedIn(session);
      if (mounted) Navigator.of(context).pop();
    } on SimklException catch (e) {
      if (mounted) setState(() => _error = '$e');
    } catch (e) {
      // Not an answer from Simkl (timeout, offline): keep polling, slower.
      if (!mounted) return;
      _netFailures++;
      diag.warn('Simkl', 'Sign-in poll failed ($_netFailures): $e');
      if (_netFailures >= _maxNetFailures) {
        setState(
          () => _error =
              "Can't reach Simkl. Check your connection and try "
              'again.',
        );
        return;
      }
      _interval += const Duration(seconds: 2);
      _schedule();
    }
  }

  void _copyCode(String userCode) {
    Clipboard.setData(ClipboardData(text: userCode));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Code copied')));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Glass(
          radius: Radii.xl,
          opacity: 0.12,
          padding: const EdgeInsets.all(Space.x8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _SimklMark(size: 56),
              const SizedBox(height: Space.x5),
              const Text('Connect Simkl', style: AppText.title2),
              const SizedBox(height: Space.x2),
              Text(
                'Go to simkl.com/pin on any device and enter this code.',
                textAlign: TextAlign.center,
                style: AppText.callout.copyWith(color: AppColors.textDim),
              ),
              const SizedBox(height: Space.x6),
              if (_error != null) ...[
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: AppText.callout.copyWith(color: AppColors.pink),
                ),
                const SizedBox(height: Space.x4),
                FilledButton(onPressed: _start, child: const Text('Try again')),
              ] else if (code == null)
                const Padding(
                  padding: EdgeInsets.all(Space.x6),
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else ...[
                Semantics(
                  button: true,
                  label:
                      'Code ${code.userCode.split('').join(' ')}. '
                      'Activate to copy',
                  excludeSemantics: true,
                  child: Tooltip(
                    message: 'Copy code',
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        // Keyboard and D-pad users can copy it too.
                        onTap: () => _copyCode(code.userCode),
                        borderRadius: BorderRadius.circular(Radii.lg),
                        focusColor: Colors.white.withValues(alpha: 0.10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Space.x6,
                            vertical: Space.x4,
                          ),
                          decoration: ShapeDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            shape: RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.circular(Radii.lg),
                              side: const BorderSide(color: AppColors.hairline),
                            ),
                          ),
                          child: Text(
                            code.userCode,
                            style: const TextStyle(
                              fontFamily: 'InterDisplay',
                              fontSize: 40,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 6,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ).animate().fadeIn().scaleXY(
                  begin: 0.92,
                  curve: Motion.emphasized,
                ),
                const SizedBox(height: Space.x5),
                GlowButton(
                  label: 'Open simkl.com/pin',
                  icon: Icons.open_in_new_rounded,
                  onPressed: () => launchUrl(
                    Uri.parse(
                      code.verificationUriComplete ?? code.verificationUri,
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                const SizedBox(height: Space.x4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    ),
                    const SizedBox(width: Space.x2),
                    Text('Waiting for approval…', style: AppText.footnote),
                  ],
                ),
              ],
              const SizedBox(height: Space.x4),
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
}
