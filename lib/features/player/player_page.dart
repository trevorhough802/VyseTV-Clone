import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/diagnostics.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_repository.dart';
import '../../platform/discord_presence.dart';
import '../../sources/models.dart';
import '../../sources/stremio_addons.dart';
import '../../sync/simkl.dart';
import '../../widgets/effects.dart';
import '../../widgets/player_controls.dart' show formatDuration;
import '../details/season_pick.dart';
import '../history/history_store.dart';
import '../settings/subtitle_style_section.dart';
import '../sources/source_picker.dart';
import 'player_engine.dart';
import 'player_input.dart';
import 'player_prefs.dart';
import 'seek_preview.dart';
import 'skip_button.dart';
import 'skip_segments.dart';
import 'subtitle_style.dart';
import 'subtitle_sync.dart';

bool get _isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Full-screen hardware-accelerated player with auto-hiding controls,
/// chapters, seek thumbnails, intro/credits skipping, track and subtitle
/// selection, speed, fit, resume and next episode.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, required this.stream});
  final PlayableStream stream;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  // Captured up front: Riverpod forbids `ref` once the page is unmounting,
  // and dispose must still save progress and stop playback.
  late final PlayerPrefs _prefs = ref.read(playerPrefsProvider);
  late final PlayerWarmup _warmup = ref.read(playerWarmupProvider);
  late final SharedPreferences _sharedPrefs = ref.read(sharedPrefsProvider);
  late final VolumeMemory _volume = VolumeMemory.fromPrefs(_sharedPrefs);
  final _seekRun = SeekAccumulator();
  Timer? _seekFlashTimer;

  /// A preloaded engine when the Sources panel already opened this stream
  /// in the background, otherwise the warm spare.
  late final ({PlayerEngine engine, bool prepared}) _taken = _warmup.take(
    widget.stream,
  );
  PlayerEngine get _engine => _taken.engine;
  Player get _player => _engine.player;
  VideoController get _video => _engine.video;

  /// mpv reports many recoverable problems as errors (a hardware decoder
  /// falling back to software, one failed subtitle or audio track, a
  /// dropped connection it reconnects). Only a stream that never starts
  /// counts as failed.
  final _errors = <String>[];
  Timer? _failTimer;
  bool _started = false;
  final _pageWatch = Stopwatch()..start();

  final _focus = FocusNode();
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _hideTimer;
  Timer? _saveTimer;

  bool _controlsVisible = true;
  bool _fullscreen = false;
  BoxFit _fit = BoxFit.contain;
  String? _error;
  String? _toast;
  Timer? _toastTimer;
  int? _seekFlash; // seconds jumped by the current run of presses
  List<ExternalSubtitle> _externalSubs = const [];
  bool _durationKnown = false;
  bool _closed = false;
  bool _nextStarted = false;

  // Chapters and skippable segments.
  List<Chapter> _chapters = const [];
  List<SkipSegment> _segments = const [];
  Stingers _stingers = const Stingers();
  SkipAction? _skip;
  final _autoSkipped = <String>{};
  String? _dismissedSkip;
  int _chapterIdx = -1;

  SeekPreview? _preview;
  Timer? _previewTimer;

  // Subtitles: mpv supplies the lines and applies the offset, the page
  // draws them.
  final _sync = SubtitleSync();
  List<String> _subLines = const [];
  bool _timingOpen = false;
  bool _offsetTouched = false;
  Duration _lastPosition = Duration.zero;

  /// Where the position or the offset last jumped, until a line appears
  /// from normal playback again.
  Duration? _jumpedTo;
  late final SubtitleOffsetStore _offsets = ref.read(
    subtitleOffsetStoreProvider,
  );

  late final HistoryStore _history = ref.read(historyStoreProvider);
  late final DiscordPresence _discord = ref.read(discordPresenceProvider);
  late final SimklScrobbler? _scrobbler = ref.read(simklConnectedProvider)
      ? SimklScrobbler(ref.read(simklProvider.notifier), _request)
      : null;
  late final ProviderContainer _container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  late final String _tmdbKey = ref.read(settingsProvider).tmdbKey;

  StreamRequest get _request => widget.stream.request;

  @override
  void initState() {
    super.initState();
    _prefs;
    _sharedPrefs;
    _volume;
    _taken;
    _history;
    _discord;
    _scrobbler;
    _container;
    _tmdbKey;
    _offsets;
    _subLines = _player.state.subtitle;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // Start at the level the viewer last used (a fresh engine is at 100).
    if (_volume.level != _player.state.volume) {
      _player.setVolume(_volume.level);
    }
    _subs
      ..add(
        _player.stream.error.listen((e) {
          _errors.add(e);
          diag.warn('Player', e);
          // A hard open failure: give it a moment, then report.
          if (!_started &&
              RegExp(
                'Failed to open|loading failed|No such file|403|404|Forbidden',
                caseSensitive: false,
              ).hasMatch(e)) {
            _failTimer?.cancel();
            _failTimer = Timer(const Duration(seconds: 6), _checkStarted);
          }
        }),
      )
      ..add(
        _player.stream.log.listen((l) {
          if (l.level == 'error' || l.level == 'fatal') {
            diag.warn('Player', '${l.prefix}: ${l.text}');
          }
        }),
      )
      ..add(_player.stream.position.listen(_onPosition))
      ..add(
        _player.stream.duration.listen((d) {
          if (d > Duration.zero) _onDuration();
        }),
      )
      ..add(
        _player.stream.tracks.listen((_) => _applyExternalSubtitleDefault()),
      )
      ..add(
        _player.stream.completed.listen((done) {
          if (done) {
            _saveProgress();
            _scrobbler?.stop(100);
            if (!mounted || _closed) return;
            setState(() => _controlsVisible = true);
            if (_prefs.autoNext && _nextEpisode != null) _goNext();
          }
        }),
      )
      ..add(
        _player.stream.playing.listen((playing) {
          if (mounted) setState(() {});
          _presence(force: true);
          if (_player.state.duration > Duration.zero) {
            _scrobbler?.playing(playing, _percent);
          }
        }),
      )
      ..add(_player.stream.volume.listen(_volume.noteChanged))
      ..add(_player.stream.subtitle.listen(_onSubtitle))
      ..add(
        _player.stream.buffering.listen((b) {
          // Re-sync the Discord progress bar after seeks finish buffering.
          if (!b) _presence(force: true);
        }),
      );
    _open();
    _restoreSubtitleOffset();
    // Nothing playing after this long means the stream really failed.
    _failTimer = Timer(const Duration(seconds: 45), _checkStarted);
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _saveProgress();
      _presence();
    });
    _poke();
    _loadExternalSubtitles();
  }

  Future<void> _open() async {
    final s = widget.stream;
    final uri = Uri.tryParse(s.url);
    if (_taken.prepared) {
      diag.log(
        'Player',
        'Using preloaded ${s.source.provider} stream (opened '
            '${elapsed(_engine.openWatch)} ago)',
      );
      await _player.play();
      // The background open may already know all of this.
      if (_player.state.duration > Duration.zero) _onDuration();
      if (_player.state.position > Duration.zero && _player.state.playing) {
        _onPosition(_player.state.position);
      }
      return;
    }
    // Start at the saved spot instead of opening at 0 and seeking.
    final saved = await _history.get(_request);
    final start = saved != null && saved.resumable ? saved.position : null;
    diag.log(
      'Player',
      'Opening ${s.source.provider} stream from ${uri?.host ?? '?'}'
          '${s.headers.isEmpty ? '' : ' with ${s.headers.length} headers'}'
          '${start == null ? '' : ' at ${formatDuration(start)}'}',
    );
    if (!mounted || _closed) return;
    await _engine.open(s, _prefs, start: start, play: true);
  }

  void _onPosition(Duration p) {
    final step = p - _lastPosition;
    if (step < Duration.zero || step > const Duration(milliseconds: 1500)) {
      _jumpedTo = p;
    }
    _lastPosition = p;
    if (!_started && p > Duration.zero && _player.state.playing) {
      _started = true;
      _failTimer?.cancel();
      diag.log('Player', 'Playing after ${elapsed(_pageWatch)}');
      _logDecoder();
      if (_error != null && mounted) setState(() => _error = null);
      if (_prefs.thumbnails) {
        _previewTimer = Timer(const Duration(seconds: 3), () {
          if (_closed || !mounted) return;
          setState(() => _preview = SeekPreview(widget.stream, _prefs));
          _preview!.start();
        });
      }
    }
    _updateSkip(p);
    final ci = chapterIndexAt(_chapters, p);
    if (ci != _chapterIdx && mounted) setState(() => _chapterIdx = ci);
  }

  Future<void> _logDecoder() async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      final hw = await p.getProperty('hwdec-current');
      final codec = await p.getProperty('video-codec');
      final w = _player.state.width, h = _player.state.height;
      diag.log(
        'Player',
        'Decoder: ${hw.isEmpty || hw == 'no' ? 'software' : 'hardware ($hw)'}'
            ' · $codec${w != null ? ' · ${w}x$h' : ''}',
      );
    } catch (_) {}
  }

  void _checkStarted() {
    if (_started || !mounted || _closed) return;
    final why = _errors.isEmpty ? 'The stream never started.' : _errors.last;
    diag.error('Player', 'Gave up after ${elapsed(_pageWatch)}: $why');
    setState(() => _error = why);
  }

  double get _percent {
    final s = _player.state;
    if (s.duration <= Duration.zero) return 0;
    return s.position.inMilliseconds / s.duration.inMilliseconds * 100;
  }

  Future<void> _onDuration() async {
    if (_durationKnown) return;
    _durationKnown = true;
    if (_player.state.playing) _scrobbler?.playing(true, _percent);
    final pos = _player.state.position;
    if (pos > const Duration(seconds: 10)) {
      // Opened at the saved spot.
      _showToast('Resumed from ${formatDuration(pos)}');
    } else if (_scrobbler != null) {
      // Nothing on this device: pick up where Simkl says the user paused.
      final remote = _container
          .read(simklPlaybackProvider)
          .value
          ?.where(
            (p) =>
                p.item.key == _request.item.key &&
                p.season == _request.season &&
                p.episode == _request.episode,
          )
          .firstOrNull;
      if (remote != null && remote.fraction > 0.01 && !remote.watched) {
        final target = _player.state.duration * remote.fraction;
        await _seekTo(target, exact: false);
        if (mounted) _showToast('Resumed from ${formatDuration(target)}');
      }
    }
    await _loadSegments();
  }

  Future<void> _loadSegments() async {
    final chapters = await readChapters(_player);
    if (!mounted || _closed) return;
    final fromChapters = segmentsFromChapters(chapters);
    setState(() {
      _chapters = chapters;
      _chapterIdx = chapterIndexAt(chapters, _player.state.position);
      _segments = fromChapters;
    });
    if (chapters.isNotEmpty) {
      diag.log(
        'Player',
        '${chapters.length} chapters'
            '${fromChapters.isEmpty ? '' : ', skippable: ${fromChapters.map((s) => s.kind.name).join(', ')}'}',
      );
    }
    final lookup = SegmentLookup();
    final duration = _player.state.duration;
    final results = await Future.wait([
      if (_prefs.onlineTimestamps) ...[
        lookup.theIntroDb(_request, duration),
        lookup.introDb(_request),
      ],
    ]);
    final stingers = await lookup.stingers(_request, _tmdbKey);
    if (!mounted || _closed) return;
    final merged = mergeSegments([fromChapters, ...results]);
    setState(() {
      _segments = merged;
      _stingers = stingers;
    });
    final online = merged.where((s) => s.source != 'chapters').toList();
    if (online.isNotEmpty || stingers.any) {
      diag.log(
        'Skip',
        [
          for (final s in online)
            '${s.kind.name} ${formatDuration(s.start)}'
                '-${s.end == null ? 'end' : formatDuration(s.end!)} (${s.source})',
          if (stingers.during) 'TMDB: scene during credits',
          if (stingers.after) 'TMDB: scene after credits',
        ].join(' · '),
      );
    }
  }

  void _updateSkip(Duration pos) {
    if (!_durationKnown || _closed) return;
    final action = skipActionAt(
      segments: _segments,
      pos: pos,
      duration: _player.state.duration,
      prefs: _prefs,
      hasNext: _nextEpisode != null,
      stingers: _stingers,
    );
    final id = action == null ? null : '${action.segment.id}:${action.label}';
    final oldId = _skip == null ? null : '${_skip!.segment.id}:${_skip!.label}';
    if (id != oldId && mounted) setState(() => _skip = action);
    // Auto-skip once per segment; going back into it plays it.
    if (action != null &&
        action.auto &&
        action.seekTo != null &&
        _autoSkipped.add(action.segment.id)) {
      _runSkip(action, automatic: true);
    }
  }

  Future<void> _runSkip(SkipAction a, {bool automatic = false}) async {
    if (a.next) {
      _goNext();
      return;
    }
    if (a.finish) {
      await _seekTo(
        _player.state.duration - const Duration(milliseconds: 500),
        exact: false,
      );
      return;
    }
    if (a.seekTo != null) {
      await _seekTo(a.seekTo!, exact: true);
      _showToast(
        automatic
            ? switch (a.segment.kind) {
                SegmentKind.intro => 'Skipped intro',
                SegmentKind.recap => 'Skipped recap',
                SegmentKind.preview => 'Skipped preview',
                _ => 'Skipped credits',
              }
            : a.label.startsWith('Skip to')
            ? 'Credits skipped. Here\'s the scene.'
            : 'Skipped',
      );
    }
  }

  void _goNext() {
    final next = _nextEpisode;
    if (next == null || _nextStarted || _closed) return;
    _nextStarted = true;
    _saveProgress();
    showSourcePicker(context, next, replace: true, autoPlay: true).then((_) {
      // Closed without picking: allow another try.
      if (mounted) _nextStarted = false;
    });
  }

  Future<void> _loadExternalSubtitles() async {
    final id = _request.stremioId;
    if (id == null) return;
    final addons = ref
        .read(addonsProvider)
        .where((a) => a.enabled && a.hasSubtitles)
        .toList();
    final client = ref.read(stremioClientProvider);
    final all = <ExternalSubtitle>[];
    await Future.wait(
      addons.map((a) async {
        try {
          all.addAll(await client.subtitles(a, _request.item.type.stremio, id));
        } catch (_) {}
      }),
    );
    if (!mounted) return;
    setState(() => _externalSubs = all);
    _applyExternalSubtitleDefault();
  }

  bool _externalApplied = false;

  /// When the file has no subtitles in the default language, use an
  /// addon's subtitle in that language.
  void _applyExternalSubtitleDefault() {
    final want = _prefs.subtitles;
    if (want == null || _externalApplied || _closed) return;
    final tracks = _player.state.tracks.subtitle;
    if (tracks.isEmpty && !_durationKnown) return; // tracks not known yet
    final embedded = tracks.any(
      (t) => t.id != 'auto' && t.id != 'no' && want.matches(t.language),
    );
    if (embedded) {
      _externalApplied = true;
      return;
    }
    final ext = _externalSubs.where((s) => want.matches(s.language));
    if (ext.isEmpty) return;
    _externalApplied = true;
    final s = ext.first;
    _player.setSubtitleTrack(
      SubtitleTrack.uri(s.url, title: s.provider, language: s.language),
    );
  }

  void _onSubtitle(List<String> lines) {
    if (!mounted || _closed) return;
    setState(() => _subLines = lines);
    if (lines.every((l) => l.trim().isEmpty)) return;
    final now = _player.state.position;
    final jumped = _jumpedTo;
    // Right after a seek the line may have started before the new spot.
    final afterJump =
        jumped != null && (now - jumped).abs() < const Duration(seconds: 1);
    if (!afterJump) _jumpedTo = null;
    _sync.lineAppeared(afterJump ? null : now);
  }

  Future<void> _restoreSubtitleOffset() async {
    try {
      final saved = await _offsets.get(_request);
      if (saved == Duration.zero || _closed || _offsetTouched) return;
      _sync.set(saved);
      await _applySubtitleOffset();
      if (mounted) setState(() {});
    } catch (e) {
      diag.warn('Player', 'Saved subtitle timing: $e');
    }
  }

  Future<void> _applySubtitleOffset() async {
    // A line that shows up because the offset moved is mid-line too.
    _jumpedTo = _player.state.position;
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      await p.setProperty(
        'sub-delay',
        (_sync.offset.inMilliseconds / 1000).toStringAsFixed(3),
      );
    } catch (e) {
      diag.warn('Player', 'mpv sub-delay: $e');
    }
  }

  /// Applies and remembers the offset after [change] altered it.
  void _changeSubtitleOffset(VoidCallback change) {
    _offsetTouched = true;
    setState(change);
    _applySubtitleOffset();
    _offsets.save(_request, _sync.offset);
  }

  void _nudgeSubtitles(Duration by) {
    _changeSubtitleOffset(() => _sync.nudge(by));
    if (!_timingOpen) {
      _showToast('Subtitles ${subtitleOffsetLabel(_sync.offset)}');
    }
  }

  /// "Line spoken" or "Line shown" was tapped.
  void _markSubtitle(bool Function(Duration) mark) {
    var matched = false;
    setState(() => matched = mark(_player.state.position));
    if (!matched) return;
    _changeSubtitleOffset(() {});
    _showToast('Subtitles synced: ${subtitleOffsetLabel(_sync.offset)}');
  }

  void _openTiming() => setState(() {
    _timingOpen = true;
    // Out of the way, so subtitles sit where they do while watching.
    _controlsVisible = false;
  });

  void _closeTiming() {
    setState(() => _timingOpen = false);
    _focus.requestFocus();
  }

  void _saveProgress() {
    if (_closed) return;
    final s = _player.state;
    if (s.duration <= Duration.zero || s.position <= Duration.zero) return;
    _history.save(
      WatchProgress(
        item: _request.item,
        season: _request.season,
        episode: _request.episode,
        episodeTitle: _request.episodeTitle,
        position: s.position,
        duration: s.duration,
        updatedAt: DateTime.now(),
      ),
    );
  }

  void _presence({bool force = false}) {
    if (_closed) return;
    final s = _player.state;
    if (s.duration <= Duration.zero) return;
    _discord.update(
      request: _request,
      position: s.position,
      duration: s.duration,
      playing: s.playing,
      force: force,
    );
  }

  void _showToast(String text) {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _poke() {
    _hideTimer?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _player.state.playing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  /// Seeks with mpv flags: keyframe seeks are near-instant over the
  /// network; exact seeks decode up to the frame (with frame dropping).
  Future<void> _seekTo(Duration t, {required bool exact}) async {
    final d = _player.state.duration;
    if (t < Duration.zero) t = Duration.zero;
    if (d > Duration.zero && t > d) t = d;
    final p = _player.platform;
    if (p is NativePlayer) {
      try {
        await p.command([
          'seek',
          (t.inMilliseconds / 1000).toStringAsFixed(3),
          exact ? 'absolute+exact' : 'absolute+keyframes',
        ]);
        return;
      } catch (_) {}
    }
    await _player.seek(t);
  }

  void _seekBy(int seconds) {
    final target = _seekRun.next(
      _player.state.position,
      seconds,
      _player.state.duration,
    );
    _seekTo(target, exact: true);
    setState(() => _seekFlash = _seekRun.total);
    _seekFlashTimer?.cancel();
    _seekFlashTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _seekFlash = null);
    });
  }

  void _setVolume(double v) {
    _player.setVolume(v);
    _showToast(volumeLabel(v));
  }

  void _toggleMute() => _setVolume(_volume.toggleMute(_player.state.volume));

  void _chapterStep(int dir) {
    if (_chapters.isEmpty) return;
    final pos = _player.state.position;
    final i = chapterIndexAt(_chapters, pos);
    int target;
    if (dir > 0) {
      target = i + 1;
      if (target >= _chapters.length) return;
    } else {
      // Back to the start of this chapter, or the previous one when
      // already near its start.
      final into = i >= 0 ? pos - _chapters[i].start : Duration.zero;
      target = into > const Duration(seconds: 3) ? i : i - 1;
      if (target < 0) target = 0;
    }
    _seekTo(_chapters[target].start, exact: true);
    _showToast(_chapters[target].title);
  }

  Future<void> _toggleFullscreen() async {
    _fullscreen = !_fullscreen;
    _fullscreen
        ? await defaultEnterNativeFullscreen()
        : await defaultExitNativeFullscreen();
    if (mounted) setState(() {});
  }

  void _cycleFit() {
    const order = [BoxFit.contain, BoxFit.cover, BoxFit.fill];
    final next = order[(order.indexOf(_fit) + 1) % order.length];
    setState(() => _fit = next);
    _showToast(switch (next) {
      BoxFit.cover => 'Zoom to fill',
      BoxFit.fill => 'Stretch',
      _ => 'Fit to screen',
    });
  }

  void _openSources() {
    _saveProgress();
    showSourcePicker(context, _request, replace: true);
  }

  /// The episode after this one, crossing into the next season after a
  /// finale. Null at the end of the show or when it hasn't aired yet.
  StreamRequest? get _nextEpisode {
    if (!_request.isEpisode) return null;
    final item = _request.item;
    final details = ref
        .read(detailsProvider((type: item.type, id: item.id)))
        .value;
    // Without details, the next number is the best guess.
    if (details == null) {
      return StreamRequest(
        item: item,
        season: _request.season,
        episode: _request.episode! + 1,
      );
    }
    final next = episodeAfter(details, _request.season!, _request.episode!);
    if (next == null) return null;
    return StreamRequest(
      item: item,
      season: next.season,
      episode: next.episode,
      episodeTitle: next.title.isEmpty ? null : next.title,
    );
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    _poke();
    final shift = HardwareKeyboard.instance.isShiftPressed;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.keyK:
      case LogicalKeyboardKey.mediaPlayPause:
        _player.playOrPause();
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.enter:
        if (!_controlsVisible) _player.playOrPause();
        return KeyEventResult.ignored; // let focused buttons activate
      case LogicalKeyboardKey.arrowRight when shift:
      case LogicalKeyboardKey.pageDown:
        _chapterStep(1);
      case LogicalKeyboardKey.arrowLeft when shift:
      case LogicalKeyboardKey.pageUp:
        _chapterStep(-1);
      case LogicalKeyboardKey.arrowRight:
      case LogicalKeyboardKey.keyL:
      case LogicalKeyboardKey.mediaFastForward:
        _seekBy(10);
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.keyJ:
      case LogicalKeyboardKey.mediaRewind:
        _seekBy(-10);
      case LogicalKeyboardKey.keyS:
        if (_skip?.actionable == true) _runSkip(_skip!);
      case LogicalKeyboardKey.keyN:
      case LogicalKeyboardKey.mediaTrackNext:
        _goNext();
      // Read the new level from the step: state.volume only updates once
      // mpv confirms, so the toast used to show the old value.
      case LogicalKeyboardKey.arrowUp:
        _setVolume(_volume.step(_player.state.volume, 10));
      case LogicalKeyboardKey.arrowDown:
        _setVolume(_volume.step(_player.state.volume, -10));
      case LogicalKeyboardKey.keyM:
      case LogicalKeyboardKey.audioVolumeMute:
        _toggleMute();
      case LogicalKeyboardKey.keyF:
        _toggleFullscreen();
      case LogicalKeyboardKey.keyG:
        _nudgeSubtitles(-subtitleStep);
      case LogicalKeyboardKey.keyH:
        _nudgeSubtitles(subtitleStep);
      case LogicalKeyboardKey.escape:
      case LogicalKeyboardKey.goBack:
        if (_fullscreen) {
          _toggleFullscreen();
        } else {
          Navigator.of(context).maybePop();
        }
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Stops audio and video at once. Runs when the page starts leaving
  /// (before the exit animation) and again from dispose, so playback can
  /// never outlive the player screen.
  void _shutdown() {
    if (_closed) return;
    _saveProgress();
    _scrobbler?.stop(_percent);
    _closed = true;
    if (_scrobbler != null) {
      // Let Simkl record the stop, then refresh Continue watching.
      final c = _container;
      Future.delayed(const Duration(seconds: 3), () {
        try {
          c.invalidate(simklPlaybackProvider);
        } catch (_) {}
      });
    }
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _toastTimer?.cancel();
    _failTimer?.cancel();
    _previewTimer?.cancel();
    _seekFlashTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _volume.save(_sharedPrefs);
    try {
      _discord.clear();
    } catch (_) {}
    _player.setVolume(0);
    _player.pause();
    _player.stop();
  }

  @override
  void dispose() {
    _shutdown();
    if (_fullscreen) defaultExitNativeFullscreen();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _preview?.dispose();
    _engine.dispose();
    // Have a fresh engine ready for the next title.
    _warmup.warmSoon();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chapter = _chapterIdx >= 0 && _chapterIdx < _chapters.length
        ? _chapters[_chapterIdx]
        : null;
    final skip = _skip;
    final showSkip =
        skip != null &&
        _error == null &&
        _dismissedSkip != '${skip.segment.id}:${skip.label}';
    // The timing panel replaces the controls: they would dim the picture
    // the viewer is syncing against.
    final controls = _controlsVisible && !_timingOpen;
    return PopScope(
      // Silence playback the moment the page starts closing, not after the
      // exit animation.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _shutdown();
        } else if (_timingOpen) {
          _closeTiming();
        }
      },
      canPop: !_timingOpen,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: MouseRegion(
            cursor: _controlsVisible
                ? MouseCursor.defer
                : SystemMouseCursors.none,
            onHover: (_) => _poke(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Video(
                  controller: _video,
                  controls: NoVideoControls,
                  fill: Colors.black,
                  fit: _fit,
                  // Drawn by SubtitleOverlay instead.
                  subtitleViewConfiguration: const SubtitleViewConfiguration(
                    visible: false,
                  ),
                ),
                // Tap / double-tap zones.
                Row(
                  children: [
                    for (final dir in [-1, 1])
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _controlsVisible
                              ? setState(() => _controlsVisible = false)
                              : _poke(),
                          onDoubleTap: () => _seekBy(10 * dir),
                        ),
                      ),
                  ],
                ),
                if (_seekFlash != null)
                  _SeekFlash(key: ValueKey(_seekFlash), seconds: _seekFlash!),
                _BufferingSpinner(player: _player),
                if (_error != null)
                  _PlaybackFailed(
                    reason: _error!,
                    onOtherSource: _openSources,
                    onRetry: () {
                      setState(() => _error = null);
                      _errors.clear();
                      _failTimer = Timer(
                        const Duration(seconds: 45),
                        _checkStarted,
                      );
                      _engine.open(
                        widget.stream,
                        _prefs,
                        start: _player.state.position,
                        play: true,
                      );
                    },
                  ),
                AnimatedOpacity(
                  opacity: controls ? 1 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: IgnorePointer(
                    ignoring: !controls,
                    child: _Overlay(
                      player: _player,
                      request: _request,
                      source: widget.stream.source,
                      fullscreen: _fullscreen,
                      externalSubs: _externalSubs,
                      subtitleOffset: _sync.offset,
                      onSubtitleTiming: _openTiming,
                      chapters: _chapters,
                      chapter: chapter,
                      chapterMarks: _prefs.chapterMarks,
                      preview: _preview,
                      onBack: () => Navigator.of(context).maybePop(),
                      onSeekBy: _seekBy,
                      onSeekTo: (t) {
                        _seekRun.reset();
                        _seekTo(t, exact: !_prefs.fastSeek);
                      },
                      onToggleMute: _toggleMute,
                      onChapter: _chapterStep,
                      onChapterPicked: (c) {
                        _seekTo(c.start, exact: true);
                        _showToast(c.title);
                      },
                      onFit: _cycleFit,
                      onSources: _openSources,
                      onFullscreen: _isDesktop ? _toggleFullscreen : null,
                      onInteract: _poke,
                      onNext: _nextEpisode == null
                          ? null
                          : () {
                              _nextStarted = false;
                              _goNext();
                            },
                    ),
                  ),
                ),
                // Above the controls' scrim, so it never dims the text.
                SubtitleOverlay(
                  lines: _subLines,
                  style: ref.watch(subtitleStyleProvider),
                  minBottom: controls
                      ? MediaQuery.paddingOf(context).bottom + 124
                      : 0,
                ),
                // Apple TV style: the skip pill floats bottom-right and
                // stays visible when the controls hide.
                AnimatedPositioned(
                  duration: Motion.base,
                  curve: Motion.emphasized,
                  right: 24,
                  bottom:
                      MediaQuery.paddingOf(context).bottom +
                      (controls ? 116 : 36),
                  child: AnimatedSwitcher(
                    duration: Motion.base,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0.15, 0),
                          end: Offset.zero,
                        ).animate(a),
                        child: c,
                      ),
                    ),
                    child: showSkip
                        ? SkipPill(
                            key: ValueKey('${skip.segment.id}:${skip.label}'),
                            action: skip,
                            onPressed: () => _runSkip(skip),
                            onDismiss: () => setState(
                              () => _dismissedSkip =
                                  '${skip.segment.id}:${skip.label}',
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 76,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: AnimatedSwitcher(
                        duration: Motion.base,
                        child: _timingOpen
                            ? SubtitleTimingPanel(
                                sync: _sync,
                                onNudge: _nudgeSubtitles,
                                onSpoken: () => _markSubtitle(_sync.markSpoken),
                                onShown: () => _markSubtitle(_sync.markShown),
                                onReset: () => _changeSubtitleOffset(
                                  () => _sync.set(Duration.zero),
                                ),
                                onClose: _closeTiming,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
                if (_toast != null)
                  Positioned(
                    // Above the timing panel when that is open.
                    top:
                        MediaQuery.paddingOf(context).top +
                        (_timingOpen ? 20 : 80),
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Glass(
                        radius: 99,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        child: Text(
                          _toast!,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ).animate().fadeIn(duration: 200.ms).slideY(begin: -0.3),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Subtitle appearance settings over the paused or playing video.
void showSubtitleAppearance(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
      ),
      child: const SingleChildScrollView(
        padding: EdgeInsets.all(12),
        child: SubtitleStyleSection(),
      ),
    ),
  );
}

class _BufferingSpinner extends StatelessWidget {
  const _BufferingSpinner({required this.player});
  final Player player;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: StreamBuilder<bool>(
      stream: player.stream.buffering,
      initialData: player.state.buffering,
      builder: (_, s) => AnimatedOpacity(
        opacity: s.data == true ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: const Center(
          child: SizedBox(
            width: 64,
            height: 64,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: Colors.white,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Seek feedback. Keyed by [seconds], so each press in a run restarts the
/// pop and the running total ("30s") stays readable while keys repeat.
class _SeekFlash extends StatelessWidget {
  const _SeekFlash({super.key, required this.seconds});
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final back = seconds < 0;
    final amount = '${seconds.abs()}s';
    return IgnorePointer(
      child: Align(
        alignment: back ? const Alignment(-0.6, 0) : const Alignment(0.6, 0),
        child: Semantics(
          liveRegion: true,
          label: back ? 'Back $amount' : 'Forward $amount',
          child: ExcludeSemantics(
            child:
                Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.white.withValues(alpha: 0.10),
                            blurRadius: 28,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            back
                                ? Icons.fast_rewind_rounded
                                : Icons.fast_forward_rounded,
                            size: 36,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            amount,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    )
                    .animate()
                    .scaleXY(
                      begin: 0.82,
                      end: 1,
                      duration: 180.ms,
                      curve: Motion.emphasized,
                    )
                    .fadeOut(delay: 400.ms, duration: 250.ms),
          ),
        ),
      ),
    );
  }
}

class _Overlay extends StatelessWidget {
  const _Overlay({
    required this.player,
    required this.request,
    required this.source,
    required this.fullscreen,
    required this.externalSubs,
    required this.subtitleOffset,
    required this.onSubtitleTiming,
    required this.chapters,
    required this.chapter,
    required this.chapterMarks,
    required this.preview,
    required this.onBack,
    required this.onSeekBy,
    required this.onSeekTo,
    required this.onToggleMute,
    required this.onChapter,
    required this.onChapterPicked,
    required this.onFit,
    required this.onSources,
    required this.onInteract,
    this.onFullscreen,
    this.onNext,
  });

  final Player player;
  final StreamRequest request;
  final StreamSource source;
  final bool fullscreen;
  final List<ExternalSubtitle> externalSubs;
  final Duration subtitleOffset;
  final VoidCallback onSubtitleTiming;
  final List<Chapter> chapters;
  final Chapter? chapter;
  final bool chapterMarks;
  final SeekPreview? preview;
  final VoidCallback onBack;
  final ValueChanged<int> onSeekBy;
  final ValueChanged<Duration> onSeekTo;
  final VoidCallback onToggleMute;
  final ValueChanged<int> onChapter;
  final ValueChanged<Chapter> onChapterPicked;
  final VoidCallback onFit;
  final VoidCallback onSources;
  final VoidCallback onInteract;
  final VoidCallback? onFullscreen;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Scrims.
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xCC000000),
                  Colors.transparent,
                  Colors.transparent,
                  Color(0xE6000000),
                ],
                stops: [0, 0.22, 0.6, 1],
              ),
            ),
          ),
        ),
        // Top bar.
        Positioned(
          top: pad.top + 12,
          left: 12,
          right: 12,
          child: Row(
            children: [
              GlassButton(icon: Icons.arrow_back_rounded, onPressed: onBack),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      [
                        ?request.episodeTitle,
                        ?chapter?.title,
                        '${source.quality.label} · ${source.provider}',
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Centre transport.
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (chapters.length > 1) ...[
                _RoundButton(
                  icon: Icons.skip_previous_rounded,
                  size: 24,
                  tooltip: 'Previous chapter (Shift+←)',
                  onPressed: () => onChapter(-1),
                ),
                const SizedBox(width: 22),
              ],
              _RoundButton(
                icon: Icons.replay_10_rounded,
                size: 30,
                onPressed: () => onSeekBy(-10),
              ),
              const SizedBox(width: 28),
              StreamBuilder<bool>(
                stream: player.stream.playing,
                initialData: player.state.playing,
                builder: (_, s) => _RoundButton(
                  icon: s.data == true
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 46,
                  primary: true,
                  onPressed: player.playOrPause,
                ),
              ),
              const SizedBox(width: 28),
              _RoundButton(
                icon: Icons.forward_10_rounded,
                size: 30,
                onPressed: () => onSeekBy(10),
              ),
              if (chapters.length > 1) ...[
                const SizedBox(width: 22),
                _RoundButton(
                  icon: Icons.skip_next_rounded,
                  size: 24,
                  tooltip: 'Next chapter (Shift+→)',
                  onPressed: () => onChapter(1),
                ),
              ],
            ],
          ),
        ),
        // Bottom: seek bar and tools.
        Positioned(
          left: 16,
          right: 16,
          bottom: pad.bottom + 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SeekBar(
                player: player,
                chapters: chapterMarks ? chapters : const [],
                allChapters: chapters,
                preview: preview,
                onSeek: onSeekTo,
                onInteract: onInteract,
              ),
              Row(
                children: [
                  _VolumeButton(player: player, onToggleMute: onToggleMute),
                  const Spacer(),
                  if (onNext != null)
                    _ToolButton(
                      icon: Icons.queue_play_next_rounded,
                      label: 'Next episode (N)',
                      onPressed: onNext!,
                    ),
                  _ToolButton(
                    icon: Icons.video_library_rounded,
                    label: 'Sources',
                    onPressed: onSources,
                  ),
                  if (chapters.isNotEmpty)
                    _ToolButton(
                      icon: Icons.view_list_rounded,
                      label: 'Chapters',
                      onPressed: () => _pickChapter(context),
                    ),
                  _ToolButton(
                    icon: Icons.subtitles_rounded,
                    label: 'Subtitles',
                    onPressed: () => _pickSubtitles(context),
                  ),
                  _ToolButton(
                    icon: Icons.audiotrack_rounded,
                    label: 'Audio',
                    onPressed: () => _pickAudio(context),
                  ),
                  _ToolButton(
                    icon: Icons.speed_rounded,
                    label: 'Speed',
                    onPressed: () => _pickSpeed(context),
                  ),
                  _ToolButton(
                    icon: Icons.aspect_ratio_rounded,
                    label: 'Fit',
                    onPressed: onFit,
                  ),
                  if (onFullscreen != null)
                    _ToolButton(
                      icon: fullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      label: 'Fullscreen (F)',
                      onPressed: onFullscreen!,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _trackLabel(String? title, String? lang, String id) {
    final parts = [?lang?.toUpperCase(), ?title].where((e) => e.isNotEmpty);
    return parts.isEmpty ? 'Track $id' : parts.join(' · ');
  }

  void _pickAudio(BuildContext context) {
    final tracks = player.state.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    _showOptions<AudioTrack>(
      context,
      title: 'Audio',
      selected: player.state.track.audio,
      options: [
        for (final t in tracks)
          (t, _trackLabel(t.title, t.language, t.id), t.codec),
      ],
      onSelect: player.setAudioTrack,
    );
  }

  void _pickSubtitles(BuildContext context) {
    final embedded = player.state.tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    _showOptions<SubtitleTrack>(
      context,
      title: 'Subtitles',
      actions: [
        (
          Icons.av_timer_rounded,
          subtitleOffset == Duration.zero
              ? 'Timing'
              : 'Timing ${subtitleOffsetLabel(subtitleOffset)}',
          onSubtitleTiming,
        ),
        (
          Icons.text_fields_rounded,
          'Appearance',
          () => showSubtitleAppearance(context),
        ),
      ],
      selected: player.state.track.subtitle,
      options: [
        (SubtitleTrack.no(), 'Off', null),
        for (final t in embedded)
          (t, _trackLabel(t.title, t.language, t.id), 'Embedded'),
        for (final s in externalSubs)
          (
            SubtitleTrack.uri(s.url, title: s.provider, language: s.language),
            s.language.toUpperCase(),
            s.provider,
          ),
      ],
      onSelect: player.setSubtitleTrack,
    );
  }

  void _pickChapter(BuildContext context) {
    _showOptions<Chapter?>(
      context,
      title: 'Chapters',
      selected: chapter,
      options: [
        for (final c in chapters) (c, c.title, formatDuration(c.start)),
      ],
      onSelect: (c) {
        if (c != null) onChapterPicked(c);
      },
    );
  }

  void _pickSpeed(BuildContext context) {
    _showOptions<double>(
      context,
      title: 'Speed',
      selected: player.state.rate,
      options: [
        for (final r in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
          (r, r == 1.0 ? 'Normal' : '${r}x', null),
      ],
      onSelect: player.setRate,
    );
  }

  void _showOptions<T>(
    BuildContext context, {
    required String title,
    required T selected,
    required List<(T, String, String?)> options,
    required ValueChanged<T> onSelect,
    List<(IconData, String, VoidCallback)> actions = const [],
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(12),
        child: Glass(
          radius: 24,
          opacity: 0.12,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                  child: Text(title, style: AppText.title3),
                ),
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Wrap(
                      spacing: Space.x2,
                      runSpacing: Space.x2,
                      children: [
                        for (final (icon, label, onPressed) in actions)
                          GlassButton(
                            icon: icon,
                            label: label,
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              onPressed();
                            },
                          ),
                      ],
                    ),
                  ),
                if (options.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, 24),
                    child: Text(
                      'Nothing to choose from in this stream.',
                      style: TextStyle(color: AppColors.textDim),
                    ),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 12),
                      children: [
                        for (final (value, label, sub) in options)
                          ListTile(
                            title: Text(label),
                            subtitle: sub == null ? null : Text(sub),
                            trailing: value == selected
                                ? const Icon(
                                    Icons.check_rounded,
                                    color: AppColors.violet,
                                  )
                                : null,
                            onTap: () {
                              onSelect(value);
                              Navigator.of(ctx).pop();
                            },
                          ),
                      ],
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

class _RoundButton extends StatefulWidget {
  const _RoundButton({
    required this.icon,
    required this.onPressed,
    this.size = 30,
    this.primary = false,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final double size;
  final bool primary;
  final String? tooltip;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final button = AnimatedScale(
      scale: _hot ? 1.12 : 1,
      duration: const Duration(milliseconds: 160),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: widget.onPressed,
          onHover: (v) => setState(() => _hot = v),
          onFocusChange: (v) => setState(() => _hot = v),
          child: Container(
            padding: EdgeInsets.all(widget.primary ? 18 : 12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.primary
                  ? Colors.white.withValues(alpha: _hot ? 1 : 0.92)
                  : Colors.white.withValues(alpha: _hot ? 0.18 : 0.1),
              boxShadow: widget.primary
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: _hot ? 30 : 18,
                      ),
                    ]
                  : null,
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(
                widget.icon,
                key: ValueKey(widget.icon),
                size: widget.size,
                color: widget.primary ? Colors.black : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null
        ? button
        : Tooltip(message: widget.tooltip!, child: button);
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      IconButton(tooltip: label, onPressed: onPressed, icon: Icon(icon));
}

class _VolumeButton extends StatelessWidget {
  const _VolumeButton({required this.player, required this.onToggleMute});
  final Player player;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) => StreamBuilder<double>(
    stream: player.stream.volume,
    initialData: player.state.volume,
    builder: (_, s) {
      final v = s.data ?? 100;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: v > 0 ? 'Mute (M)' : 'Unmute (M)',
            onPressed: onToggleMute,
            icon: Icon(
              v == 0
                  ? Icons.volume_off_rounded
                  : v < 50
                  ? Icons.volume_down_rounded
                  : Icons.volume_up_rounded,
            ),
          ),
          if (_isDesktop)
            SizedBox(
              width: 110,
              child: Slider(
                value: v.clamp(0, 100),
                max: 100,
                onChanged: player.setVolume,
              ),
            ),
        ],
      );
    },
  );
}

/// Seek bar with buffered range, chapter marks, hover-to-grow and a
/// thumbnail preview of the hovered or dragged time.
class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.player,
    required this.chapters,
    required this.allChapters,
    required this.preview,
    required this.onSeek,
    required this.onInteract,
  });
  final Player player;

  /// Chapters to draw as gaps in the track (empty when turned off).
  final List<Chapter> chapters;

  /// Chapters for the hover label.
  final List<Chapter> allChapters;
  final SeekPreview? preview;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onInteract;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  static const _inset = 24.0;
  double? _drag;
  double? _hoverX;
  bool _hot = false;

  double _fractionAt(double x, double width) =>
      ((x - _inset) / (width - _inset * 2)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    return StreamBuilder<Duration>(
      stream: p.stream.position,
      initialData: p.state.position,
      builder: (_, snap) {
        final dur = p.state.duration;
        final total = dur.inMilliseconds.toDouble().clamp(1.0, double.infinity);
        final pos = _drag ?? snap.data!.inMilliseconds.toDouble();
        final buffered = p.state.buffer.inMilliseconds / total;
        final remaining = dur - Duration(milliseconds: pos.round());
        return Row(
          children: [
            SizedBox(
              width: 64,
              child: Text(
                formatDuration(Duration(milliseconds: pos.round())),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth;
                  final track = w - _inset * 2;
                  // What the preview shows: the drag, else the hover.
                  final previewMs =
                      _drag ??
                      (_hoverX == null
                          ? null
                          : _fractionAt(_hoverX!, w) * total);
                  return MouseRegion(
                    onEnter: (_) => setState(() => _hot = true),
                    onHover: (e) {
                      setState(() => _hoverX = e.localPosition.dx);
                      if (dur > Duration.zero) {
                        widget.preview?.show(
                          Duration(
                            milliseconds:
                                (_fractionAt(e.localPosition.dx, w) * total)
                                    .round(),
                          ),
                        );
                      }
                    },
                    onExit: (_) => setState(() {
                      _hot = false;
                      _hoverX = null;
                    }),
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        // Buffered range.
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _inset,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: buffered.clamp(0.0, 1.0),
                              child: Container(
                                height: _hot ? 6 : 4,
                                decoration: BoxDecoration(
                                  color: Colors.white24,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: _hot ? 6 : 4,
                            activeTrackColor: AppColors.violet,
                            inactiveTrackColor: Colors.white12,
                            thumbColor: Colors.white,
                            overlayColor: Colors.white.withValues(alpha: 0.15),
                            thumbShape: RoundSliderThumbShape(
                              enabledThumbRadius: _hot || _drag != null ? 8 : 5,
                            ),
                          ),
                          child: Slider(
                            max: total,
                            value: pos.clamp(0, total),
                            onChanged: (v) {
                              widget.onInteract();
                              setState(() => _drag = v);
                              widget.preview?.show(
                                Duration(milliseconds: v.round()),
                              );
                            },
                            onChangeEnd: (v) {
                              widget.onSeek(Duration(milliseconds: v.round()));
                              setState(() => _drag = null);
                            },
                          ),
                        ),
                        // Chapter marks: thin gaps cut into the track.
                        if (dur > Duration.zero)
                          for (final c in widget.chapters)
                            if (c.start > Duration.zero)
                              Positioned(
                                left:
                                    _inset +
                                    track * (c.start.inMilliseconds / total) -
                                    1.5,
                                child: IgnorePointer(
                                  child: Container(
                                    width: 3,
                                    height: _hot ? 8 : 6,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.85,
                                      ),
                                      borderRadius: BorderRadius.circular(1),
                                    ),
                                  ),
                                ),
                              ),
                        if (previewMs != null && dur > Duration.zero)
                          _PreviewBubble(
                            x: _inset + track * (previewMs / total),
                            width: w,
                            time: Duration(milliseconds: previewMs.round()),
                            chapters: widget.allChapters,
                            preview: widget.preview,
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            SizedBox(
              width: 72,
              child: Text(
                dur == Duration.zero
                    ? '--:--'
                    : '-${formatDuration(remaining)}',
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Floating card above the seek bar: thumbnail, chapter name and time.
class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({
    required this.x,
    required this.width,
    required this.time,
    required this.chapters,
    required this.preview,
  });
  final double x;
  final double width;
  final Duration time;
  final List<Chapter> chapters;
  final SeekPreview? preview;

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 700;
    final cardW = phone ? 168.0 : 232.0;
    final ci = chapterIndexAt(chapters, time);
    final chapter = ci >= 0 ? chapters[ci].title : null;
    final left = (x - cardW / 2).clamp(0.0, (width - cardW).clamp(0.0, 1e9));
    final p = preview;
    return Positioned(
      left: left,
      bottom: 30,
      width: cardW,
      child: IgnorePointer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (p != null && p.video != null)
              ValueListenableBuilder<bool>(
                valueListenable: p.ready,
                builder: (_, ready, _) => AnimatedOpacity(
                  opacity: ready ? 1 : 0,
                  duration: Motion.fast,
                  child: Container(
                    width: cardW,
                    height: cardW * 9 / 16,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(Radii.md),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.5),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.violet.withValues(alpha: 0.35),
                          blurRadius: 24,
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.6),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ready
                        ? Video(
                            controller: p.video!,
                            controls: NoVideoControls,
                            fill: Colors.black,
                            fit: BoxFit.cover,
                            subtitleViewConfiguration:
                                const SubtitleViewConfiguration(visible: false),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Glass(
              radius: 99,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Text(
                [?chapter, formatDuration(time)].join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaybackFailed extends StatelessWidget {
  const _PlaybackFailed({
    required this.reason,
    required this.onOtherSource,
    required this.onRetry,
  });
  final String reason;
  final VoidCallback onOtherSource;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black.withValues(alpha: 0.7),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(Space.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 44,
                color: AppColors.textDim,
              ),
              const SizedBox(height: Space.x3),
              const Text('This stream didn\'t start', style: AppText.title3),
              const SizedBox(height: Space.x2),
              Text(
                reason,
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: AppText.subhead,
              ),
              const SizedBox(height: Space.x5),
              Wrap(
                spacing: Space.x3,
                runSpacing: Space.x3,
                alignment: WrapAlignment.center,
                children: [
                  GlowButton(
                    label: 'Try another source',
                    icon: Icons.swap_horiz_rounded,
                    onPressed: onOtherSource,
                  ),
                  GlassButton(
                    icon: Icons.refresh_rounded,
                    label: 'Retry',
                    onPressed: onRetry,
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
