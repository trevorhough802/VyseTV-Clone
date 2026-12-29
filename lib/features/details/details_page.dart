import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../sources/models.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import '../../widgets/rail.dart';
import '../discover/discover_page.dart';
import '../history/history_store.dart';
import '../library/add_to_list_sheet.dart';
import '../library/library_store.dart';
import '../library/lists_store.dart';
import '../sources/source_picker.dart';
import 'season_pick.dart';
import 'trailer_dialog.dart';

/// A title's page, laid out like a cinema poster you can step into: the
/// backdrop fills the window and dissolves into the page, the title and
/// actions sit low on the left with the synopsis beside them, then
/// episodes, cast and crew, related titles and the facts.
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
    final heroH = (size.height * (context.isCompact ? 0.62 : 0.86)).clamp(
      380.0,
      980.0,
    );

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          Positioned.fill(
            child: AmbientArtwork(
              url: item?.backdropUrl ?? item?.posterUrl,
              opacity: 0.45,
            ),
          ),
          // Backdrop: parallax, slow settle-in zoom, dissolves downward.
          if (item?.backdropUrl != null)
            ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (_, o, child) => Positioned(
                top: -o * 0.45,
                left: 0,
                right: 0,
                height: heroH,
                child: Opacity(
                  opacity: (1 - o / heroH).clamp(0.0, 1.0),
                  child: child,
                ),
              ),
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white,
                    Colors.white,
                    Colors.transparent,
                    Colors.transparent,
                  ],
                  stops: [0, 0.55, 0.98, 1],
                ).createShader(r),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NetImage(item!.backdropUrl, alignment: Alignment.topCenter)
                        .animate()
                        .fadeIn(duration: 700.ms)
                        .scaleXY(
                          begin: 1.08,
                          end: 1,
                          duration: 1600.ms,
                          curve: Motion.emphasized,
                        ),
                    // Left-side scrim for legibility.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [Color(0xD905060A), Color(0x0005060A)],
                          stops: [0, 0.7],
                        ),
                      ),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Color(0xB305060A), Color(0x0005060A)],
                          stops: [0.15, 0.6],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (item == null && async.isLoading)
            const Center(child: CircularProgressIndicator(strokeWidth: 2))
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
                    height: heroH * (context.isCompact ? 0.42 : 0.38),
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
                if (details != null &&
                    item.type == MediaType.series &&
                    details.seasons.isNotEmpty)
                  SliverToBoxAdapter(child: _Episodes(details: details)),
                if (details != null && details.cast.isNotEmpty)
                  SliverToBoxAdapter(child: _CastRow(cast: details.cast)),
                if (details != null)
                  SliverToBoxAdapter(child: _FranchiseRow(details: details)),
                if (details != null && details.recommendations.isNotEmpty)
                  SliverToBoxAdapter(
                    child: MediaRow(
                      title: 'More like this',
                      items: details.recommendations,
                    ),
                  ),
                if (details != null)
                  SliverToBoxAdapter(child: _About(details: details)),
                const SliverToBoxAdapter(child: SizedBox(height: 80)),
              ],
            ),
          // Back button.
          Positioned(
            top: MediaQuery.paddingOf(context).top + Space.x4,
            left: context.isCompact ? Space.x3 : Space.x6,
            child: _RoundGlassButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onTap: () =>
                  context.canPop() ? context.pop() : context.go('/home'),
            ).animate().fadeIn(delay: 200.ms).slideX(begin: -0.5),
          ),
        ],
      ),
    );
  }
}

String _runtime(int m) => [
  if (m >= 60) '${m ~/ 60} hr',
  if (m < 60 || m % 60 > 0) '${m % 60} min',
].join(' ');

class _Header extends ConsumerWidget {
  const _Header({required this.item, required this.details});
  final MediaItem item;
  final MediaDetails? details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = context.isWide;
    final compact = context.isCompact;
    final saved = ref.watch(libraryKeysProvider).contains(item.key);
    final d = details;
    final resume = ref
        .watch(continueWatchingProvider)
        .where((p) => p.item.key == item.key)
        .firstOrNull;
    // Finished an episode? Play moves on to the one after it.
    final upNext = d != null && item.type == MediaType.series
        ? episodeToPlay(d, ref.watch(historyProvider).value ?? const [])
        : null;
    final runtime = d?.runtime;
    final ease = Motion.emphasized;

    final title = item.logoUrl != null
        ? ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: compact ? 90 : 150,
              maxWidth: compact ? 280 : 500,
            ),
            child: NetImage(
              item.logoUrl,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
            ),
          )
        : GradientText(
            item.title,
            style: compact
                ? AppText.largeTitle
                : AppText.hero.copyWith(
                    fontSize: context.width > 1300 ? 64 : 52,
                  ),
          );

    final badges = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (item.rating != null && item.rating! > 0)
          SpecChip(
            item.rating!.toStringAsFixed(1),
            icon: Icons.star_rounded,
            iconColor: AppColors.gold,
            lit: true,
          ),
        SpecChip(item.type.label.toUpperCase()),
        if (item.year != null) SpecChip('${item.year}'),
        if (runtime != null && runtime > 0)
          SpecChip(
            _runtime(runtime).toUpperCase(),
            icon: Icons.schedule_rounded,
          ),
        if (item.type == MediaType.series && (d?.seasons.isNotEmpty ?? false))
          SpecChip(
            '${d!.seasons.length} SEASON${d.seasons.length == 1 ? '' : 'S'}',
          ),
        if (d?.status != null && item.type == MediaType.series)
          SpecChip(d!.status!.toUpperCase()),
      ],
    );

    final genres = item.genres.isEmpty
        ? null
        : Wrap(
            spacing: Space.x1,
            children: [
              for (final (i, g) in item.genres.toSet().indexed) ...[
                if (i > 0)
                  const Text('·', style: TextStyle(color: AppColors.textDim)),
                _GenreLink(
                  label: g,
                  onTap: () => context.openGenre(item.type, g),
                ),
              ],
            ],
          );

    final actions = Wrap(
      spacing: Space.x3,
      runSpacing: Space.x3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        GlowButton(
          label: resume != null
              ? (resume.season != null
                    ? 'Resume S${resume.season} E${resume.episode}'
                    : 'Resume')
              : item.type == MediaType.series
              ? (upNext == null
                    ? 'Play'
                    : 'Play S${upNext.season} E${upNext.episode}')
              : 'Play',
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
                      : upNext != null
                      ? StreamRequest(
                          item: d.item,
                          season: upNext.season,
                          episode: upNext.episode,
                          episodeTitle: upNext.title.isEmpty
                              ? null
                              : upNext.title,
                        )
                      : StreamRequest(item: d.item),
                ),
        ),
        GlassButton(
          icon: saved ? Icons.check_rounded : Icons.add_rounded,
          label: saved ? 'In library' : 'Add to library',
          active: saved,
          onPressed: () =>
              ref.read(libraryActionsProvider).toggle(details?.item ?? item),
        ),
        GlassButton(
          icon: Icons.playlist_add_rounded,
          tooltip: 'Add to list',
          active: ref.watch(
            listsProvider.select(
              (l) => l.value?.any((l) => l.contains(item)) ?? false,
            ),
          ),
          onPressed: () => showAddToList(context, details?.item ?? item),
        ),
        if (d != null && d.trailerYoutubeKeys.isNotEmpty)
          GlassButton(
            icon: Icons.movie_outlined,
            label: compact ? null : 'Trailer',
            onPressed: () => showTrailer(context, d.trailerYoutubeKeys),
          ),
      ],
    );

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        title
            .animate()
            .fadeIn(duration: Motion.slow, curve: ease)
            .moveY(begin: 14, end: 0, curve: ease),
        if (d?.tagline != null && d!.tagline!.isNotEmpty) ...[
          const SizedBox(height: Space.x3),
          Text(
            d.tagline!,
            style: AppText.title3.copyWith(
              color: const Color(0xFFD3E6FF),
              fontWeight: FontWeight.w500,
              shadows: const [Shadow(color: Color(0x668FDBFF), blurRadius: 18)],
            ),
          ).animate().fadeIn(delay: 80.ms, duration: Motion.slow),
        ],
        const SizedBox(height: Space.x4),
        badges.animate().fadeIn(delay: 120.ms, duration: Motion.slow),
        if (genres != null) ...[
          const SizedBox(height: Space.x2),
          genres.animate().fadeIn(delay: 160.ms, duration: Motion.slow),
        ],
        const SizedBox(height: Space.x6),
        actions
            .animate()
            .fadeIn(delay: 200.ms, duration: Motion.slow)
            .moveY(begin: 10, end: 0, curve: ease),
      ],
    );

    final overview = (item.overview == null || item.overview!.isEmpty)
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ExpandableText(
                item.overview!,
                // Phones have the page's full width to themselves.
                collapsedLines: wide ? 6 : null,
                style: AppText.body.copyWith(
                  fontSize: 15.5,
                  height: 1.6,
                  color: const Color(0xD9FFFFFF),
                ),
              ),
              if (d != null && d.cast.isNotEmpty) ...[
                const SizedBox(height: Space.x4),
                _Credit(
                  label: 'Starring',
                  value: d.cast.take(3).map((c) => c.name).join(', '),
                ),
              ],
              if (d != null && d.directors.isNotEmpty) ...[
                const SizedBox(height: Space.x1),
                _Credit(
                  label: item.type == MediaType.series
                      ? 'Created by'
                      : 'Director',
                  value: d.directors.join(', '),
                ),
              ],
            ],
          ).animate().fadeIn(delay: 260.ms, duration: Motion.slow);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.gutter,
        0,
        context.gutter,
        Space.x12,
      ),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  flex: 6,
                  child: Align(alignment: Alignment.bottomLeft, child: left),
                ),
                const SizedBox(width: Space.x12),
                if (overview != null)
                  Expanded(
                    flex: 4,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Glass(
                        radius: Radii.xl,
                        opacity: 0.04,
                        padding: const EdgeInsets.all(Space.x6),
                        child: overview,
                      ),
                    ),
                  ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                left,
                if (overview != null) ...[
                  const SizedBox(height: Space.x6),
                  overview,
                ],
              ],
            ),
    );
  }
}

class _GenreLink extends StatelessWidget {
  const _GenreLink({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    hotScale: 1,
    builder: (hot, _) => AnimatedDefaultTextStyle(
      duration: Motion.fast,
      style: AppText.callout.copyWith(
        color: hot ? AppColors.label : AppColors.textDim,
        decoration: hot ? TextDecoration.underline : null,
        decorationColor: AppColors.label,
      ),
      child: Text(label),
    ),
  );
}

class _Credit extends StatelessWidget {
  const _Credit({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label  ',
          style: AppText.subhead.copyWith(color: AppColors.textFaint),
        ),
        TextSpan(
          text: value,
          style: AppText.subhead.copyWith(color: AppColors.textDim),
        ),
      ],
    ),
  );
}

class _RoundGlassButton extends StatelessWidget {
  const _RoundGlassButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: SizedBox(
      width: 46,
      height: 46,
      child: Glass(
        radius: 99,
        opacity: 0.06,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Icon(icon, size: 22, color: AppColors.label),
        ),
      ),
    ),
  );
}

class _CastRow extends StatelessWidget {
  const _CastRow({required this.cast});
  final List<CastMember> cast;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x6),
      child: Rail(
        title: 'Cast & crew',
        height: 196,
        spacing: Space.x5,
        itemCount: cast.length,
        itemBuilder: (_, i) =>
            _CastTile(member: cast[i])
                .animate()
                .fadeIn(delay: (40 * i.clamp(0, 12)).ms, duration: Motion.slow)
                .moveY(begin: 12, end: 0, curve: Motion.emphasized),
      ),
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
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  void _open() => context.openPerson(widget.member.id!);

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    final canOpen = m.id != null;
    return SizedBox(
      width: 112,
      child: FocusableActionDetector(
        // People without a page of their own aren't keyboard stops.
        enabled: canOpen,
        mouseCursor: canOpen ? SystemMouseCursors.click : MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _open(),
          ),
        },
        child: GestureDetector(
          onTap: canOpen ? _open : null,
          child: Column(
            children: [
              AnimatedScale(
                scale: _hot ? 1.06 : 1,
                duration: Motion.base,
                curve: Motion.emphasized,
                child: AnimatedContainer(
                  duration: Motion.base,
                  width: 108,
                  height: 108,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: _hot ? 0.6 : 0.1),
                      width: _hot ? 2 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: _hot ? 0.5 : 0.3),
                        blurRadius: _hot ? 24 : 10,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: m.photoUrl != null
                        ? NetImage(m.photoUrl)
                        : Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  AppColors.surfaceHigher,
                                  AppColors.surface,
                                ],
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              _initials(m.name),
                              style: AppText.title2.copyWith(
                                color: AppColors.textDim,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: Space.x3),
              Text(
                m.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppText.subhead.copyWith(
                  color: AppColors.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (m.character != null)
                Text(
                  m.character!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppText.footnote,
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }
}

class _Episodes extends ConsumerStatefulWidget {
  const _Episodes({required this.details});
  final MediaDetails details;

  @override
  ConsumerState<_Episodes> createState() => _EpisodesState();
}

class _EpisodesState extends ConsumerState<_Episodes> {
  /// The season the user tapped; until then, follow their progress.
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final d = widget.details;
    final history = ref.watch(historyProvider).value ?? const [];
    final season = _picked ?? initialSeason(d, history);
    final preloaded = d.episodes.where((e) => e.season == season).toList();
    final async = preloaded.isNotEmpty
        ? AsyncValue.data(preloaded)
        : ref.watch(seasonProvider((id: d.item.id, season: season)));
    final w = context.isCompact ? 260.0 : 320.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.gutter),
            child: const Row(
              children: [
                Text('Episodes', style: AppText.title2),
                SizedBox(width: Space.x3),
                Expanded(child: TitleRule()),
              ],
            ),
          ),
          const SizedBox(height: Space.x3),
          SizedBox(
            height: 40,
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: context.gutter),
              scrollDirection: Axis.horizontal,
              itemCount: d.seasons.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.x2),
              itemBuilder: (_, i) {
                final s = d.seasons[i];
                return Center(
                  child: Pill(
                    label: s.name,
                    selected: s.number == season,
                    onTap: () => setState(() => _picked = s.number),
                  ),
                );
              },
            ),
          ),
          AnimatedSwitcher(
            duration: Motion.slow,
            switchInCurve: Motion.emphasized,
            child: async.when(
              data: (eps) => Rail(
                key: ValueKey(season),
                height: w * 9 / 16 + 120,
                // Open the shelf on the episode to watch next.
                initialScrollOffset:
                    resumeEpisodeIndex(d.item, eps, history) * (w + Space.x4),
                itemCount: eps.length,
                itemBuilder: (_, i) =>
                    _EpisodeCard(episode: eps[i], show: d.item, width: w)
                        .animate()
                        .fadeIn(
                          delay: (35 * i.clamp(0, 10)).ms,
                          duration: Motion.slow,
                        )
                        .moveX(begin: 20, end: 0, curve: Motion.emphasized),
              ),
              loading: () => Padding(
                padding: EdgeInsets.fromLTRB(
                  context.gutter,
                  Space.x3,
                  context.gutter,
                  0,
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.x4),
                        child: Skeleton(
                          width: w,
                          height: w * 9 / 16,
                          radius: Radii.lg,
                        ),
                      ),
                  ],
                ),
              ),
              error: (e, _) => ErrorView(
                error: e,
                onRetry: () => ref.invalidate(
                  seasonProvider((id: d.item.id, season: season)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A 16:9 episode still with its number, title and synopsis below, like
/// the TV app's episode shelf.
class _EpisodeCard extends ConsumerStatefulWidget {
  const _EpisodeCard({
    required this.episode,
    required this.show,
    required this.width,
  });
  final Episode episode;
  final MediaItem show;
  final double width;

  @override
  ConsumerState<_EpisodeCard> createState() => _EpisodeCardState();
}

class _EpisodeCardState extends ConsumerState<_EpisodeCard> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  void _play() => showSourcePicker(
    context,
    StreamRequest(
      item: widget.show,
      season: widget.episode.season,
      episode: widget.episode.episode,
      episodeTitle: widget.episode.title,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final e = widget.episode;
    final aired = e.airDate == null || e.airDate!.isBefore(DateTime.now());
    final progress = ref.watch(
      progressMapProvider,
    )[WatchProgress.keyFor(widget.show, e.season, e.episode)];
    final radius = BorderRadius.circular(Radii.lg);
    final sub = [
      e.code,
      if (e.runtime != null) '${e.runtime} min',
      if (!aired && e.airDate != null) 'Airs ${formatDate(e.airDate!)}',
    ].join('  ·  ');

    final state = progress == null
        ? null
        : progress.watched
        ? 'watched'
        : '${(progress.fraction * 100).round()}% watched';
    return SizedBox(
      width: widget.width,
      child: Semantics(
        button: true,
        label: [
          'Episode ${e.episode}, ${e.title}',
          if (!aired && e.airDate != null) 'not aired yet',
          ?state,
        ].join(', '),
        excludeSemantics: true,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedScale(
                  scale: _hot ? 1.035 : 1,
                  duration: Motion.base,
                  curve: Motion.emphasized,
                  child: AnimatedContainer(
                    duration: Motion.base,
                    decoration: ShapeDecoration(
                      shape: RoundedSuperellipseBorder(borderRadius: radius),
                      shadows: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: _hot ? 0.55 : 0.3,
                          ),
                          blurRadius: _hot ? 30 : 12,
                          offset: Offset(0, _hot ? 14 : 6),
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
                            NetImage(e.stillUrl ?? widget.show.backdropUrl),
                            AnimatedOpacity(
                              opacity: _hot ? 1 : 0,
                              duration: Motion.base,
                              child: const ColoredBox(
                                color: Color(0x59000000),
                                child: Center(
                                  child: Icon(
                                    Icons.play_circle_fill_rounded,
                                    size: 52,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            if (progress != null && !progress.watched)
                              Positioned(
                                left: Space.x3,
                                right: Space.x3,
                                bottom: Space.x3,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: LinearProgressIndicator(
                                    value: progress.fraction,
                                    minHeight: 4,
                                    backgroundColor: Colors.white24,
                                    valueColor: const AlwaysStoppedAnimation(
                                      Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            if (progress != null && progress.watched)
                              Positioned(
                                top: Space.x2,
                                right: Space.x2,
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
                            IgnorePointer(
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  shape: RoundedSuperellipseBorder(
                                    borderRadius: radius,
                                    side: BorderSide(
                                      color: Colors.white.withValues(
                                        alpha: _hot ? 0.24 : 0.08,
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
                const SizedBox(height: Space.x3),
                Text(
                  sub,
                  style: AppText.eyebrow.copyWith(
                    letterSpacing: 0.6,
                    color: AppColors.textDim,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  e.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.headline,
                ),
                if (e.overview != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    e.overview!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.subhead,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Facts table at the end of the page.
class _About extends StatelessWidget {
  const _About({required this.details});
  final MediaDetails details;

  @override
  Widget build(BuildContext context) {
    final item = details.item;
    final facts = <(String, String)>[
      if (details.releaseDate != null && details.releaseDate!.isNotEmpty)
        ('Released', formatDateText(details.releaseDate!)),
      if (details.runtime != null && details.runtime! > 0)
        ('Runtime', _runtime(details.runtime!)),
      if (item.rating != null && item.rating! > 0)
        ('Rating', '${item.rating!.toStringAsFixed(1)} / 10'),
      if (item.genres.isNotEmpty) ('Genres', item.genres.join(', ')),
      if (details.directors.isNotEmpty)
        (
          item.type == MediaType.series ? 'Created by' : 'Director',
          details.directors.join(', '),
        ),
      if (details.status != null) ('Status', details.status!),
      if (item.imdbId != null) ('IMDb', item.imdbId!),
    ];
    if (facts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(context.gutter, Space.x4, context.gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('About', style: AppText.title2),
          const SizedBox(height: Space.x4),
          Container(
            padding: const EdgeInsets.all(Space.x6),
            decoration: ShapeDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(Radii.xl),
                side: const BorderSide(color: AppColors.hairline, width: 0.8),
              ),
            ),
            child: Wrap(
              spacing: Space.x12,
              runSpacing: Space.x5,
              children: [
                for (final (k, v) in facts)
                  SizedBox(
                    width: context.isCompact ? double.infinity : 240,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(k.toUpperCase(), style: AppText.eyebrow),
                        const SizedBox(height: Space.x1),
                        Text(v, style: AppText.callout),
                      ],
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

/// Only titles from the same franchise: the TMDB collection plus the wider
/// shared universe (e.g. every MCU film and series).
class _FranchiseRow extends ConsumerWidget {
  const _FranchiseRow({required this.details});
  final MediaDetails details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(franchiseProvider(details));
    final data = f.value;
    if (f.hasError || (f.hasValue && (data == null || data.items.isEmpty))) {
      return const SizedBox.shrink();
    }
    // Only promise a row while loading when we already know there is one.
    if (f.isLoading && details.franchise == null) {
      return const SizedBox.shrink();
    }
    return MediaRow(
      title: 'More from this franchise',
      subtitle: data?.name ?? details.franchise?.name,
      items: data?.items ?? const [],
      loading: f.isLoading,
    );
  }
}
