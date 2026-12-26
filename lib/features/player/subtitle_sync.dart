import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_io.dart';

import '../../core/profiles.dart';
import '../../core/theme.dart';
import '../../sources/models.dart';
import '../../widgets/effects.dart';
import '../history/history_store.dart';
import '../library/library_store.dart';

/// One press of − or +.
const subtitleStep = Duration(milliseconds: 100);

/// Long-pressing − or +.
const subtitleBigStep = Duration(seconds: 1);

/// The largest offset in either direction.
const subtitleMaxOffset = Duration(minutes: 2);

/// "+1.2 s", "−0.3 s" or "0.0 s". Positive shows subtitles later.
String subtitleOffsetLabel(Duration d) {
  final tenths = (d.inMilliseconds / 100).round();
  final sign = tenths > 0
      ? '+'
      : tenths < 0
      ? '−'
      : '';
  return '$sign${(tenths.abs() / 10).toStringAsFixed(1)} s';
}

/// The subtitle offset for the title being played, and the "line spoken /
/// line shown" matching that works it out from two taps.
///
/// All times are playback positions, so pausing between the taps, or
/// playing faster than normal, doesn't throw the result off.
class SubtitleSync {
  Duration _offset = Duration.zero;
  Duration? _spokenAt;
  Duration? _shownAt;
  Duration? _lineStart;

  /// How far subtitles are pushed back (negative: pulled forward).
  Duration get offset => _offset;
  bool get spokenMarked => _spokenAt != null;
  bool get shownMarked => _shownAt != null;

  /// A line this old is no longer what "Line shown" refers to.
  static const _lineMemory = Duration(seconds: 10);

  static Duration _clamp(Duration d) {
    if (d > subtitleMaxOffset) return subtitleMaxOffset;
    if (d < -subtitleMaxOffset) return -subtitleMaxOffset;
    return d;
  }

  /// Sets the offset and forgets half-finished matching, whose times were
  /// taken with the old offset.
  void set(Duration d) {
    _offset = _clamp(d);
    _spokenAt = null;
    _shownAt = null;
    _lineStart = null;
  }

  void nudge(Duration by) => set(_offset + by);

  /// A new subtitle line appeared at [position]. Pass null when the time it
  /// appeared says nothing about when it starts, such as after a seek into
  /// the middle of it.
  void lineAppeared(Duration? position) => _lineStart = position;

  /// The viewer hears the line. Returns true once the offset changed.
  bool markSpoken(Duration position) {
    _spokenAt = position;
    return _match();
  }

  /// The viewer sees the line. Uses the moment it really appeared when
  /// that is known, so a slow tap doesn't matter.
  bool markShown(Duration position) {
    final start = _lineStart;
    final age = start == null ? null : position - start;
    _shownAt = age != null && age >= Duration.zero && age <= _lineMemory
        ? start
        : position;
    return _match();
  }

  bool _match() {
    final spoken = _spokenAt, shown = _shownAt;
    if (spoken == null || shown == null) return false;
    set(_offset + (spoken - shown));
    return true;
  }
}

/// Remembers the subtitle offset per movie or episode.
class SubtitleOffsetStore {
  SubtitleOffsetStore(this._db, [String profileId = Profile.defaultId])
    : _store = StoreRef<String, int>(profileScoped(storeName, profileId));

  static const storeName = 'subtitle_offsets';

  final Database _db;
  final StoreRef<String, int> _store;

  String _key(StreamRequest r) =>
      WatchProgress.keyFor(r.item, r.season, r.episode);

  Future<Duration> get(StreamRequest r) async =>
      Duration(milliseconds: await _store.record(_key(r)).get(_db) ?? 0);

  Future<void> save(StreamRequest r, Duration offset) async {
    final record = _store.record(_key(r));
    if (offset == Duration.zero) {
      await record.delete(_db);
    } else {
      await record.put(_db, offset.inMilliseconds);
    }
  }
}

final subtitleOffsetStoreProvider = Provider<SubtitleOffsetStore>(
  (ref) => SubtitleOffsetStore(
    ref.watch(databaseProvider),
    ref.watch(currentProfileIdProvider),
  ),
);

/// Floating timing controls shown over the playing video, so each change
/// can be checked against the picture right away.
///
/// With a remote or keyboard: left/right on the offset pill adjusts it,
/// up/down moves between the pill and the buttons, back closes the panel.
class SubtitleTimingPanel extends StatefulWidget {
  const SubtitleTimingPanel({
    super.key,
    required this.sync,
    required this.onNudge,
    required this.onSpoken,
    required this.onShown,
    required this.onReset,
    required this.onClose,
  });
  final SubtitleSync sync;
  final ValueChanged<Duration> onNudge;
  final VoidCallback onSpoken;
  final VoidCallback onShown;
  final VoidCallback onReset;
  final VoidCallback onClose;

  @override
  State<SubtitleTimingPanel> createState() => _SubtitleTimingPanelState();
}

class _SubtitleTimingPanelState extends State<SubtitleTimingPanel> {
  final _scope = FocusScopeNode(debugLabel: 'Subtitle timing');
  final _pill = FocusNode(debugLabel: 'Subtitle offset');

  @override
  void initState() {
    super.initState();
    // Takes focus from the player page, so a remote works right away.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pill.requestFocus();
    });
  }

  @override
  void dispose() {
    _pill.dispose();
    _scope.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _pill.hasFocus ? widget.onNudge(-subtitleStep) : _scope.previousFocus();
      case LogicalKeyboardKey.arrowRight:
        _pill.hasFocus ? widget.onNudge(subtitleStep) : _scope.nextFocus();
      case LogicalKeyboardKey.arrowUp:
        _pill.requestFocus();
      case LogicalKeyboardKey.arrowDown:
        _scope.nextFocus();
      case LogicalKeyboardKey.escape:
      case LogicalKeyboardKey.goBack:
        widget.onClose();
      default:
        return KeyEventResult.ignored; // the player's own shortcuts
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sync;
    final hint = s.spokenMarked
        ? 'Now tap Line shown when you see that line.'
        : s.shownMarked
        ? 'Now tap Line spoken when you hear that line.'
        : 'Pick a line and tap both buttons, in the order they happen.';
    return FocusScope(
      node: _scope,
      onKeyEvent: _onKey,
      child: Glass(
        radius: Radii.xl,
        opacity: 0.12,
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: Space.x1),
                const Expanded(
                  child: Text('Subtitle timing', style: AppText.headline),
                ),
                if (s.offset != Duration.zero)
                  TextButton(
                    onPressed: () {
                      widget.onReset();
                      // This button is about to go away.
                      _pill.requestFocus();
                    },
                    child: const Text('Reset'),
                  ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: Space.x2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _StepButton(
                  icon: Icons.remove_rounded,
                  label: 'Show subtitles earlier (G)',
                  onStep: () => widget.onNudge(-subtitleStep),
                  onBigStep: () => widget.onNudge(-subtitleBigStep),
                ),
                const SizedBox(width: Space.x3),
                _OffsetPill(focusNode: _pill, offset: s.offset),
                const SizedBox(width: Space.x3),
                _StepButton(
                  icon: Icons.add_rounded,
                  label: 'Show subtitles later (H)',
                  onStep: () => widget.onNudge(subtitleStep),
                  onBigStep: () => widget.onNudge(subtitleBigStep),
                ),
              ],
            ),
            const SizedBox(height: Space.x4),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Space.x3,
              runSpacing: Space.x2,
              children: [
                GlassButton(
                  icon: s.spokenMarked
                      ? Icons.check_rounded
                      : Icons.hearing_rounded,
                  label: 'Line spoken',
                  active: s.spokenMarked,
                  onPressed: widget.onSpoken,
                ),
                GlassButton(
                  icon: s.shownMarked
                      ? Icons.check_rounded
                      : Icons.subtitles_rounded,
                  label: 'Line shown',
                  active: s.shownMarked,
                  onPressed: widget.onShown,
                ),
              ],
            ),
            const SizedBox(height: Space.x3),
            Text(hint, textAlign: TextAlign.center, style: AppText.footnote),
          ],
        ),
      ),
    );
  }
}

/// Tap for a small step, hold for a big one.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.label,
    required this.onStep,
    required this.onBigStep,
  });
  final IconData icon;
  final String label;
  final VoidCallback onStep;
  final VoidCallback onBigStep;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: Colors.white.withValues(alpha: 0.1),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onStep,
        onLongPress: () {
          HapticFeedback.selectionClick();
          onBigStep();
        },
        child: SizedBox.square(
          dimension: 48,
          child: Icon(icon, color: Colors.white),
        ),
      ),
    ),
  );
}

/// The current offset. Glows while subtitles are shifted, and takes
/// left/right from a remote while focused.
class _OffsetPill extends StatefulWidget {
  const _OffsetPill({required this.focusNode, required this.offset});
  final FocusNode focusNode;
  final Duration offset;

  @override
  State<_OffsetPill> createState() => _OffsetPillState();
}

class _OffsetPillState extends State<_OffsetPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.offset != Duration.zero;
    final label = subtitleOffsetLabel(widget.offset);
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (v) => setState(() => _focused = v),
      child: Semantics(
        liveRegion: true,
        label: 'Subtitle offset $label',
        child: ExcludeSemantics(
          child: AnimatedContainer(
            duration: Motion.base,
            curve: Motion.emphasized,
            width: 128,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _focused ? 0.18 : 0.08),
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(
                color: _focused
                    ? AppColors.ice
                    : Colors.white.withValues(alpha: 0.16),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.ice.withValues(alpha: on ? 0.4 : 0),
                  blurRadius: on ? 26 : 0,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: Text(
              label,
              style: AppText.title3.copyWith(
                color: on ? AppColors.ice : AppColors.label,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
