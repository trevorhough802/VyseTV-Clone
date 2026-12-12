import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../widgets/media_cards.dart';
import '../sources/source_picker.dart';
import 'history_store.dart';

/// Landscape cards with progress for unfinished movies and episodes.
class ContinueWatchingRow extends ConsumerWidget {
  const ContinueWatchingRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(continueWatchingProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final w = context.isCompact ? 240.0 : 300.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Continue watching'),
        SizedBox(
          height: w * 9 / 16 + 56,
          child: ListView.separated(
            padding: EdgeInsets.symmetric(
              horizontal: context.gutter,
              vertical: 4,
            ),
            clipBehavior: Clip.none,
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (_, i) => _ResumeCard(progress: items[i], width: w)
                .animate()
                .fadeIn(delay: (50 * i.clamp(0, 8)).ms)
                .slideX(begin: 0.12, curve: Curves.easeOutCubic),
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}

class _ResumeCard extends ConsumerStatefulWidget {
  const _ResumeCard({required this.progress, required this.width});
  final WatchProgress progress;
  final double width;

  @override
  ConsumerState<_ResumeCard> createState() => _ResumeCardState();
}

class _ResumeCardState extends ConsumerState<_ResumeCard> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.progress;
    final left = p.duration - p.position;
    final subtitle = [
      if (p.season != null)
        'S${p.season.toString().padLeft(2, '0')}E${p.episode.toString().padLeft(2, '0')}',
      if (left.inMinutes > 0) '${left.inMinutes} min left',
    ].join('  ·  ');

    return SizedBox(
      width: widget.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedScale(
            scale: _hot ? 1.04 : 1,
            duration: const Duration(milliseconds: 200),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: (_hot ? AppColors.violet : Colors.black).withValues(
                      alpha: 0.5,
                    ),
                    blurRadius: _hot ? 26 : 10,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Material(
                  color: AppColors.surface,
                  child: InkWell(
                    onTap: () => showSourcePicker(context, p.request),
                    onLongPress: () => _menu(context),
                    onSecondaryTap: () => _menu(context),
                    onHover: (v) => setState(() => _hot = v),
                    onFocusChange: (v) => setState(() => _hot = v),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          NetImage(p.item.backdropUrl ?? p.item.posterUrl),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0xCC000000)],
                              ),
                            ),
                          ),
                          Center(
                            child: AnimatedScale(
                              scale: _hot ? 1.15 : 1,
                              duration: const Duration(milliseconds: 200),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _hot
                                      ? Colors.white
                                      : Colors.black.withValues(alpha: 0.45),
                                ),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 30,
                                  color: _hot ? Colors.black : Colors.white,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: LinearProgressIndicator(
                              value: p.fraction,
                              minHeight: 3,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation(
                                Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            p.item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            subtitle,
            maxLines: 1,
            style: const TextStyle(color: AppColors.textDim, fontSize: 12),
          ),
        ],
      ),
    );
  }

  void _menu(BuildContext context) {
    final p = widget.progress;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Details'),
              onTap: () {
                Navigator.of(ctx).pop();
                context.openTitle(p.item);
              },
            ),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline_rounded),
              title: const Text('Remove from Continue watching'),
              onTap: () {
                Navigator.of(ctx).pop();
                ref.read(historyStoreProvider).removeShow(p.item);
              },
            ),
          ],
        ),
      ),
    );
  }
}
