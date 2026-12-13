import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/models.dart';
import '../../metadata/youtube_trailers.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import '../details/trailer_dialog.dart';
import '../discover/discover_page.dart';
import '../library/library_store.dart';

/// Full-bleed hero that cycles through featured titles.
///
/// Each slide opens on its backdrop (Ken Burns zoom + mouse parallax), then
/// cross-fades into the muted trailer as soon as real frames are playing.
/// The trailer is laid out at its own aspect ratio and cropped to cover the
/// hero, so it always fills edge to edge. Up-next thumbnails, hover arrows,
/// swipe and clickable genres make it browsable without leaving home.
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

enum _TrailerState { none, loading, playing, failed }

class _HeroCarouselState extends ConsumerState<HeroCarousel>
    with TickerProviderStateMixin {
  static const _slideNoTrailer = Duration(seconds: 9);

  Player? _player;
  VideoController? _video;
  final _subs = <StreamSubscription<dynamic>>[];

  late final AnimationController _kenBurns = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  )..forward();

  /// 0..1 progress of the current slide, drives the indicators.
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: _slideNoTrailer)
        ..addStatusListener((s) {
          // While a trailer plays its end (not this timer) advances.
          if (s == AnimationStatus.completed && !_videoVisible) _next();
        });

  final _mouse = ValueNotifier(Offset.zero);
  int _index = 0;
  int _dir = 1;
  double _aspect = 16 / 9;
  _TrailerState _trailer = _TrailerState.none;
  bool _active = true;
  bool _hover = false;
  bool _muted = true;
  Timer? _trailerDelay;
  Timer? _trailerTimeout;
  int _loadToken = 0;

  MediaDetails get _current => widget.items[_index];
  bool get _videoVisible => _trailer == _TrailerState.playing;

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
        if (_trailer == _TrailerState.playing ||
            _trailer == _TrailerState.loading) {
          _player?.play();
        } else {
          _progress.forward();
        }
      } else {
        _player?.pause();
        _progress.stop();
      }
    }
  }

  Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final p = Player(
      configuration: const PlayerConfiguration(
        title: 'Cinevora trailer',
        bufferSize: 24 * 1024 * 1024,
      ),
    );
    p.setVolume(_muted ? 0 : 100);
    _subs
      // Reveal only once frames are really advancing, so the fade never
      // shows an empty or half-sized texture.
      ..add(
        p.stream.position.listen((pos) {
          if (!mounted) return;
          if (_trailer == _TrailerState.loading &&
              pos > const Duration(milliseconds: 350) &&
              (p.state.width != null || pos > const Duration(seconds: 2))) {
            _showVideo();
          } else if (_videoVisible) {
            _progress.value = _trailerFraction;
          }
        }),
      )
      ..add(
        p.stream.width.listen((w) {
          final h = p.state.height;
          if (w != null && h != null && h > 0 && mounted) {
            setState(() => _aspect = w / h);
          }
        }),
      )
      ..add(
        p.stream.completed.listen((done) {
          if (done && _videoVisible && mounted) _next();
        }),
      )
      ..add(
        p.stream.error.listen((e) {
          // A broken stream mid-play: move on rather than sit frozen.
          if (_videoVisible && mounted && _active) _next();
        }),
      )
      ..add(
        p.stream.error.listen((e) {
          debugPrint('Hero trailer: $e');
          if (_trailer == _TrailerState.loading && mounted) {
            _trailerTimeout?.cancel();
            setState(() => _trailer = _TrailerState.failed);
            if (_active) _progress.forward();
          }
        }),
      );
    _player = p;
    _video = VideoController(p);
    return p;
  }

  void _showVideo() {
    _trailerTimeout?.cancel();
    setState(() => _trailer = _TrailerState.playing);
    // The slide now lasts exactly as long as the trailer: the indicator
    // follows playback and the carousel moves on when the trailer ends.
    _progress.stop();
    _progress.value = _trailerFraction;
  }

  double get _trailerFraction {
    final p = _player?.state;
    if (p == null || p.duration <= Duration.zero) return 0;
    return (p.position.inMilliseconds / p.duration.inMilliseconds).clamp(
      0.0,
      1.0,
    );
  }

  /// Resolves trailers for the next couple of slides in the background so
  /// they start instantly when their turn comes.
  void _prefetch() {
    if (!ref.read(settingsProvider).autoplayTrailers) return;
    final yt = ref.read(youtubeTrailersProvider);
    for (var k = 1; k <= 2 && k < widget.items.length; k++) {
      final next = widget.items[(_index + k) % widget.items.length];
      if (next.trailerYoutubeKeys.isNotEmpty) {
        yt.resolveFirst(next.trailerYoutubeKeys).ignore();
      }
    }
  }

  void _startSlide() {
    final token = ++_loadToken;
    _trailerDelay?.cancel();
    _trailerTimeout?.cancel();
    _trailer = _TrailerState.none;
    _player?.stop();
    _kenBurns.forward(from: 0);
    _progress
      ..duration = _slideNoTrailer
      ..value = 0;

    final settings = ref.read(settingsProvider);
    if (!settings.autoplayTrailers || _current.trailerYoutubeKeys.isEmpty) {
      if (_active) _progress.forward();
      _prefetch();
      return;
    }
    _trailer = _TrailerState.loading;

    // Hold the slide while the trailer is found and buffers (the old timer
    // ran out first on slow lookups, so most trailers never got to play),
    // but give up after a while and fall back to the backdrop timer.
    void giveUp() {
      if (!mounted || token != _loadToken || _videoVisible) return;
      _player?.stop();
      setState(() => _trailer = _TrailerState.failed);
      if (_active) _progress.forward();
    }

    _trailerTimeout = Timer(const Duration(seconds: 20), giveUp);
    final resolving = ref
        .read(youtubeTrailersProvider)
        .resolveFirst(_current.trailerYoutubeKeys);
    // Let the backdrop breathe before the trailer takes over.
    _trailerDelay = Timer(const Duration(milliseconds: 1200), () async {
      final stream = await resolving;
      if (!mounted || token != _loadToken) return;
      if (stream == null) return giveUp();
      setState(() => _aspect = stream.aspectRatio);
      final player = _ensurePlayer();
      await player.open(Media(stream.video.toString()), play: _active);
      if (!mounted || token != _loadToken) return;
      if (stream.audio != null) {
        await player.setAudioTrack(AudioTrack.uri(stream.audio.toString()));
      }
      _prefetch();
    });
  }

  void _go(int i, {int? dir}) {
    if (widget.items.isEmpty) return;
    final n = widget.items.length;
    final next = ((i % n) + n) % n;
    setState(() {
      _dir = dir ?? (next >= _index ? 1 : -1);
      _index = next;
    });
    _startSlide();
  }

  void _next() => _go(_index + 1, dir: 1);
  void _prev() => _go(_index - 1, dir: -1);

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _player?.setVolume(_muted ? 0 : 100);
  }

  @override
  void dispose() {
    _trailerDelay?.cancel();
    _trailerTimeout?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    _kenBurns.dispose();
    _progress.dispose();
    _mouse.dispose();
    super.dispose();
  }

  Widget _parallax(Widget child, {double depth = 1}) {
    Widget out = ValueListenableBuilder<Offset>(
      valueListenable: _mouse,
      child: child,
      builder: (_, m, c) => TweenAnimationBuilder<Offset>(
        tween: Tween(end: m),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        child: c,
        builder: (_, o, c) => Transform.translate(
          offset: Offset(-o.dx * 18 * depth, -o.dy * 10 * depth),
          child: Transform.scale(scale: 1 + 0.04 * depth, child: c),
        ),
      ),
    );
    if (widget.scrollOffset != null) {
      out = ValueListenableBuilder<double>(
        valueListenable: widget.scrollOffset!,
        child: out,
        builder: (_, o, c) => Transform.translate(
          offset: Offset(0, o.clamp(0, widget.height) * 0.45),
          child: c,
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final d = _current;
    final item = d.item;
    final saved = ref.watch(libraryKeysProvider).contains(item.key);
    final gutter = context.gutter;
    final wide = context.isWide;
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) {
        setState(() => _hover = false);
        _mouse.value = Offset.zero;
      },
      onHover: reduceMotion
          ? null
          : (e) {
              final box = context.findRenderObject() as RenderBox?;
              if (box == null) return;
              final s = box.size;
              _mouse.value = Offset(
                (e.localPosition.dx / s.width) * 2 - 1,
                (e.localPosition.dy / s.height) * 2 - 1,
              );
            },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragEnd: (e) {
          final v = e.primaryVelocity ?? 0;
          if (v < -250) _next();
          if (v > 250) _prev();
        },
        child: SizedBox(
          height: widget.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Backdrop with Ken Burns and a directional slide-in.
              ClipRect(
                child: _parallax(
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 900),
                    switchInCurve: Motion.emphasized,
                    switchOutCurve: Motion.exit,
                    // Fill the hero: the default layout would let a wide
                    // image shrink to its own aspect on tall screens.
                    layoutBuilder: (cur, prev) =>
                        Stack(fit: StackFit.expand, children: [...prev, ?cur]),
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: ScaleTransition(
                        scale: Tween(begin: 1.08, end: 1.0).animate(a),
                        child: c,
                      ),
                    ),
                    child: AnimatedBuilder(
                      key: ValueKey(item.key),
                      animation: _kenBurns,
                      builder: (_, c) {
                        final t = Curves.easeOut.transform(_kenBurns.value);
                        return Transform.scale(
                          scale: 1.0 + 0.12 * t,
                          alignment: Alignment(
                            0.3 * _dir - 0.6 * t * _dir,
                            -0.2,
                          ),
                          child: c,
                        );
                      },
                      child: NetImage(
                        item.backdropUrl,
                        alignment: Alignment.topCenter,
                      ),
                    ),
                  ),
                ),
              ),
              // Trailer: laid out at its own aspect, cropped to cover.
              if (_video != null)
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _videoVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 1100),
                    curve: Curves.easeInOut,
                    child: ClipRect(
                      child: _parallax(
                        SizedBox.expand(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              width: 1920,
                              height: 1920 / _aspect,
                              child: Video(
                                controller: _video!,
                                controls: NoVideoControls,
                                fit: BoxFit.cover,
                                fill: Colors.black,
                                wakelock: false,
                              ),
                            ),
                          ),
                        ),
                        depth: 0.6,
                      ),
                    ),
                  ),
                ),
              // Readability: side scrim, bottom fade, top vignette.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xF20A0A0D),
                      Color(0x990A0A0D),
                      Color(0x000A0A0D),
                    ],
                    stops: [0, 0.42, 0.75],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [AppColors.background, Color(0x000A0A0D)],
                    stops: [0, 0.5],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x800A0A0D), Color(0x000A0A0D)],
                    stops: [0, 0.22],
                  ),
                ),
              ),
              // Copy and actions.
              Positioned(
                left: gutter,
                right: wide ? null : gutter,
                bottom: context.isCompact ? 40 : (wide ? 132 : 64),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: AnimatedSwitcher(
                    duration: Motion.slow,
                    switchInCurve: Motion.emphasized,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(0.04 * _dir, 0.03),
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
                      rank: _index + 1,
                      saved: saved,
                      muted: _muted,
                      trailer: _trailer,
                      onToggleMute: _toggleMute,
                      onToggleSaved: () =>
                          ref.read(libraryActionsProvider).toggle(item),
                    ),
                  ),
                ),
              ),
              // Hover arrows.
              if (!context.isCompact) ...[
                _Arrow(left: true, visible: _hover, onTap: _prev),
                _Arrow(left: false, visible: _hover, onTap: _next),
              ],
              // Up-next rail (desktop) or progress dots (phone).
              Positioned(
                left: wide ? gutter : null,
                right: gutter,
                bottom: context.isCompact ? 16 : 28,
                child: wide
                    ? _UpNextRail(
                        items: widget.items,
                        index: _index,
                        progress: _progress,
                        onTap: _go,
                      )
                    : _Dots(
                        count: widget.items.length,
                        index: _index,
                        progress: _progress,
                        onTap: _go,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCopy extends StatelessWidget {
  const _HeroCopy({
    super.key,
    required this.details,
    required this.rank,
    required this.saved,
    required this.muted,
    required this.trailer,
    required this.onToggleMute,
    required this.onToggleSaved,
  });

  final MediaDetails details;
  final int rank;
  final bool saved;
  final bool muted;
  final _TrailerState trailer;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleSaved;

  @override
  Widget build(BuildContext context) {
    final item = details.item;
    final compact = context.isCompact;
    final runtime = details.runtime;
    final meta = [
      item.type.label,
      if (item.year != null) '${item.year}',
      if (runtime != null && runtime > 0)
        runtime >= 60 ? '${runtime ~/ 60}h ${runtime % 60}m' : '${runtime}m',
      if (item.type == MediaType.series && details.seasons.isNotEmpty)
        '${details.seasons.length} season${details.seasons.length == 1 ? '' : 's'}',
    ];

    final ease = Motion.emphasized;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'NO. $rank IN ${item.type == MediaType.movie ? 'MOVIES' : 'TV'} TODAY',
              style: AppText.eyebrow.copyWith(color: AppColors.label),
            ),
            const SizedBox(width: Space.x3),
            AnimatedSwitcher(
              duration: Motion.base,
              child: switch (trailer) {
                _TrailerState.playing => const _Badge(
                  key: ValueKey('p'),
                  icon: Icons.graphic_eq_rounded,
                  label: 'Trailer',
                  live: true,
                ),
                _ => const SizedBox.shrink(),
              },
            ),
          ],
        ).animate().fadeIn(duration: Motion.slow, curve: ease),
        const SizedBox(height: Space.x3),
        if (item.logoUrl != null)
          ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: compact ? 76 : 132,
                  maxWidth: compact ? 260 : 420,
                ),
                child: NetImage(
                  item.logoUrl,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomLeft,
                ),
              )
              .animate()
              .fadeIn(delay: 60.ms, duration: Motion.slow, curve: ease)
              .moveY(begin: 10, end: 0, curve: ease)
        else
          Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: compact
                    ? AppText.largeTitle
                    : AppText.hero.copyWith(
                        fontSize: context.width > 1300 ? 60 : 50,
                      ),
              )
              .animate()
              .fadeIn(delay: 60.ms, duration: Motion.slow, curve: ease)
              .moveY(begin: 10, end: 0, curve: ease),
        const SizedBox(height: Space.x3),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x1,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (item.rating != null && item.rating! > 0) ...[
              const Icon(Icons.star_rounded, size: 15, color: AppColors.gold),
              Text(
                item.rating!.toStringAsFixed(1),
                style: AppText.callout.copyWith(fontWeight: FontWeight.w600),
              ),
              const Text('·', style: AppText.callout),
            ],
            Text(
              [...meta, ...item.genres.take(compact ? 2 : 3)].join('  ·  '),
              style: AppText.callout.copyWith(color: const Color(0xCCFFFFFF)),
            ),
          ],
        ).animate().fadeIn(delay: 120.ms, duration: Motion.slow, curve: ease),
        if (item.overview != null && !compact) ...[
          const SizedBox(height: Space.x3),
          Text(
            item.overview!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(color: const Color(0xB3FFFFFF)),
          ).animate().fadeIn(delay: 160.ms, duration: Motion.slow, curve: ease),
        ],
        const SizedBox(height: Space.x5),
        Wrap(
              spacing: Space.x3,
              runSpacing: Space.x3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                GlowButton(
                  label: compact ? 'Watch' : 'Watch Now',
                  icon: Icons.play_arrow_rounded,
                  onPressed: () => context.openTitle(item),
                ),
                if (details.trailerYoutubeKeys.isNotEmpty)
                  GlassButton(
                    icon: Icons.movie_outlined,
                    label: compact ? null : 'Trailer',
                    onPressed: () =>
                        showTrailer(context, details.trailerYoutubeKeys),
                  ),
                GlassButton(
                  icon: saved ? Icons.check_rounded : Icons.add_rounded,
                  active: saved,
                  onPressed: onToggleSaved,
                ),
                if (trailer == _TrailerState.playing)
                  GlassButton(
                    icon: muted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    onPressed: onToggleMute,
                  ).animate().fadeIn(duration: Motion.base),
                if (!compact)
                  for (final g in item.genres.take(2))
                    Pill(
                      label: g,
                      onTap: () => context.openGenre(item.type, g),
                    ),
              ],
            )
            .animate()
            .fadeIn(delay: 200.ms, duration: Motion.slow, curve: ease)
            .moveY(begin: 8, end: 0, curve: ease),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    super.key,
    required this.icon,
    required this.label,
    this.live = false,
  });
  final IconData icon;
  final String label;
  final bool live;

  @override
  Widget build(BuildContext context) {
    Widget ic = Icon(icon, size: 14, color: live ? AppColors.green : null);
    if (live) {
      ic = ic
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scaleXY(begin: 0.8, end: 1.15, duration: 700.ms);
    }
    return Glass(
      radius: 99,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ic,
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.left,
    required this.visible,
    required this.onTap,
  });
  final bool left;
  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Positioned(
    left: left ? 12 : null,
    right: left ? null : 12,
    top: 0,
    bottom: 0,
    child: Center(
      child: AnimatedSlide(
        offset: visible ? Offset.zero : Offset(left ? -0.6 : 0.6, 0),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          child: GlassButton(
            icon: left
                ? Icons.chevron_left_rounded
                : Icons.chevron_right_rounded,
            onPressed: onTap,
          ),
        ),
      ),
    ),
  );
}

/// Thumbnails of every slide; the active one grows and shows progress.
class _UpNextRail extends StatelessWidget {
  const _UpNextRail({
    required this.items,
    required this.index,
    required this.progress,
    required this.onTap,
  });
  final List<MediaDetails> items;
  final int index;
  final Animation<double> progress;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomRight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < items.length; i++)
              _Thumb(
                    item: items[i].item,
                    active: i == index,
                    progress: progress,
                    onTap: () => onTap(i),
                  )
                  .animate()
                  .fadeIn(delay: (40 * i).ms, duration: Motion.slow)
                  .moveY(begin: 12, end: 0, curve: Motion.emphasized),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb({
    required this.item,
    required this.active,
    required this.progress,
    required this.onTap,
  });
  final MediaItem item;
  final bool active;
  final Animation<double> progress;
  final VoidCallback onTap;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.active;
    final w = a ? 148.0 : (_hot ? 116.0 : 108.0);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hot = true),
      onExit: (_) => setState(() => _hot = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Motion.slow,
          curve: Motion.emphasized,
          margin: const EdgeInsets.only(left: Space.x2),
          width: w,
          height: w * 9 / 16,
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(Radii.md),
              side: BorderSide(
                color: a
                    ? Colors.white.withValues(alpha: 0.85)
                    : Colors.white.withValues(alpha: _hot ? 0.3 : 0.1),
                width: a ? 1.5 : 0.8,
              ),
            ),
            shadows: const [
              BoxShadow(
                color: Color(0x80000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              NetImage(widget.item.backdropUrl),
              AnimatedOpacity(
                opacity: a || _hot ? 0 : 0.5,
                duration: Motion.base,
                child: const ColoredBox(color: Colors.black),
              ),
              if (a)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: AnimatedBuilder(
                    animation: widget.progress,
                    builder: (_, _) => FractionallySizedBox(
                      widthFactor: widget.progress.value,
                      child: Container(
                        height: 3,
                        decoration: const BoxDecoration(color: Colors.white),
                      ),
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

class _Dots extends StatelessWidget {
  const _Dots({
    required this.count,
    required this.index,
    required this.progress,
    required this.onTap,
  });
  final int count;
  final int index;
  final Animation<double> progress;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < count; i++)
        GestureDetector(
          onTap: () => onTap(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            margin: const EdgeInsets.only(left: 6),
            width: i == index ? 36 : 8,
            height: 6,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(6),
            ),
            child: i == index
                ? AnimatedBuilder(
                    animation: progress,
                    builder: (_, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress.value,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(color: Colors.white),
                      ),
                    ),
                  )
                : null,
          ),
        ),
    ],
  );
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
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
