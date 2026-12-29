import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../features/library/add_to_list_sheet.dart';
import '../features/library/episode_tracker.dart';
import '../features/library/library_store.dart';
import '../metadata/models.dart';
import 'effects.dart';
import 'rail.dart';

extension MediaNav on BuildContext {
  void openTitle(MediaItem item) => push(
    '/title/${item.type.stremio}/${Uri.encodeComponent(item.id)}',
    extra: item,
  );

  void openPerson(String id) => push('/person/${Uri.encodeComponent(id)}');
}

/// Network image, decoded at the size it is shown (not the full source
/// resolution) and cached on disk, with a quiet fade-in.
class NetImage extends StatelessWidget {
  const NetImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.alignment,
  });
  final String? url;
  final BoxFit fit;
  final Alignment? alignment;

  /// Screenshot tests swap network images for generated artwork.
  @visibleForTesting
  static Widget Function(String url, BoxFit fit)? debugBuilder;

  static const _placeholder = ColoredBox(color: AppColors.surfaceHigh);

  /// Rounds a decode size up to a coarse bucket. The image cache keys on
  /// the decode size, so exact sizes meant every window resize, and every
  /// slightly different card size for the same poster, decoded the image
  /// again and kept another copy in memory. Buckets let those share one.
  @visibleForTesting
  static int decodeBucket(double px) {
    if (px <= 0) return 1;
    final step = px <= 512 ? 64 : (px <= 1280 ? 128 : 256);
    return ((px / step).ceil() * step);
  }

  @override
  Widget build(BuildContext context) {
    if (url != null && debugBuilder != null) return debugBuilder!(url!, fit);
    if (url == null) {
      return const ColoredBox(
        color: AppColors.surfaceHigh,
        child: Center(
          child: Icon(Icons.movie_outlined, color: AppColors.textFaint),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        // Decode no larger than needed: big savings in memory and jank
        // for poster grids and rows.
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final w = c.maxWidth.isFinite ? decodeBucket(c.maxWidth * dpr) : null;
        final h = w == null && c.maxHeight.isFinite
            ? decodeBucket(c.maxHeight * dpr)
            : null;
        return CachedNetworkImage(
          imageUrl: url!,
          fit: fit,
          alignment: alignment ?? Alignment.center,
          memCacheWidth: w,
          memCacheHeight: h,
          fadeInDuration: const Duration(milliseconds: 260),
          fadeInCurve: Motion.standard,
          placeholder: (_, _) => _placeholder,
          errorWidget: (_, _, _) => const ColoredBox(
            color: AppColors.surfaceHigh,
            child: Center(
              child: Icon(
                Icons.image_not_supported_outlined,
                color: AppColors.textFaint,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Poster tile. On hover or focus it lifts toward the viewer with a soft
/// shadow, a gentle tilt and a moving highlight, and reveals its title.
class PosterCard extends ConsumerStatefulWidget {
  const PosterCard({
    super.key,
    required this.item,
    this.width = 160,
    this.onOpen,
  });
  final MediaItem item;
  final double width;

  /// Called just before the title's page opens.
  final VoidCallback? onOpen;

  @override
  ConsumerState<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends ConsumerState<PosterCard> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off a
  // focused card doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;
  bool _down = false;

  /// Pointer position over the card, -1..1; a notifier so moving the mouse
  /// only repaints the transform, not the whole card.
  final _tilt = ValueNotifier(Offset.zero);

  @override
  void dispose() {
    _tilt.dispose();
    super.dispose();
  }

  void _open() {
    widget.onOpen?.call();
    context.openTitle(widget.item);
  }

  void _setHover(bool v) {
    if (v == _hover) return;
    setState(() => _hover = v);
    // Tilt follows the pointer only.
    if (!v) _tilt.value = Offset.zero;
  }

  void _setFocus(bool v) {
    if (v == _focus) return;
    setState(() => _focus = v);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final saved = ref.watch(
      libraryKeysProvider.select((k) => k.contains(item.key)),
    );
    final waiting = item.type == MediaType.series
        ? ref.watch(newEpisodeCountsProvider.select((m) => m[item.key] ?? 0))
        : 0;
    final radius = BorderRadius.circular(Radii.card);

    final card = AnimatedContainer(
      duration: Motion.base,
      curve: Motion.emphasized,
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(borderRadius: radius),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: _hot ? 0.65 : 0.35),
            blurRadius: _hot ? 34 : 12,
            offset: Offset(0, _hot ? 18 : 6),
          ),
          // Focus bloom: the accent glowing out from under the card.
          BoxShadow(
            color: AppColors.indigo.withValues(alpha: _hot ? 0.45 : 0),
            blurRadius: _hot ? 40 : 0,
            spreadRadius: _hot ? -2 : -12,
            offset: Offset(0, _hot ? 10 : 0),
          ),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              NetImage(item.posterUrl),
              // Title scrim, shown on hover or when there's no art.
              AnimatedOpacity(
                opacity: _hot || item.posterUrl == null ? 1 : 0,
                duration: Motion.base,
                curve: Motion.standard,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xE6000000)],
                      stops: [0.5, 1],
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(Space.x3),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.headline.copyWith(
                              fontSize: 13.5,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              if (item.rating != null && item.rating! > 0) ...[
                                const Icon(
                                  Icons.star_rounded,
                                  size: 12,
                                  color: AppColors.gold,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  item.rating!.toStringAsFixed(1),
                                  style: AppText.footnote.copyWith(
                                    fontSize: 11,
                                    color: AppColors.label,
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              if (item.year != null)
                                Text(
                                  '${item.year}',
                                  style: AppText.footnote.copyWith(
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Specular highlight that follows the pointer.
              if (_hot)
                IgnorePointer(
                  child: ValueListenableBuilder<Offset>(
                    valueListenable: _tilt,
                    builder: (_, t, _) => DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(t.dx, t.dy),
                          radius: 1.1,
                          colors: const [Color(0x2EFFFFFF), Color(0x00FFFFFF)],
                        ),
                      ),
                    ),
                  ),
                ),
              // Edge: a hairline at rest, a lit accent rim on focus.
              IgnorePointer(
                child: CustomPaint(
                  painter: RimPainter(
                    radius: Radii.card,
                    width: _hot ? 1.4 : 0.8,
                    gradient: _hot
                        ? AppColors.focusRim
                        : const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0x2EFFFFFF), Color(0x0AFFFFFF)],
                          ),
                  ),
                ),
              ),
              if (waiting > 0)
                Positioned(
                  top: Space.x2,
                  left: Space.x2,
                  child: _NewCountDot(waiting),
                ),
              if (saved || _hot)
                Positioned(
                  top: Space.x2,
                  right: Space.x2,
                  child: _SaveBadge(
                    saved: saved,
                    onTap: () => ref.read(libraryActionsProvider).toggle(item),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    return SizedBox(
      width: widget.width,
      child: RepaintBoundary(
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: _setHover,
          onShowFocusHighlight: _setFocus,
          shortcuts: const {
            // The keyboard's menu key, like a right click or long press.
            SingleActivator(LogicalKeyboardKey.contextMenu): _ListsIntent(),
            SingleActivator(LogicalKeyboardKey.f10, shift: true):
                _ListsIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => _open(),
            ),
            _ListsIntent: CallbackAction<_ListsIntent>(
              onInvoke: (_) => showAddToList(context, item),
            ),
          },
          child: MouseRegion(
            onHover: (e) {
              final box = context.findRenderObject() as RenderBox?;
              if (box == null || !box.hasSize) return;
              _tilt.value = Offset(
                (e.localPosition.dx / box.size.width) * 2 - 1,
                (e.localPosition.dy / box.size.height) * 2 - 1,
              );
            },
            child: GestureDetector(
              onTap: _open,
              onLongPress: () => showAddToList(context, item),
              onSecondaryTap: () => showAddToList(context, item),
              onTapDown: (_) => setState(() => _down = true),
              onTapUp: (_) => setState(() => _down = false),
              onTapCancel: () => setState(() => _down = false),
              child: AnimatedScale(
                scale: _down ? 0.97 : (_hot ? 1.06 : 1),
                duration: Motion.base,
                curve: Motion.emphasized,
                child: ValueListenableBuilder<Offset>(
                  valueListenable: _tilt,
                  child: card,
                  builder: (_, t, child) => TweenAnimationBuilder<Offset>(
                    tween: Tween(end: t),
                    duration: Motion.base,
                    curve: Motion.emphasized,
                    child: child,
                    builder: (_, o, child) => Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.001)
                        ..rotateX(-o.dy * 0.06)
                        ..rotateY(o.dx * 0.06),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the "Add to list" sheet for the focused poster.
class _ListsIntent extends Intent {
  const _ListsIntent();
}

/// Count of new episodes waiting, as a small glowing ice dot.
class _NewCountDot extends StatelessWidget {
  const _NewCountDot(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$count new episode${count == 1 ? '' : 's'}',
    child: Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.ice,
        borderRadius: BorderRadius.circular(Radii.pill),
        boxShadow: [
          BoxShadow(
            color: AppColors.ice.withValues(alpha: 0.7),
            blurRadius: 12,
          ),
        ],
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: AppText.footnote.copyWith(
          color: AppColors.background,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _SaveBadge extends StatelessWidget {
  const _SaveBadge({required this.saved, required this.onTap});
  final bool saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: saved ? 'In library' : 'Add to library',
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: saved ? Colors.white : Colors.black.withValues(alpha: 0.55),
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.hairline, width: 0.8),
        ),
        child: Icon(
          saved ? Icons.check_rounded : Icons.add_rounded,
          size: 17,
          color: saved ? Colors.black : Colors.white,
        ),
      ),
    ).animate().fadeIn(duration: Motion.fast).scaleXY(begin: 0.8),
  );
}

/// Row header: title with an optional trailing control.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      context.gutter,
      Space.x2,
      context.gutter,
      Space.x3,
    ),
    child: Row(
      children: [
        Flexible(
          flex: 12,
          child: Text(
            title,
            style: AppText.title2,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: Space.x3),
        const Expanded(flex: 1, child: TitleRule()),
        if (trailing != null) ...[const SizedBox(width: Space.x3), trailing!],
      ],
    ),
  );
}

/// Horizontal shelf of posters. With [ranked], each poster stands beside
/// a large outlined rank numeral, for "Top 10" rows.
class MediaRow extends StatelessWidget {
  const MediaRow({
    super.key,
    required this.title,
    required this.items,
    this.subtitle,
    this.loading = false,
    this.error,
    this.ranked = false,
  });

  final String title;
  final String? subtitle;
  final List<MediaItem> items;
  final bool loading;
  final Object? error;
  final bool ranked;

  @override
  Widget build(BuildContext context) {
    final w = context.isCompact ? 118.0 : 172.0;
    final h = w * 1.5 + Space.x8;
    if (error != null) return const SizedBox.shrink();
    final list = ranked ? items.take(10).toList() : items;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x6),
      child: Rail(
        title: title,
        subtitle: subtitle,
        height: h,
        spacing: ranked ? Space.x2 : Space.x4,
        itemCount: loading ? 8 : list.length,
        itemBuilder: (_, i) {
          if (loading) {
            return Skeleton(width: w, height: w * 1.5, radius: Radii.card);
          }
          final card = PosterCard(item: list[i], width: w);
          final child = ranked
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _RankNumeral(rank: i + 1, height: w * 1.5),
                    card,
                  ],
                )
              : card;
          return child
              .animate()
              .fadeIn(
                delay: (35 * i.clamp(0, 8)).ms,
                duration: Motion.slow,
                curve: Motion.emphasized,
              )
              .moveX(begin: 24, end: 0, curve: Motion.emphasized);
        },
      ),
    );
  }
}

/// Large outlined numeral used by ranked rows.
class _RankNumeral extends StatelessWidget {
  const _RankNumeral({required this.rank, required this.height});
  final int rank;
  final double height;

  @override
  Widget build(BuildContext context) {
    final size = height * 0.62;
    final style = TextStyle(
      fontFamily: 'InterDisplay',
      fontWeight: FontWeight.w800,
      fontSize: size,
      height: 0.8,
      letterSpacing: -size * 0.08,
    );
    return Transform.translate(
      offset: Offset(size * 0.12, 0),
      child: Stack(
        children: [
          Text(
            '$rank',
            style: style.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = Colors.white.withValues(alpha: 0.55),
            ),
          ),
          Text(
            '$rank',
            style: style.copyWith(
              foreground: Paint()
                ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.background.withValues(alpha: 0.9),
                    AppColors.background.withValues(alpha: 0.2),
                  ],
                ).createShader(Rect.fromLTWH(0, 0, size, size)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Responsive poster grid used by Discover, Search and Library.
class PosterGrid extends StatelessWidget {
  const PosterGrid({
    super.key,
    required this.items,
    this.controller,
    this.onOpen,
  });
  final VoidCallback? onOpen;
  final List<MediaItem> items;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: context.gutter,
        vertical: Space.x2,
      ),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: context.isCompact ? 124 : 184,
          childAspectRatio: 2 / 3,
          mainAxisSpacing: Space.x6,
          crossAxisSpacing: Space.x4,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) =>
            LayoutBuilder(
                  builder: (_, c) => PosterCard(
                    item: items[i],
                    width: c.maxWidth,
                    onOpen: onOpen,
                  ),
                )
                .animate()
                .fadeIn(
                  delay: (20 * (i % 18)).ms,
                  duration: Motion.slow,
                  curve: Motion.emphasized,
                )
                .moveY(begin: 12, end: 0, curve: Motion.emphasized),
      ),
    );
  }
}

/// Placeholder shaped like a [PosterGrid] while its titles load.
class PosterGridSkeleton extends StatelessWidget {
  const PosterGridSkeleton({super.key, this.count = 12});
  final int count;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(
      horizontal: context.gutter,
      vertical: Space.x2,
    ),
    sliver: SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: context.isCompact ? 124 : 184,
        childAspectRatio: 2 / 3,
        mainAxisSpacing: Space.x6,
        crossAxisSpacing: Space.x4,
      ),
      itemCount: count,
      itemBuilder: (_, _) => const Skeleton(radius: Radii.card),
    ),
  );
}
