import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/metadata_provider.dart';
import '../../metadata/models.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';

/// Cast member page: photo, bio and filmography (TMDB only).
class PersonPage extends ConsumerStatefulWidget {
  const PersonPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends ConsumerState<PersonPage> {
  SortMode _sort = SortMode.popular;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(personProvider(widget.id));

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ErrorView(
              error: e,
              onRetry: () => ref.invalidate(personProvider(widget.id)),
            ),
            data: (p) => CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        context.gutter,
                        72,
                        context.gutter,
                        24,
                      ),
                      child: Flex(
                        direction: context.isCompact
                            ? Axis.vertical
                            : Axis.horizontal,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                                width: context.isCompact ? 160 : 240,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.5,
                                      ),
                                      blurRadius: 40,
                                      offset: const Offset(0, 18),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(22),
                                  child: AspectRatio(
                                    aspectRatio: 2 / 3,
                                    child: Semantics(
                                      image: true,
                                      label: 'Photo of ${p.name}',
                                      child: NetImage(p.photoUrl),
                                    ),
                                  ),
                                ),
                              )
                              .animate()
                              .fadeIn(duration: 500.ms)
                              .scaleXY(begin: 0.9, curve: Motion.emphasized),
                          const SizedBox(width: 32, height: 20),
                          Flexible(
                            flex: context.isCompact ? 0 : 1,
                            child:
                                Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.name,
                                          semanticsLabel: p.name,
                                          style: context.isCompact
                                              ? AppText.title1
                                              : AppText.largeTitle,
                                        ),
                                        if (personFacts(p) case final facts
                                            when facts.isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            facts,
                                            style: const TextStyle(
                                              color: AppColors.textDim,
                                            ),
                                          ),
                                        ],
                                        if (p.biography?.trim() case final bio?
                                            when bio.isNotEmpty) ...[
                                          const SizedBox(height: 16),
                                          PersonBio(text: bio),
                                        ],
                                      ],
                                    )
                                    .animate()
                                    .fadeIn(delay: 150.ms)
                                    .slideX(begin: 0.05),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (p.credits.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(right: context.gutter),
                      child: Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: const SectionTitle('Known for'),
                            ),
                          ),
                          SortMenu<SortMode>(
                            value: _sort,
                            options: SortMode.values,
                            labelOf: (s) => s.label,
                            iconOf: (s) => s.icon,
                            onChanged: (s) => setState(() => _sort = s),
                          ),
                        ],
                      ),
                    ),
                  ),
                  PosterGrid(
                    key: ValueKey(_sort),
                    items: _sort.apply(p.credits.take(80).toList()),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 80)),
              ],
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 12,
            left: 12,
            child: GlassButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/home'),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Actor  •  Born Jan 1, 1970  •  London" with the missing parts left out.
@visibleForTesting
String personFacts(Person p) => [
  ?_blankToNull(p.knownFor),
  if (_blankToNull(p.birthday) case final b?) 'Born ${formatDateText(b)}',
  ?_blankToNull(p.placeOfBirth),
].join('  •  ');

String? _blankToNull(String? s) =>
    (s == null || s.trim().isEmpty) ? null : s.trim();

/// Biography clamped to six lines, with "Read more" when it's longer.
class PersonBio extends StatelessWidget {
  const PersonBio({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => ExpandableText(
    text,
    collapsedLines: 6,
    style: const TextStyle(height: 1.6, color: Colors.white70),
  );
}
