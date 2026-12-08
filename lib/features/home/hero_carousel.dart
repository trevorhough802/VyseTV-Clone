import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/models.dart';
import '../../metadata/youtube_trailers.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import '../library/library_store.dart';

/// Full-bleed hero that cycles through featured titles. Each slide starts
/// on its backdrop (slow Ken Burns zoom), then cross-fades into the muted
/// YouTube trailer once it is buffered. Pauses whenever the home tab is not
/// on screen.
class HeroCarousel extends ConsumerStatefulWidget {
  const HeroCarousel({
    super.key,
    required this.items,
    required this.height,
    this.scrollOffset,
  });

  final List<MediaDetails> items;
  final double height;

  /// Page scroll position, for parallax.
  final ValueListenable<double>? scrollOffset;

  @override
  ConsumerState<HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends ConsumerState<HeroCarousel>
    with TickerProviderStateMixin {
  static const _slideNoTrailer = Duration(seconds: 9);
  static const _maxTrailer = Duration(seconds: 45);

  /// Created on first trailer so nothing native spins up when trailers
  /// are off (or no slide has one).
  Player? _player;
  VideoController? _video;

  Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final p = Player(
      configuration: const PlayerConfiguration(
        title: 'Cinevora trailer',
        bufferSize: 16 * 1024 * 1024,
      ),
    );
    p.setVolume(_muted ? 0 : 100);
    _subs
      ..add(
        p.stream.playing.listen((playing) {
          if (playing && !_videoVisible && mounted && p.state.width != null) {
            _showVideo();
          }
        }),
      )
      ..add(
        p.stream.width.listen((w) {
          if (w != null && p.state.playing && !_videoVisible && mounted) {
            _showVideo();
          }
        }),
      )
      ..add(
        p.stream.completed.listen((done) {
          if (done && mounted) _next();
        }),
      );
    setState(() {
      _player = p;
      _video = VideoController(p);
    });
    return p;
  }

  late final AnimationController _kenBurns = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 22),
  )..forward();

  /// 0..1 progress of the current slide, drives the indicator bars.
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: _slideNoTrailer)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next();
        });

  int _index = 0;
  bool _videoVisible = false;
  bool _active = true;
  bool _muted = true;
  Timer? _trailerDelay;
  int _loadToken = 0;
  final _subs = <StreamSubscription<dynamic>>[];

  MediaDetails get _current => widget.items[_index];

  @override
  void initState() {
    super.initState();
    _muted = !ref.read(settingsProvider).trailerSound;
    _startSlide();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode turns off when the tab is hidden or a page covers it.
    final active = TickerMode.valuesOf(context).enabled;
    if (active != _active) {
      _active = active;
      if (active) {
        if (_videoVisible) _player?.play();
        _progress.forward();
      } else {
        _player?.pause();
        _progress.stop();
      }
    }
  }

  void _showVideo() {
    setState(() => _videoVisible = true);
    final dur = _player?.state.duration ?? Duration.zero;
    final slide = dur > Duration.zero && dur < _maxTrailer ? dur : _maxTrailer;
    _progress
      ..duration = slide
      ..forward(from: 0);
  }

  void _startSlide() {
    final token = ++_loadToken;
    _trailerDelay?.cancel();
    _videoVisible = false;
    _player?.stop();
    _kenBurns.forward(from: 0);
    _progress
      ..duration = _slideNoTrailer
      ..forward(from: 0);

    final settings = ref.read(settingsProvider);
    if (!settings.autoplayTrailers || _current.trailerYoutubeKeys.isEmpty) {
      return;
    }
    // Give the backdrop a moment on screen before the trailer takes over.
    _trailerDelay = Timer(const Duration(milliseconds: 1800), () async {
      final stream = await ref
          .read(youtubeTrailersProvider)
          .resolveFirst(_current.trailerYoutubeKeys);
      if (!mounted || token != _loadToken || stream == null) return;
      final player = _ensurePlayer();
      await player.open(Media(stream.video.toString()), play: _active);
      if (stream.audio != null) {
        await player.setAudioTrack(AudioTrack.uri(stream.audio.toString()));
      }
    });
  }

  void _go(int i) {
    if (widget.items.isEmpty) return;
    setState(() => _index = i % widget.items.length);
    _startSlide();
  }

  void _next() => _go(_index + 1);

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _player?.setVolume(_muted ? 0 : 100);
  }

  @override
  void dispose() {
    _trailerDelay?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    _kenBurns.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _current;
    final item = d.item;
    final saved = ref.watch(libraryKeysProvider).contains(item.key);
    final gutter = context.gutter;

    Widget parallax(Widget child) => widget.scrollOffset == null
        ? child
        : ValueListenableBuilder<double>(
            valueListenable: widget.scrollOffset!,
            child: child,
            builder: (_, o, c) => Transform.translate(
              offset: Offset(0, o.clamp(0, widget.height) * 0.45),
              child: c,
            ),
          );

    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Backdrop with Ken Burns.
          parallax(
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 900),
              child: AnimatedBuilder(
                key: ValueKey(item.key),
                animation: _kenBurns,
                builder: (_, c) => Transform.scale(
                  scale: 1.0 + 0.12 * Curves.easeOut.transform(_kenBurns.value),
                  alignment: Alignment(0.3 - 0.6 * _kenBurns.value, -0.2),
                  child: c,
                ),
                child: NetImage(
                  item.backdropUrl,
                  alignment: Alignment.topCenter,
                ),
              ),
            ),
          ),
          // Trailer.
          if (_video != null)
            parallax(
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _videoVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 1200),
                  curve: Curves.easeInOut,
                  child: ClipRect(
                    child: OverflowBox(
                      // Crop black bars by over-scaling slightly.
                      maxWidth: double.infinity,
                      maxHeight: double.infinity,
                      child: Transform.scale(
                        scale: 1.18,
                        child: Video(
                          controller: _video!,
                          controls: NoVideoControls,
                          fit: BoxFit.cover,
                          fill: Colors.transparent,
                          wakelock: false,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // Readability gradients.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0xE607080D),
                  Color(0x6607080D),
                  Colors.transparent,
                ],
                stops: [0, 0.45, 0.8],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [AppColors.background, Color(0x0007080D)],
                stops: [0, 0.45],
              ),
            ),
          ),
          // Copy and actions.
          Positioned(
            left: gutter,
            right: gutter,
            bottom: context.isCompact ? 36 : 64,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 500),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.08),
                      end: Offset.zero,
                    ).animate(a),
                    child: c,
                  ),
                ),
                layoutBuilder: (cur, prev) => Stack(
                  alignment: Alignment.bottomLeft,
                  children: [...prev, ?cur],
                ),
                child: _HeroCopy(
                  key: ValueKey(item.key),
                  details: d,
                  saved: saved,
                  muted: _muted,
                  showMute: _videoVisible,
                  onToggleMute: _toggleMute,
                  onToggleSaved: () =>
                      ref.read(libraryStoreProvider).toggle(item),
                ),
              ),
            ),
          ),
          // Slide indicators.
          Positioned(
            right: gutter,
            bottom: context.isCompact ? 14 : 28,
            child: Row(
              children: [
                for (var i = 0; i < widget.items.length; i++)
                  GestureDetector(
                    onTap: () => _go(i),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.only(left: 6),
                        width: i == _index ? 42 : 10,
                        height: 6,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: i == _index
                            ? AnimatedBuilder(
                                animation: _progress,
                                builder: (_, _) => FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: _progress.value,
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: AppColors.accent,
                                    ),
                                  ),
                                ),
                              )
                            : null,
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

class _HeroCopy extends StatelessWidget {
  const _HeroCopy({
    super.key,
    required this.details,
    required this.saved,
    required this.muted,
    required this.showMute,
    required this.onToggleMute,
    required this.onToggleSaved,
  });

  final MediaDetails details;
  final bool saved;
  final bool muted;
  final bool showMute;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleSaved;

  @override
  Widget build(BuildContext context) {
    final item = details.item;
    final t = Theme.of(context).textTheme;
    final compact = context.isCompact;
    final meta = [
      item.type.label,
      if (item.year != null) '${item.year}',
      ...item.genres.take(3),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            gradient: AppColors.accent,
            borderRadius: BorderRadius.circular(99),
          ),
          child: const Text(
            'TRENDING NOW',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w800,
            ),
          ),
        ).animate().fadeIn(duration: 400.ms).slideX(begin: -0.3),
        const SizedBox(height: 14),
        if (item.logoUrl != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: compact ? 80 : 130,
              maxWidth: compact ? 260 : 420,
            ),
            child: NetImage(
              item.logoUrl,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
            ),
          )
        else
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: (compact ? t.headlineLarge : t.displayMedium)?.copyWith(
              height: 1.05,
              shadows: const [Shadow(blurRadius: 24, color: Colors.black)],
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (item.rating != null && item.rating! > 0)
              RatingPill(item.rating!),
            Text(
              meta.join('  •  '),
              style: const TextStyle(
                color: Colors.white70,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        if (item.overview != null && !compact) ...[
          const SizedBox(height: 12),
          Text(
            item.overview!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, height: 1.45),
          ),
        ],
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            GlowButton(
              label: 'Watch now',
              icon: Icons.play_arrow_rounded,
              onPressed: () => context.openTitle(item),
            ),
            GlassButton(
              icon: saved
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_add_outlined,
              label: saved ? 'Saved' : 'My Library',
              active: saved,
              onPressed: onToggleSaved,
            ),
            if (showMute)
              GlassButton(
                icon: muted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                onPressed: onToggleMute,
              ).animate().fadeIn().scale(curve: Curves.easeOutBack),
          ],
        ),
      ],
    );
  }
}

/// Placeholder while hero items load.
class HeroSkeleton extends StatelessWidget {
  const HeroSkeleton({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        const Skeleton(radius: 0),
        Positioned(
          left: context.gutter,
          bottom: 64,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Skeleton(width: 110, height: 22),
              SizedBox(height: 16),
              Skeleton(width: 360, height: 70),
              SizedBox(height: 16),
              Skeleton(width: 280, height: 16),
              SizedBox(height: 24),
              Skeleton(width: 220, height: 48, radius: 99),
            ],
          ),
        ),
      ],
    ),
  );
}
