import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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

/// Network image with a skeleton while loading and a fade in.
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

  @override
  Widget build(BuildContext context) {
    if (url == null) {
      return Container(
        color: AppColors.surfaceHigh,
        alignment: Alignment.center,
        child: const Icon(Icons.movie_outlined, color: AppColors.textDim),
      );
    }
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      alignment: alignment ?? Alignment.center,
      fadeInDuration: const Duration(milliseconds: 350),
      placeholder: (_, _) => const Skeleton(radius: 0),
      errorWidget: (_, _, _) => Container(
        color: AppColors.surfaceHigh,
        child: const Icon(
          Icons.broken_image_outlined,
          color: AppColors.textDim,
        ),
      ),
    );
  }
}

/// Poster tile that lifts, glows and reveals its title on hover or focus
/// (mouse, touch, and D-pad on Android TV).
class PosterCard extends ConsumerStatefulWidget {
  const PosterCard({super.key, required this.item, this.width = 160});
  final MediaItem item;
  final double width;

  @override
  ConsumerState<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends ConsumerState<PosterCard> {
  bool _hot = false;

  /// Pointer position over the card, -1..1 on each axis, for the 3D tilt.
  Offset _tilt = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final saved = ref.watch(libraryKeysProvider).contains(item.key);
    return SizedBox(
      width: widget.width,
      child: MouseRegion(
        onHover: (e) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return;
          setState(
            () => _tilt = Offset(
              (e.localPosition.dx / box.size.width) * 2 - 1,
              (e.localPosition.dy / box.size.height) * 2 - 1,
            ),
          );
        },
        onExit: (_) => setState(() => _tilt = Offset.zero),
        child: TweenAnimationBuilder<Offset>(
          tween: Tween(end: _hot ? _tilt : Offset.zero),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          builder: (_, t, child) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateX(-t.dy * 0.12)
              ..rotateY(t.dx * 0.12),
            child: child,
          ),
          child: AnimatedScale(
            scale: _hot ? 1.07 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: (_hot ? AppColors.violet : Colors.black).withValues(
                      alpha: _hot ? 0.55 : 0.4,
                    ),
                    blurRadius: _hot ? 30 : 12,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Material(
                  color: AppColors.surface,
                  child: InkWell(
                    onTap: () => context.openTitle(item),
                    onHover: (v) => setState(() => _hot = v),
                    onFocusChange: (v) => setState(() => _hot = v),
                    child: AspectRatio(
                      aspectRatio: 2 / 3,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          NetImage(item.posterUrl),
                          // Title overlay fades in on hover.
                          AnimatedOpacity(
                            opacity: _hot || item.posterUrl == null ? 1 : 0,
                            duration: const Duration(milliseconds: 200),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.9),
                                  ],
                                  stops: const [0.45, 1],
                                ),
                              ),
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(
                                    [
                                      item.title,
                                      if (item.year != null) '(${item.year})',
                                    ].join(' '),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (item.rating != null && item.rating! > 0)
                            Positioned(
                              top: 8,
                              left: 8,
                              child: RatingPill(item.rating!),
                            ),
                          if (saved)
                            Positioned(
                              top: 8,
                              right: 8,
                              child:
                                  Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: const BoxDecoration(
                                      gradient: AppColors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.bookmark_rounded,
                                      size: 14,
                                    ),
                                  ).animate().scale(
                                    duration: 300.ms,
                                    curve: Curves.easeOutBack,
                                  ),
                            ),
                          // Moving sheen on hover.
                          if (_hot)
                            IgnorePointer(
                              child:
                                  const DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          Colors.transparent,
                                          Color(0x22FFFFFF),
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ).animate().slideX(
                                    begin: -1.2,
                                    end: 1.2,
                                    duration: 700.ms,
                                    curve: Curves.easeInOut,
                                  ),
                            ),
                          // Quick actions on hover: play glyph and library toggle.
                          if (_hot)
                            Center(
                              child:
                                  Container(
                                        width: 52,
                                        height: 52,
                                        decoration: BoxDecoration(
                                          gradient: AppColors.accent,
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: AppColors.violet
                                                  .withValues(alpha: 0.6),
                                              blurRadius: 20,
                                            ),
                                          ],
                                        ),
                                        child: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 30,
                                        ),
                                      )
                                      .animate()
                                      .fadeIn(duration: 160.ms)
                                      .scaleXY(
                                        begin: 0.6,
                                        curve: Curves.easeOutBack,
                                      ),
                            ),
                          if (_hot && !saved)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Tooltip(
                                message: 'Add to library',
                                child: InkResponse(
                                  radius: 18,
                                  onTap: () => ref
                                      .read(libraryStoreProvider)
                                      .toggle(item),
                                  child: Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.55,
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white24),
                                    ),
                                    child: const Icon(
                                      Icons.bookmark_add_outlined,
                                      size: 14,
                                    ),
                                  ),
                                ),
                              ).animate().fadeIn(duration: 150.ms),
                            ),
                        ],
                      ),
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

/// Section header with an accent bar.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.gutter, 8, context.gutter, 12),
    child: Row(
      children: [
        Container(
          width: 4,
          height: 22,
          decoration: BoxDecoration(
            gradient: AppColors.accent,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Horizontal row of posters with scroll arrows on wide screens.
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

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _page(int dir) {
    final target =
        (_scroll.offset + dir * _scroll.position.viewportDimension * 0.85)
            .clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = context.isCompact ? 120.0 : 160.0;
    final h = w * 1.5 + 24;
    if (widget.error != null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          widget.title,
          trailing: context.isWide
              ? Row(
                  children: [
                    IconButton(
                      onPressed: () => _page(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    IconButton(
                      onPressed: () => _page(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                )
              : null,
        ),
        SizedBox(
          height: h,
          child: widget.loading
              ? ListView.separated(
                  padding: EdgeInsets.symmetric(horizontal: context.gutter),
                  scrollDirection: Axis.horizontal,
                  itemCount: 8,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, _) =>
                      Skeleton(width: w, height: w * 1.5, radius: 16),
                )
              : ListView.separated(
                  controller: _scroll,
                  clipBehavior: Clip.none,
                  padding: EdgeInsets.symmetric(
                    horizontal: context.gutter,
                    vertical: 8,
                  ),
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, i) =>
                      PosterCard(item: widget.items[i], width: w)
                          .animate()
                          .fadeIn(
                            delay: (40 * i.clamp(0, 10)).ms,
                            duration: 400.ms,
                          )
                          .slideX(begin: 0.15, curve: Curves.easeOutCubic),
                ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}

/// Responsive poster grid used by Discover, Search and Library.
class PosterGrid extends StatelessWidget {
  const PosterGrid({super.key, required this.items, this.controller});
  final List<MediaItem> items;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: context.gutter, vertical: 8),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: context.isCompact ? 130 : 180,
          childAspectRatio: 2 / 3,
          mainAxisSpacing: 18,
          crossAxisSpacing: 16,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) =>
            LayoutBuilder(
                  builder: (_, c) =>
                      PosterCard(item: items[i], width: c.maxWidth),
                )
                .animate()
                .fadeIn(delay: (25 * (i % 20)).ms, duration: 350.ms)
                .scaleXY(begin: 0.92, curve: Curves.easeOutBack),
      ),
    );
  }
}
