import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_provider.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import '../history/continue_watching_row.dart';
import '../library/episode_tracker.dart';
import '../library/library_store.dart';
import '../library/lists_view.dart';
import '../library/new_episodes_row.dart';
import '../../sync/simkl.dart';
import '../shell/app_shell.dart';
import 'hero_carousel.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);
  final _ambient = ValueNotifier<String?>(null);

  static const _rows = <(String, String?, MediaType, CatalogKind, bool)>[
    ('Top 10 movies today', null, MediaType.movie, CatalogKind.trending, true),
    (
      'Trending series',
      'What everyone is watching',
      MediaType.series,
      CatalogKind.trending,
      false,
    ),
    ('Popular movies', null, MediaType.movie, CatalogKind.popular, false),
    ('Top 10 shows', null, MediaType.series, CatalogKind.popular, true),
    (
      'New releases',
      'Fresh in the last few weeks',
      MediaType.movie,
      CatalogKind.newReleases,
      false,
    ),
    (
      'Top rated movies',
      'Critically acclaimed',
      MediaType.movie,
      CatalogKind.topRated,
      false,
    ),
    ('Top rated series', null, MediaType.series, CatalogKind.topRated, false),
  ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _offset.value = _scroll.offset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    _ambient.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(heroItemsProvider);
    ref.invalidate(catalogProvider);
    ref.invalidate(simklPlaybackProvider);
    ref.invalidate(simklLibraryProvider);
    await ref.read(episodeTrackerProvider).clear().catchError((_) {});
    ref.invalidate(trackedShowsProvider);
    await ref
        .read(heroItemsProvider.future)
        .catchError((_) => <MediaDetails>[]);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = context.isWide;
    final heroH = (size.height * (context.isCompact ? 0.74 : 0.92)).clamp(
      460.0,
      1000.0,
    );
    // Rows slide up over the bottom of the hero.
    final overlap = context.isCompact ? 24.0 : 120.0;
    final hero = ref.watch(heroItemsProvider);
    final library = ref.watch(libraryProvider).value ?? const [];
    final hasTmdb = ref.watch(settingsProvider.select((s) => s.hasTmdb));

    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!hasTmdb) const _TmdbBanner(),
        const ContinueWatchingRow(),
        const NewEpisodesRow(),
        const PinnedListRows(),
        if (library.isNotEmpty)
          MediaRow(
            title: 'Up next from your library',
            items: [for (final e in library.take(20)) e.item],
          ),
        for (final (title, subtitle, type, kind, ranked) in _rows)
          _CatalogRow(
            title: title,
            subtitle: subtitle,
            type: type,
            kind: kind,
            ranked: ranked,
          ),
        const SizedBox(height: 120),
      ],
    );

    return Stack(
      children: [
        // The current hero's colours, washed across the whole page.
        Positioned.fill(
          child: ValueListenableBuilder<String?>(
            valueListenable: _ambient,
            builder: (_, url, _) => AmbientArtwork(url: url),
          ),
        ),
        RefreshIndicator(
          onRefresh: _refresh,
          edgeOffset: 40,
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              // One box so the rows paint above the hero they overlap
              // (a viewport paints earlier slivers on top).
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    hero.when(
                      data: (items) => items.isEmpty
                          ? SizedBox(height: heroH * 0.4)
                          : HeroCarousel(
                              items: items,
                              height: heroH,
                              scrollOffset: _offset,
                              bottomInset: overlap,
                              onChanged: (d) => _ambient.value =
                                  d.item.backdropUrl ?? d.item.posterUrl,
                            ),
                      loading: () => HeroSkeleton(height: heroH),
                      error: (e, _) => SizedBox(
                        height: heroH * 0.6,
                        child: ErrorView(
                          error: e,
                          // Offline takes the rows down with the hero, so
                          // trying again has to bring both back.
                          onRetry: _refresh,
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(0, -overlap),
                      child: rows,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Phones have no toolbar: a search capsule floats over the hero.
        if (!wide)
          Positioned(
            top: MediaQuery.paddingOf(context).top + Space.x3,
            left: context.gutter,
            right: context.gutter,
            child: const _PhoneSearchBar(),
          ),
      ],
    );
  }
}

class _PhoneSearchBar extends StatelessWidget {
  const _PhoneSearchBar();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const LogoGlyph(size: 30),
      const SizedBox(width: Space.x2),
      const GradientText(
        'Cinevora',
        style: TextStyle(
          fontFamily: 'InterDisplay',
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          shadows: [Shadow(color: Color(0x80000000), blurRadius: 12)],
        ),
      ),
      const SizedBox(width: Space.x4),
      Expanded(
        child: Pressable(
          semanticLabel: 'Search',
          hotScale: 1.01,
          onTap: () =>
              StatefulNavigationShell.of(context).goBranch(Tabs.search),
          builder: (hot, _) => Glass(
            radius: 99,
            opacity: hot ? 0.09 : 0.06,
            glow: hot ? AppColors.ice : null,
            child: SizedBox(
              height: 42,
              child: Row(
                children: [
                  const SizedBox(width: Space.x4),
                  const Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: AppColors.textDim,
                  ),
                  const SizedBox(width: Space.x2),
                  Text(
                    'Search',
                    style: AppText.callout.copyWith(color: AppColors.textDim),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  ).animate().fadeIn(duration: Motion.slow).moveY(begin: -8, end: 0);
}

class _CatalogRow extends ConsumerWidget {
  const _CatalogRow({
    required this.title,
    required this.type,
    required this.kind,
    this.subtitle,
    this.ranked = false,
  });

  final String title;
  final String? subtitle;
  final bool ranked;
  final MediaType type;
  final CatalogKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(catalogProvider((type: type, kind: kind, page: 1)));
    return MediaRow(
      title: title,
      subtitle: subtitle,
      ranked: ranked,
      items: data.value ?? const [],
      loading: data.isLoading && !data.hasValue,
      error: data.hasError && !data.hasValue ? data.error : null,
    );
  }
}

class _TmdbBanner extends StatelessWidget {
  const _TmdbBanner();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.gutter, 0, context.gutter, Space.x6),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Pressable(
        hotScale: 1.02,
        semanticLabel: 'Add a TMDB key in Settings',
        onTap: () => context.go('/settings'),
        builder: (hot, _) => Glass(
          radius: 99,
          opacity: hot ? 0.08 : 0.05,
          glow: hot ? AppColors.violet : null,
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x4,
            vertical: Space.x2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: AppColors.violet,
              ),
              const SizedBox(width: Space.x2),
              Flexible(
                child: Text(
                  context.isCompact
                      ? 'Add a TMDB key for cast photos and logos'
                      : 'Add a free TMDB key in Settings for cast photos, '
                            'logos and better trailers',
                  style: AppText.footnote.copyWith(color: AppColors.label),
                ),
              ),
              const SizedBox(width: Space.x2),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.textDim,
              ),
            ],
          ),
        ),
      ),
    ),
  ).animate().fadeIn(delay: 300.ms);
}
