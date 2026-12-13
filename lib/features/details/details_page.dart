import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../discover/discover_page.dart';
import '../../widgets/media_cards.dart';
import '../../sources/models.dart';
import '../history/history_store.dart';
import '../library/library_store.dart';
import '../sources/source_picker.dart';
import 'trailer_dialog.dart';

class DetailsPage extends ConsumerStatefulWidget {
  const DetailsPage({
    super.key,
    required this.type,
    required this.id,
    this.preview,
  });

  final MediaType type;
  final String id;

  /// The card's item, shown instantly while full details load.
  final MediaItem? preview;

  @override
  ConsumerState<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends ConsumerState<DetailsPage> {
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _offset.value = _scroll.offset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final args = (type: widget.type, id: widget.id);
    final async = ref.watch(detailsProvider(args));
    final details = async.value;
    final item = details?.item ?? widget.preview;
    final size = MediaQuery.sizeOf(context);
    final backdropH = (size.height * 0.62).clamp(320.0, 720.0);

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          // Parallax backdrop.
          if (item?.backdropUrl != null)
            ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (_, o, child) => Positioned(
                top: -o * 0.5,
                left: 0,
                right: 0,
                height: backdropH,
                child: Opacity(
                  opacity: (1 - o / backdropH).clamp(0.0, 1.0),
                  child: child,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(item!.backdropUrl, alignment: Alignment.topCenter)
                      .animate()
                      .fadeIn(duration: 600.ms)
                      .scaleXY(
                        begin: 1.08,
                        end: 1,
                        duration: 1200.ms,
                        curve: Curves.easeOutCubic,
                      ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [AppColors.background, Color(0x3307080D)],
                        stops: [0, 0.7],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (item == null && async.isLoading)
            const Center(child: CircularProgressIndicator())
          else if (item == null && async.hasError)
            ErrorView(
              error: async.error!,
              onRetry: () => ref.invalidate(detailsProvider(args)),
            )
          else if (item != null)
            CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: backdropH * (context.isCompact ? 0.45 : 0.5),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _Header(item: item, details: details),
                ),
                if (async.hasError && details == null)
                  SliverToBoxAdapter(
                    child: ErrorView(
                      error: async.error!,
                      onRetry: () => ref.invalidate(detailsProvider(args)),
                    ),
                  ),
                if (details != null && details.cast.isNotEmpty)
                  SliverToBoxAdapter(child: _CastRow(cast: details.cast)),
                if (details != null &&
                    item.type == MediaType.series &&
                    details.seasons.isNotEmpty)
                  SliverToBoxAdapter(child: _Episodes(details: details)),
                if (details != null && details.recommendations.isNotEmpty)
                  SliverToBoxAdapter(
                    child: MediaRow(
                      title: 'More like this',
                      items: details.recommendations,
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 80)),
              ],
            ),
          // Back button.
          Positioned(
            top: MediaQuery.paddingOf(context).top + 12,
            left: 12,
            child: GlassButton(
              icon: Icons.arrow_back_rounded,
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/home'),
            ).animate().fadeIn(delay: 200.ms).slideX(begin: -0.5),
          ),
        ],
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.item, required this.details});
  final MediaItem item;
  final MediaDetails? details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = context.isWide;
    final saved = ref.watch(libraryKeysProvider).contains(item.key);
    final d = details;
    final resume = ref
        .watch(continueWatchingProvider)
        .where((p) => p.item.key == item.key)
        .firstOrNull;
    final runtime = d?.runtime;
    final meta = [
      item.type.label,
      if (item.year != null) '${item.year}',
      if (runtime != null && runtime > 0)
        runtime >= 60 ? '${runtime ~/ 60}h ${runtime % 60}m' : '${runtime}m',
      if (d?.status != null && item.type == MediaType.series) d!.status!,
    ];

    final poster =
        Container(
              width: wide ? 232 : 128,
              decoration: const ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.all(Radius.circular(Radii.lg)),
                ),
                shadows: [
                  BoxShadow(
                    color: Color(0x80000000),
                    blurRadius: 40,
                    offset: Offset(0, 14),
                  ),
                ],
              ),
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(Radii.lg),
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: NetImage(item.posterUrl),
                ),
              ),
            )
            .animate()
            .fadeIn(duration: Motion.slow, curve: Motion.emphasized)
            .moveY(begin: 16, end: 0, curve: Motion.emphasized);

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.logoUrl != null && wide)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 120, maxWidth: 440),
            child: NetImage(
              item.logoUrl,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
            ),
          )
        else
          Text(
            item.title,
            style: wide
                ? AppText.hero.copyWith(fontSize: 46, letterSpacing: -1.4)
                : AppText.title1,
          ),
        if (d?.tagline != null && d!.tagline!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            d.tagline!,
            style: AppText.callout.copyWith(color: AppColors.textDim),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (item.rating != null && item.rating! > 0) ...[
              const Icon(Icons.star_rounded, size: 15, color: AppColors.gold),
              Text(
                item.rating!.toStringAsFixed(1),
                style: AppText.callout.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
            Text(
              meta.join('  ·  '),
              style: AppText.callout.copyWith(color: const Color(0xCCFFFFFF)),
            ),
          ],
        ),
        if (item.genres.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (i, g) in item.genres.toSet().indexed)
                Pill(
                      label: g,
                      dense: true,
                      icon: Icons.tag_rounded,
                      onTap: () => context.openGenre(item.type, g),
                    )
                    .animate()
                    .fadeIn(delay: (200 + 40 * i).ms)
                    .scale(
                      begin: const Offset(0.85, 0.85),
                      curve: Motion.emphasized,
                    ),
            ],
          ),
        ],
      ],
    ).animate().fadeIn(delay: 120.ms, duration: 500.ms).slideX(begin: 0.05);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              poster,
              SizedBox(width: wide ? 32 : 16),
              Expanded(child: info),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              GlowButton(
                label: resume != null
                    ? (resume.season != null
                          ? 'Resume S${resume.season} E${resume.episode}'
                          : 'Resume')
                    : item.type == MediaType.series
                    ? 'Play S1 E1'
                    : 'Find streams',
                icon: Icons.play_arrow_rounded,
                onPressed: d == null
                    ? null
                    : () => showSourcePicker(
                        context,
                        resume != null
                            ? StreamRequest(
                                item: d.item,
                                season: resume.season,
                                episode: resume.episode,
                                episodeTitle: resume.episodeTitle,
                              )
                            : item.type == MediaType.series
                            ? StreamRequest(
                                item: d.item,
                                season: d.seasons.isEmpty
                                    ? 1
                                    : d.seasons.first.number,
                                episode: 1,
                              )
                            : StreamRequest(item: d.item),
                      ),
              ),
              if (d != null && d.trailerYoutubeKeys.isNotEmpty)
                GlassButton(
                  icon: Icons.movie_filter_rounded,
                  label: 'Trailer',
                  onPressed: () => showTrailer(context, d.trailerYoutubeKeys),
                ),
              GlassButton(
                icon: saved
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_add_outlined,
                label: saved ? 'In library' : 'Add to library',
                active: saved,
                onPressed: () => ref
                    .read(libraryActionsProvider)
                    .toggle(details?.item ?? item),
              ),
            ],
          ).animate().fadeIn(delay: 220.ms).slideY(begin: 0.3),
          if (item.overview != null && item.overview!.isNotEmpty) ...[
            const SizedBox(height: 24),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Text(
                item.overview!,
                style: const TextStyle(
                  fontSize: 15.5,
                  height: 1.6,
                  color: Colors.white70,
                ),
              ),
            ).animate().fadeIn(delay: 300.ms),
          ],
          if (d != null && d.directors.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: item.type == MediaType.series
                        ? 'Created by  '
                        : 'Directed by  ',
                    style: const TextStyle(color: AppColors.textDim),
                  ),
                  TextSpan(
                    text: d.directors.join(', '),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _CastRow extends StatelessWidget {
  const _CastRow({required this.cast});
  final List<CastMember> cast;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Cast'),
        SizedBox(
          height: 170,
          child: ListView.separated(
            padding: EdgeInsets.symmetric(horizontal: context.gutter),
            scrollDirection: Axis.horizontal,
            itemCount: cast.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (_, i) =>
                _CastTile(member: cast[i])
                    .animate()
                    .fadeIn(delay: (40 * i.clamp(0, 12)).ms)
                    .slideY(begin: 0.2),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _CastTile extends StatefulWidget {
  const _CastTile({required this.member});
  final CastMember member;

  @override
  State<_CastTile> createState() => _CastTileState();
}

class _CastTileState extends State<_CastTile> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    return SizedBox(
      width: 96,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: m.id == null ? null : () => context.openPerson(m.id!),
        onHover: (v) => setState(() => _hot = v),
        onFocusChange: (v) => setState(() => _hot = v),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _hot ? Colors.white : Colors.white12,
              ),
              child: ClipOval(
                child: SizedBox(
                  width: 82,
                  height: 82,
                  child: m.photoUrl != null
                      ? NetImage(m.photoUrl)
                      : Container(
                          color: AppColors.surfaceHigh,
                          alignment: Alignment.center,
                          child: Text(
                            m.name.isEmpty ? '?' : m.name[0],
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              m.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            if (m.character != null)
              Text(
                m.character!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textDim, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

class _Episodes extends ConsumerStatefulWidget {
  const _Episodes({required this.details});
  final MediaDetails details;

  @override
  ConsumerState<_Episodes> createState() => _EpisodesState();
}

class _EpisodesState extends ConsumerState<_Episodes> {
  late int _season = widget.details.seasons.first.number;

  @override
  Widget build(BuildContext context) {
    final d = widget.details;
    final preloaded = d.episodes.where((e) => e.season == _season).toList();
    final async = preloaded.isNotEmpty
        ? AsyncValue.data(preloaded)
        : ref.watch(seasonProvider((id: d.item.id, season: _season)));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Episodes'),
        SizedBox(
          height: 44,
          child: ListView.separated(
            padding: EdgeInsets.symmetric(horizontal: context.gutter),
            scrollDirection: Axis.horizontal,
            itemCount: d.seasons.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final s = d.seasons[i];
              return Center(
                child: Pill(
                  label: s.name,
                  selected: s.number == _season,
                  onTap: () => setState(() => _season = s.number),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: async.when(
            data: (eps) => Column(
              key: ValueKey(_season),
              children: [
                for (final (i, e) in eps.indexed)
                  _EpisodeTile(episode: e, show: d.item)
                      .animate()
                      .fadeIn(delay: (30 * i.clamp(0, 12)).ms)
                      .slideX(begin: 0.05),
              ],
            ),
            loading: () => Padding(
              padding: EdgeInsets.symmetric(horizontal: context.gutter),
              child: Column(
                children: [
                  for (var i = 0; i < 4; i++)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Skeleton(height: 96),
                    ),
                ],
              ),
            ),
            error: (e, _) => ErrorView(error: e),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _EpisodeTile extends ConsumerStatefulWidget {
  const _EpisodeTile({required this.episode, required this.show});
  final Episode episode;
  final MediaItem show;

  @override
  ConsumerState<_EpisodeTile> createState() => _EpisodeTileState();
}

class _EpisodeTileState extends ConsumerState<_EpisodeTile> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.episode;
    final aired = e.airDate == null || e.airDate!.isBefore(DateTime.now());
    final progress = ref.watch(
      progressMapProvider,
    )[WatchProgress.keyFor(widget.show, e.season, e.episode)];
    return Padding(
      padding: EdgeInsets.fromLTRB(context.gutter, 0, context.gutter, 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: _hot ? 0.09 : 0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _hot
                ? AppColors.violet.withValues(alpha: 0.6)
                : Colors.white.withValues(alpha: 0.06),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onHover: (v) => setState(() => _hot = v),
          onFocusChange: (v) => setState(() => _hot = v),
          onTap: () => showSourcePicker(
            context,
            StreamRequest(
              item: widget.show,
              season: e.season,
              episode: e.episode,
              episodeTitle: e.title,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: context.isCompact ? 130 : 180,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          NetImage(e.stillUrl),
                          if (progress != null && !progress.watched)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: LinearProgressIndicator(
                                value: progress.fraction,
                                minHeight: 3,
                                backgroundColor: Colors.black45,
                                valueColor: const AlwaysStoppedAnimation(
                                  Colors.white,
                                ),
                              ),
                            ),
                          if (progress != null && progress.watched)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.check_rounded,
                                  size: 14,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                          AnimatedOpacity(
                            opacity: _hot ? 1 : 0,
                            duration: const Duration(milliseconds: 200),
                            child: Container(
                              color: Colors.black45,
                              child: const Icon(
                                Icons.play_circle_fill_rounded,
                                size: 42,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.code}  ·  ${e.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (e.airDate != null)
                            '${e.airDate!.year}-${e.airDate!.month.toString().padLeft(2, '0')}-${e.airDate!.day.toString().padLeft(2, '0')}',
                          if (e.runtime != null) '${e.runtime}m',
                          if (!aired) 'Upcoming',
                        ].join('  •  '),
                        style: const TextStyle(
                          color: AppColors.textDim,
                          fontSize: 12,
                        ),
                      ),
                      if (e.overview != null && !context.isCompact) ...[
                        const SizedBox(height: 6),
                        Text(
                          e.overview!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            height: 1.4,
                          ),
                        ),
                      ],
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
