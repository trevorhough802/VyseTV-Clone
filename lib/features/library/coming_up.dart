import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../widgets/media_cards.dart';
import 'episode_tracker.dart';

/// "Today", "Tomorrow", a weekday this week, or a short date.
String airDayLabel(DateTime day, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(day.year, day.month, day.day);
  final diff = d.difference(today).inDays;
  const days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff > 1 && diff < 7) return days[d.weekday - 1];
  return '${days[d.weekday - 1].substring(0, 3)}, ${months[d.month - 1]} ${d.day}';
}

/// Library → Coming up: upcoming episodes of saved shows on a timeline,
/// grouped by day along a hairline rail with points of light.
class ComingUpSliver extends ConsumerWidget {
  const ComingUpSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracked = ref.watch(trackedShowsProvider);
    final items = ref.watch(upcomingEpisodesProvider);
    if (items.isEmpty) {
      final loading = tracked.isLoading && !tracked.hasValue;
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: loading
              ? const CircularProgressIndicator(strokeWidth: 2)
              : const Padding(
                  padding: EdgeInsets.all(Space.x8),
                  child: Text(
                    'Nothing scheduled yet.\nUpcoming episodes of shows in your '
                    'library will show up here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textDim, height: 1.5),
                  ),
                ),
        ).animate().fadeIn(duration: Motion.slow),
      );
    }

    final now = DateTime.now();
    final groups = <(String, List<UpcomingEpisode>)>[];
    for (final u in items) {
      final label = airDayLabel(u.airDate, now);
      if (groups.isEmpty || groups.last.$1 != label) {
        groups.add((label, [u]));
      } else {
        groups.last.$2.add(u);
      }
    }

    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: context.gutter),
      sliver: SliverList.builder(
        itemCount: groups.length,
        itemBuilder: (_, i) =>
            _DayGroup(
                  label: groups[i].$1,
                  items: groups[i].$2,
                  first: i == 0,
                  last: i == groups.length - 1,
                )
                .animate()
                .fadeIn(delay: (40 * i.clamp(0, 10)).ms, duration: Motion.slow)
                .moveY(begin: 12, end: 0, curve: Motion.emphasized),
      ),
    );
  }
}

class _DayGroup extends StatelessWidget {
  const _DayGroup({
    required this.label,
    required this.items,
    required this.first,
    required this.last,
  });

  final String label;
  final List<UpcomingEpisode> items;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final lit = first; // the soonest day glows
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The rail: a hairline with a point of light per day.
          SizedBox(
            width: 22,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: first ? 10 : 0,
                  bottom: last ? null : 0,
                  height: last ? 10 : null,
                  child: Container(
                    width: 1,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.ice.withValues(alpha: lit ? 0.5 : 0.14),
                          AppColors.hairline,
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  child: Container(
                    width: lit ? 9 : 7,
                    height: lit ? 9 : 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: lit ? AppColors.ice : AppColors.textFaint,
                      boxShadow: lit
                          ? [
                              BoxShadow(
                                color: AppColors.ice.withValues(alpha: 0.9),
                                blurRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: Space.x6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      label.toUpperCase(),
                      style: AppText.eyebrow.copyWith(
                        color: lit ? AppColors.ice : AppColors.textDim,
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.x3),
                  for (final u in items) _EpisodeTile(u),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EpisodeTile extends StatefulWidget {
  const _EpisodeTile(this.u);
  final UpcomingEpisode u;

  @override
  State<_EpisodeTile> createState() => _EpisodeTileState();
}

class _EpisodeTileState extends State<_EpisodeTile> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) {
    final u = widget.u;
    final e = u.episode;
    final radius = BorderRadius.circular(Radii.md);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x2),
      child: Semantics(
        button: true,
        label:
            '${u.show.title}, season ${e.season} episode ${e.episode}, ${e.title}',
        excludeSemantics: true,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => context.openTitle(u.show),
            ),
          },
          child: GestureDetector(
            onTap: () => context.openTitle(u.show),
            child: AnimatedContainer(
              duration: Motion.base,
              curve: Motion.emphasized,
              padding: const EdgeInsets.all(Space.x2),
              constraints: const BoxConstraints(maxWidth: 720),
              decoration: BoxDecoration(
                borderRadius: radius,
                color: Colors.white.withValues(alpha: _hot ? 0.07 : 0.035),
                border: Border.all(
                  color: _hot
                      ? AppColors.ice.withValues(alpha: 0.35)
                      : AppColors.hairline,
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.sm),
                    child: SizedBox(
                      width: 44,
                      height: 66,
                      child: NetImage(u.show.posterUrl ?? u.show.backdropUrl),
                    ),
                  ),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          u.show.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.headline.copyWith(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'S${e.season} E${e.episode}  ·  ${e.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.footnote.copyWith(
                            color: AppColors.textDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textFaint,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
