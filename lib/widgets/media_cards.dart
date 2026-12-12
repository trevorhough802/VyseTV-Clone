import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../features/library/library_store.dart';
import '../metadata/models.dart';
import 'effects.dart';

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
        final w = c.maxWidth.isFinite ? (c.maxWidth * dpr).round() : null;
        final h = w == null && c.maxHeight.isFinite
            ? (c.maxHeight * dpr).round()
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
  const PosterCard({super.key, required this.item, this.width = 160});
  final MediaItem item;
  final double width;

  @override
  ConsumerState<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends ConsumerState<PosterCard> {
  bool _hot = false;
  bool _down = false;

  /// Pointer position over the card, -1..1; a notifier so moving the mouse
  /// only repaints the transform, not the whole card.
  final _tilt = ValueNotifier(Offset.zero);

  @override
  void dispose() {
    _tilt.dispose();
    super.dispose();
  }

  void _setHot(bool v) {
    if (v == _hot) return;
    setState(() => _hot = v);
    if (!v) _tilt.value = Offset.zero;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final saved = ref.watch(
      libraryKeysProvider.select((k) => k.contains(item.key)),
    );
    final radius = BorderRadius.circular(Radii.card);

    final card = AnimatedContainer(
      duration: Motion.base,
      curve: Motion.emphasized,
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(borderRadius: radius),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: _hot ? 0.6 : 0.35),
            blurRadius: _hot ? 30 : 12,
            offset: Offset(0, _hot ? 16 : 6),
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
                          colors: const [Color(0x22FFFFFF), Color(0x00FFFFFF)],
                        ),
                      ),
                    ),
                  ),
                ),
              // Hairline edge.
              IgnorePointer(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: RoundedSuperellipseBorder(
                      borderRadius: radius,
                      side: BorderSide(
                        color: Colors.white.withValues(
                          alpha: _hot ? 0.22 : 0.07,
                        ),
                        width: 0.8,
                      ),
                    ),
                  ),
                ),
              ),
              if (saved || _hot)
                Positioned(
                  top: Space.x2,
                  right: Space.x2,
                  child: _SaveBadge(
                    saved: saved,
                    onTap: () => ref.read(libraryStoreProvider).toggle(item),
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
          onShowHoverHighlight: _setHot,
          onShowFocusHighlight: _setHot,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => context.openTitle(item),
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
              onTap: () => context.openTitle(item),
              onTapDown: (_) => setState(() => _down = true),
              onTapUp: (_) => setState(() => _down = false),
              onTapCancel: () => setState(() => _down = false),
              child: AnimatedScale(
                scale: _down ? 0.97 : (_hot ? 1.045 : 1),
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
        Expanded(child: Text(title, style: AppText.title2)),
        ?trailing,
      ],
    ),
  );
}

/// Horizontal shelf of posters. On desktop, paging arrows fade in on hover.
class MediaRow extends StatefulWidget {
  const MediaRow({
    super.key,
    required this.title,
    required this.items,
    this.loading = false,
    this.error,
  });

  final String title;
  final List<MediaItem> items;
  final bool loading;
  final Object? error;

  @override
  State<MediaRow> createState() => _MediaRowState();
}

class _MediaRowState extends State<MediaRow> {
  final _scroll = ScrollController();
  bool _hover = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _page(int dir) {
    if (!_scroll.hasClients) return;
    final target =
        (_scroll.offset + dir * _scroll.position.viewportDimension * 0.85)
            .clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(target, duration: Motion.page, curve: Motion.emphasized);
  }

  @override
  Widget build(BuildContext context) {
    final w = context.isCompact ? 118.0 : 168.0;
    final h = w * 1.5 + 36;
    if (widget.error != null) return const SizedBox.shrink();
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            widget.title,
            trailing: context.isWide
                ? AnimatedOpacity(
                    opacity: _hover ? 1 : 0,
                    duration: Motion.base,
                    child: Row(
                      children: [
                        _ArrowButton(
                          icon: Icons.chevron_left_rounded,
                          onTap: () => _page(-1),
                        ),
                        const SizedBox(width: Space.x2),
                        _ArrowButton(
                          icon: Icons.chevron_right_rounded,
                          onTap: () => _page(1),
                        ),
                      ],
                    ),
                  )
                : null,
          ),
          SizedBox(
            height: h,
            child: widget.loading
                ? ListView.separated(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.gutter,
                      vertical: Space.x2,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: 8,
                    separatorBuilder: (_, _) => const SizedBox(width: Space.x4),
                    itemBuilder: (_, _) => Skeleton(
                      width: w,
                      height: w * 1.5,
                      radius: Radii.card,
                    ),
                  )
                : ListView.separated(
                    controller: _scroll,
                    clipBehavior: Clip.none,
                    padding: EdgeInsets.symmetric(
                      horizontal: context.gutter,
                      vertical: Space.x3,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.items.length,
                    // Pre-build a little offscreen so fast scrolling is smooth.
                    scrollCacheExtent: ScrollCacheExtent.pixels(w * 4),
                    separatorBuilder: (_, _) => const SizedBox(width: Space.x4),
                    itemBuilder: (_, i) =>
                        PosterCard(item: widget.items[i], width: w)
                            .animate()
                            .fadeIn(
                              delay: (35 * i.clamp(0, 8)).ms,
                              duration: Motion.slow,
                              curve: Motion.emphasized,
                            )
                            .moveX(begin: 24, end: 0, curve: Motion.emphasized),
                  ),
          ),
          const SizedBox(height: Space.x6),
        ],
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.08),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: 32,
        height: 32,
        child: Icon(icon, size: 20, color: AppColors.label),
      ),
    ),
  );
}

/// Responsive poster grid used by Discover, Search and Library.
class PosterGrid extends StatelessWidget {
  const PosterGrid({super.key, required this.items, this.controller});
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
                  builder: (_, c) =>
                      PosterCard(item: items[i], width: c.maxWidth),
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
