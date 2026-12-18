import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../sources/models.dart';
import '../../widgets/media_cards.dart';
import '../../widgets/rail.dart';
import '../sources/source_picker.dart';
import 'episode_tracker.dart';

/// Home row: library shows with episodes that aired since the user last
/// watched. Tapping a card plays the next episode.
class NewEpisodesRow extends ConsumerWidget {
  const NewEpisodesRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(newEpisodesProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final w = context.isCompact ? 264.0 : 340.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x6),
      child: Rail(
        title: 'New episodes',
        subtitle: 'From shows in your library',
        height: w * 9 / 16 + Space.x6,
        itemCount: items.length,
        itemBuilder: (_, i) => NewEpisodeCard(entry: items[i], width: w)
            .animate()
            .fadeIn(
              delay: (50 * i.clamp(0, 8)).ms,
              duration: Motion.slow,
              curve: Motion.emphasized,
            )
            .moveX(begin: 28, end: 0, curve: Motion.emphasized),
      ),
    );
  }
}

class NewEpisodeCard extends StatefulWidget {
  const NewEpisodeCard({super.key, required this.entry, required this.width});
  final NewEpisodes entry;
  final double width;

  @override
  State<NewEpisodeCard> createState() => _NewEpisodeCardState();
}

class _NewEpisodeCardState extends State<NewEpisodeCard> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;
  bool _down = false;

  void _play() {
    final n = widget.entry;
    showSourcePicker(
      context,
      StreamRequest(
        item: n.info.show,
        season: n.season,
        episode: n.episode,
        episodeTitle: n.title,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.entry;
    final show = n.info.show;
    final radius = BorderRadius.circular(Radii.lg);
    final detail = [
      'S${n.season} E${n.episode}',
      if (n.title != null && !context.isCompact) n.title!,
      if (n.count > 1) '${n.count} new',
    ].join('  ·  ');

    return Semantics(
      button: true,
      label:
          '${show.title}, season ${n.season} episode ${n.episode}, '
          '${n.count} new episode${n.count == 1 ? '' : 's'}',
      excludeSemantics: true,
      child: SizedBox(
        width: widget.width,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => _play(),
            ),
          },
          child: GestureDetector(
            onTap: _play,
            onLongPress: () => context.openTitle(show),
            onSecondaryTap: () => context.openTitle(show),
            onTapDown: (_) => setState(() => _down = true),
            onTapUp: (_) => setState(() => _down = false),
            onTapCancel: () => setState(() => _down = false),
            child: AnimatedScale(
              scale: _down ? 0.97 : (_hot ? 1.035 : 1),
              duration: Motion.base,
              curve: Motion.emphasized,
              child: AnimatedContainer(
                duration: Motion.base,
                curve: Motion.emphasized,
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(borderRadius: radius),
                  shadows: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: _hot ? 0.6 : 0.35),
                      blurRadius: _hot ? 34 : 14,
                      offset: Offset(0, _hot ? 18 : 8),
                    ),
                    // Soft ice glow: something new is here.
                    BoxShadow(
                      color: AppColors.ice.withValues(alpha: _hot ? 0.28 : 0.1),
                      blurRadius: _hot ? 30 : 18,
                      spreadRadius: -4,
                    ),
                  ],
                ),
                child: ClipRSuperellipse(
                  borderRadius: radius,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedScale(
                          scale: _hot ? 1.06 : 1,
                          duration: const Duration(milliseconds: 900),
                          curve: Motion.emphasized,
                          child: NetImage(
                            n.stillUrl ?? show.backdropUrl ?? show.posterUrl,
                          ),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x00000000), Color(0xD9000000)],
                              stops: [0.35, 1],
                            ),
                          ),
                        ),
                        const Positioned(
                          top: Space.x3,
                          left: Space.x3,
                          child: NewCapsule(),
                        ),
                        Positioned(
                          left: Space.x4,
                          right: Space.x4,
                          bottom: Space.x3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                show.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.headline.copyWith(fontSize: 16),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.footnote.copyWith(
                                  color: const Color(0xCCFFFFFF),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Hairline rim, ice-tinted.
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              shape: RoundedSuperellipseBorder(
                                borderRadius: radius,
                                side: BorderSide(
                                  color: AppColors.ice.withValues(
                                    alpha: _hot ? 0.45 : 0.16,
                                  ),
                                  width: 0.8,
                                ),
                              ),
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
      ),
    );
  }
}

/// Small glowing "NEW" capsule.
class NewCapsule extends StatelessWidget {
  const NewCapsule({super.key, this.label = 'NEW'});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xCC05060A),
      borderRadius: BorderRadius.circular(Radii.pill),
      border: Border.all(
        color: AppColors.ice.withValues(alpha: 0.7),
        width: 0.8,
      ),
      boxShadow: [
        BoxShadow(color: AppColors.ice.withValues(alpha: 0.45), blurRadius: 10),
      ],
    ),
    child: Text(
      label,
      style: AppText.footnote.copyWith(
        color: AppColors.ice,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    ),
  );
}
