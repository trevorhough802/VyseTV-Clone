import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/diagnostics.dart';
import '../../core/theme.dart';
import '../../platform/discord_presence.dart';
import '../../sources/models.dart';
import '../../sources/stremio_addons.dart';
import '../../sync/simkl.dart';
import '../../widgets/effects.dart';
import '../../widgets/player_controls.dart' show formatDuration;
import '../history/history_store.dart';
import '../sources/source_picker.dart';

extension<T extends Object> on T {
  R let<R>(R Function(T) f) => f(this);
}

bool get _isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Full-screen hardware-accelerated player with auto-hiding controls,
/// track and subtitle selection, speed, fit, resume and next episode.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, required this.stream});
  final PlayableStream stream;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final Player _player = Player(
    configuration: PlayerConfiguration(
      title: widget.stream.request.label,
      bufferSize: 64 * 1024 * 1024,
      logLevel: MPVLogLevel.warn,
    ),
  );

  /// Browser-like user agent: some hosts and CDNs refuse mpv's default.
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Safari/537.36';

  /// mpv reports many recoverable problems as errors (a hardware decoder
  /// falling back to software, one failed subtitle or audio track, a
  /// dropped connection it reconnects). Those used to cover the video with
  /// "Playback failed" even though it went on playing. Now only a stream
  /// that never starts counts as failed.
  final _errors = <String>[];
  Timer? _failTimer;
  bool _started = false;
  late final VideoController _video = VideoController(
    _player,
    configuration: const VideoControllerConfiguration(
      enableHardwareAcceleration: true,
    ),
  );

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
  int? _seekFlash; // -1 back, 1 forward
  List<ExternalSubtitle> _externalSubs = const [];
  bool _resumed = false;
  bool _closed = false;

  // Captured up front: Riverpod forbids `ref` once the page is unmounting,
  // and dispose must still save progress and stop playback.
  late final HistoryStore _history = ref.read(historyStoreProvider);
  late final DiscordPresence _discord = ref.read(discordPresenceProvider);
  late final SimklScrobbler? _scrobbler = ref.read(simklConnectedProvider)
      ? SimklScrobbler(ref.read(simklProvider.notifier), _request)
      : null;
  late final ProviderContainer _container = ProviderScope.containerOf(
    context,
    listen: false,
  );

  StreamRequest get _request => widget.stream.request;

  @override
  void initState() {
    super.initState();
    _history;
    _discord;
    _scrobbler;
    _container;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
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
      ..add(
        _player.stream.position.listen((p) {
          if (!_started && p > Duration.zero) {
            _started = true;
            _failTimer?.cancel();
            diag.log('Player', 'Playing after ${elapsed(_openWatch)}');
            if (_error != null && mounted) setState(() => _error = null);
          }
        }),
      )
      ..add(
        _player.stream.duration.listen((d) {
          if (d > Duration.zero) _maybeResume();
        }),
      )
      ..add(
        _player.stream.completed.listen((done) {
          if (done) {
            _saveProgress();
            _scrobbler?.stop(100);
            setState(() => _controlsVisible = true);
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
      ..add(
        _player.stream.buffering.listen((b) {
          // Re-sync the Discord progress bar after seeks finish buffering.
          if (!b) _presence(force: true);
        }),
      );
    _open();
    // Nothing playing after this long means the stream really failed.
    _failTimer = Timer(const Duration(seconds: 45), _checkStarted);
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _saveProgress();
      _presence();
    });
    _poke();
    _loadExternalSubtitles();
  }

  final _openWatch = Stopwatch();

  Future<void> _open() async {
    final headers = {...widget.stream.headers};
    final hasUa = headers.keys.any((k) => k.toLowerCase() == 'user-agent');
    final p = _player.platform;
    if (p is NativePlayer) {
      try {
        if (!hasUa) await p.setProperty('user-agent', _userAgent);
        await p.setProperty('network-timeout', '30');
        // Reconnect dropped HTTP connections instead of ending playback.
        await p.setProperty(
          'stream-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5',
        );
      } catch (e) {
        diag.warn('Player', 'mpv options: $e');
      }
    }
    final uri = Uri.tryParse(widget.stream.url);
    diag.log(
      'Player',
      'Opening ${widget.stream.source.provider} stream from '
          '${uri?.host ?? '?'}${headers.isEmpty ? '' : ' with ${headers.length} headers'}',
    );
    _openWatch.start();
    await _player.open(Media(widget.stream.url, httpHeaders: headers));
  }

  void _checkStarted() {
    if (_started || !mounted || _closed) return;
    final why = _errors.isEmpty ? 'The stream never started.' : _errors.last;
    diag.error('Player', 'Gave up after ${elapsed(_openWatch)}: $why');
    setState(() => _error = why);
  }

  double get _percent {
    final s = _player.state;
    if (s.duration <= Duration.zero) return 0;
    return s.position.inMilliseconds / s.duration.inMilliseconds * 100;
  }

  Future<void> _maybeResume() async {
    if (_resumed) return;
    _resumed = true;
    if (_player.state.playing) _scrobbler?.playing(true, _percent);
    var target = (await _history.get(_request))
        ?.let((saved) => saved.resumable ? saved.position : null);
    // Nothing on this device: pick up where Simkl says the user paused.
    if (target == null && _scrobbler != null) {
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
        target = _player.state.duration * remote.fraction;
      }
    }
    if (target != null && mounted) {
      await _player.seek(target);
      _showToast('Resumed from ${formatDuration(target)}');
    }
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
    if (mounted) setState(() => _externalSubs = all);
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

  void _seekBy(int seconds) {
    final target = _player.state.position + Duration(seconds: seconds);
    _player.seek(target < Duration.zero ? Duration.zero : target);
    setState(() => _seekFlash = seconds.sign);
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _seekFlash = null);
    });
  }

  Future<void> _toggleFullscreen() async {
    _fullscreen = !_fullscreen;
    _fullscreen
        ? await defaultEnterNativeFullscreen()
        : await defaultExitNativeFullscreen();
    setState(() {});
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

  StreamRequest? get _nextEpisode => _request.isEpisode
      ? StreamRequest(
          item: _request.item,
          season: _request.season,
          episode: _request.episode! + 1,
        )
      : null;

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    _poke();
    switch (e.logicalKey) {
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.keyK:
      case LogicalKeyboardKey.mediaPlayPause:
        _player.playOrPause();
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.enter:
        if (!_controlsVisible) _player.playOrPause();
        return KeyEventResult.ignored; // let focused buttons activate
      case LogicalKeyboardKey.arrowRight:
      case LogicalKeyboardKey.keyL:
      case LogicalKeyboardKey.mediaFastForward:
        _seekBy(10);
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.keyJ:
      case LogicalKeyboardKey.mediaRewind:
        _seekBy(-10);
      case LogicalKeyboardKey.arrowUp:
        _player.setVolume((_player.state.volume + 10).clamp(0, 100));
        _showToast('Volume ${_player.state.volume.round()}%');
      case LogicalKeyboardKey.arrowDown:
        _player.setVolume((_player.state.volume - 10).clamp(0, 100));
        _showToast('Volume ${_player.state.volume.round()}%');
      case LogicalKeyboardKey.keyM:
        _player.setVolume(_player.state.volume > 0 ? 0 : 100);
      case LogicalKeyboardKey.keyF:
        _toggleFullscreen();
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
    for (final s in _subs) {
      s.cancel();
    }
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
    _player.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Silence playback the moment the page starts closing, not after the
      // exit animation.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _shutdown();
      },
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
                  subtitleViewConfiguration: SubtitleViewConfiguration(
                    style: const TextStyle(
                      fontSize: 40,
                      height: 1.3,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      backgroundColor: Color(0x99000000),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      24,
                      0,
                      24,
                      _controlsVisible ? 140 : 40,
                    ),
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
                if (_seekFlash != null) _SeekFlash(dir: _seekFlash!),
                _BufferingSpinner(player: _player),
                if (_error != null)
                  _PlaybackFailed(
                    reason: _error!,
                    onOtherSource: () =>
                        showSourcePicker(context, _request, replace: true),
                    onRetry: () {
                      setState(() => _error = null);
                      _errors.clear();
                      _failTimer = Timer(
                        const Duration(seconds: 45),
                        _checkStarted,
                      );
                      _open();
                    },
                  ),
                AnimatedOpacity(
                  opacity: _controlsVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: IgnorePointer(
                    ignoring: !_controlsVisible,
                    child: _Overlay(
                      player: _player,
                      request: _request,
                      source: widget.stream.source,
                      fullscreen: _fullscreen,
                      externalSubs: _externalSubs,
                      onBack: () => Navigator.of(context).maybePop(),
                      onSeekBy: _seekBy,
                      onFit: _cycleFit,
                      onFullscreen: _isDesktop ? _toggleFullscreen : null,
                      onInteract: _poke,
                      onNext: _nextEpisode == null
                          ? null
                          : () {
                              _saveProgress();
                              showSourcePicker(
                                context,
                                _nextEpisode!,
                                replace: true,
                              );
                            },
                    ),
                  ),
                ),
                if (_toast != null)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 80,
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

class _SeekFlash extends StatelessWidget {
  const _SeekFlash({required this.dir});
  final int dir;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: dir < 0 ? const Alignment(-0.6, 0) : const Alignment(0.6, 0),
      child:
          Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
                child: Icon(
                  dir < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded,
                  size: 44,
                ),
              )
              .animate()
              .scaleXY(
                begin: 0.7,
                end: 1,
                duration: 200.ms,
                curve: Motion.emphasized,
              )
              .fadeOut(delay: 250.ms, duration: 250.ms),
    ),
  );
}

class _Overlay extends StatelessWidget {
  const _Overlay({
    required this.player,
    required this.request,
    required this.source,
    required this.fullscreen,
    required this.externalSubs,
    required this.onBack,
    required this.onSeekBy,
    required this.onFit,
    required this.onInteract,
    this.onFullscreen,
    this.onNext,
  });

  final Player player;
  final StreamRequest request;
  final StreamSource source;
  final bool fullscreen;
  final List<ExternalSubtitle> externalSubs;
  final VoidCallback onBack;
  final ValueChanged<int> onSeekBy;
  final VoidCallback onFit;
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
              _SeekBar(player: player, onInteract: onInteract),
              Row(
                children: [
                  _VolumeButton(player: player),
                  const Spacer(),
                  if (onNext != null)
                    _ToolButton(
                      icon: Icons.skip_next_rounded,
                      label: 'Next episode',
                      onPressed: onNext!,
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
  });

  final IconData icon;
  final VoidCallback onPressed;
  final double size;
  final bool primary;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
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
  const _VolumeButton({required this.player});
  final Player player;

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
            tooltip: 'Mute (M)',
            onPressed: () => player.setVolume(v > 0 ? 0 : 100),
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

/// Seek bar with buffered range, hover-to-grow and drag preview.
class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.player, required this.onInteract});
  final Player player;
  final VoidCallback onInteract;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;
  bool _hot = false;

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
              child: MouseRegion(
                onEnter: (_) => setState(() => _hot = true),
                onExit: (_) => setState(() => _hot = false),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Buffered range.
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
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
                        },
                        onChangeEnd: (v) {
                          p.seek(Duration(milliseconds: v.round()));
                          setState(() => _drag = null);
                        },
                      ),
                    ),
                  ],
                ),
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
