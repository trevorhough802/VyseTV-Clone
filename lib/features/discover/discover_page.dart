import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../metadata/metadata_provider.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';

/// A browse filter: one of the built-in catalogs or a genre.
class BrowseFilter {
  const BrowseFilter.kind(this.label, this.kind) : genre = null;
  BrowseFilter.genre(Genre g) : label = g.name, genre = g, kind = null;

  final String label;
  final CatalogKind? kind;
  final Genre? genre;

  String get key => genre != null ? 'g:${genre!.id}' : 'k:${kind!.name}';
}

const browseKinds = [
  BrowseFilter.kind('Popular', CatalogKind.popular),
  BrowseFilter.kind('Trending', CatalogKind.trending),
  BrowseFilter.kind('Top rated', CatalogKind.topRated),
  BrowseFilter.kind('New', CatalogKind.newReleases),
];

/// Paged, sortable poster grid shared by Discover and genre pages.
class BrowseController extends ChangeNotifier {
  BrowseController(this._source);

  /// Reads the current metadata source (it can change in Settings).
  final MetadataProvider Function() _source;

  MediaType type = MediaType.movie;
  BrowseFilter filter = browseKinds.first;
  SortMode sort = SortMode.popular;

  final List<MediaItem> _raw = [];
  List<MediaItem> items = const [];
  int _page = 0;
  bool loading = false;
  bool done = false;
  Object? error;
  int _gen = 0;
  bool _disposed = false;

  /// Whether [loadMore] has anything left to do: not busy, not at the end,
  /// and not stopped on a failed page (that waits for [retry]).
  bool get canLoadMore => !loading && !done && error == null && !_disposed;

  void reset() {
    if (_disposed) return;
    _gen++;
    _raw.clear();
    items = const [];
    _page = 0;
    done = false;
    error = null;
    loading = false;
    notifyListeners();
    loadMore();
  }

  /// Shows [e] as the page's error (for failures before the first page,
  /// such as a genre lookup).
  void fail(Object e) {
    if (_disposed) return;
    _gen++;
    _raw.clear();
    items = const [];
    loading = false;
    error = e;
    notifyListeners();
  }

  /// Tries the failed page again.
  void retry() {
    if (_disposed) return;
    error = null;
    loadMore();
  }

  Future<void> loadMore() async {
    // A failed page is not retried on every scroll tick: that hammered the
    // server while offline. The footer's Try again calls [retry].
    if (!canLoadMore) return;
    final gen = _gen;
    loading = true;
    notifyListeners();
    try {
      final p = _source();
      final next = _page + 1;
      final res = filter.genre != null
          ? await p.byGenre(type, filter.genre!, page: next, sort: sort)
          : await p.catalog(type, filter.kind!, page: next);
      if (gen != _gen || _disposed) return;
      final seen = _raw.map((e) => e.key).toSet();
      _raw.addAll(res.where((e) => seen.add(e.key)));
      // Genre lists come sorted from the server; catalogs sort locally.
      items = filter.genre != null ? List.of(_raw) : sort.apply(_raw);
      _page = next;
      done = res.isEmpty || next >= 25;
    } catch (e) {
      if (gen != _gen || _disposed) return;
      error = e;
    }
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    // A page still loading when the user leaves must not notify a disposed
    // notifier (that throws in debug builds).
    _disposed = true;
    super.dispose();
  }
}

/// Keeps loading pages while the grid is shorter than the viewport, so wide
/// windows that show the whole first page still get the next one (with no
/// scroll there was nothing to trigger it).
void fillViewport(ScrollController scroll, BrowseController c) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!scroll.hasClients || !c.canLoadMore || c.items.isEmpty) return;
    if (scroll.position.extentAfter < 900) c.loadMore();
  });
}

/// The end of a browse grid: a spinner while the next page loads, or a
/// retry row when it failed.
class BrowseFooter extends StatelessWidget {
  const BrowseFooter({super.key, required this.controller, this.bottom = 120});
  final BrowseController controller;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    Widget child = const SizedBox.shrink();
    if (c.items.isNotEmpty && c.loading) {
      child = const CircularProgressIndicator();
    } else if (c.items.isNotEmpty && c.error != null) {
      child = Column(
        key: const ValueKey('browse-more-error'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "Couldn't load more titles.",
            style: AppText.callout.copyWith(color: AppColors.textDim),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: c.retry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      );
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.only(top: 16, bottom: bottom),
        child: Center(
          child: AnimatedSwitcher(duration: Motion.fast, child: child),
        ),
      ),
    );
  }
}

class BrowseGrid extends StatelessWidget {
  const BrowseGrid({super.key, required this.controller, this.onRetry});
  final BrowseController controller;

  /// What Try again does on a full-page error; defaults to a reload.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.items.isEmpty && c.loading) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: context.gutter),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: context.isCompact ? 130 : 180,
            childAspectRatio: 2 / 3,
            mainAxisSpacing: 18,
            crossAxisSpacing: 16,
          ),
          itemCount: 18,
          itemBuilder: (_, i) =>
              const Skeleton(radius: 16).animate().fadeIn(delay: (30 * i).ms),
        ),
      );
    }
    if (c.items.isEmpty && c.error != null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: ErrorView(error: c.error!, onRetry: onRetry ?? c.reset),
      );
    }
    if (c.items.isEmpty && c.done) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Text(
            'Nothing here yet.',
            style: TextStyle(color: AppColors.textDim),
          ),
        ),
      );
    }
    return PosterGrid(items: c.items);
  }
}

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  final _scroll = ScrollController();
  late final _c = BrowseController(() => ref.read(metadataProvider));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 900) _c.loadMore();
    });
    _c.addListener(() => fillViewport(_scroll, _c));
    WidgetsBinding.instance.addPostFrameCallback((_) => _c.reset());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _c.dispose();
    super.dispose();
  }

  void _restart() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _c.reset();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(metadataProvider, (_, _) => _restart());
    final genres = ref.watch(genresProvider(_c.type)).value ?? const [];
    final filters = [
      ...browseKinds,
      for (final g in genres) BrowseFilter.genre(g),
    ];

    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  context.gutter,
                  28,
                  context.gutter,
                  16,
                ),
                child: PageHeader(
                  title: 'Discover',
                  subtitle:
                      'Browse catalogs and genres. Tap any genre on a '
                      'title to jump here.',
                  trailing: context.isCompact
                      ? null
                      : TypeToggle(
                          value: _c.type,
                          onChanged: (v) {
                            _c.type = v;
                            _c.filter = browseKinds.first;
                            _restart();
                          },
                        ),
                ),
              ),
            ),
          ),
          if (context.isCompact)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  context.gutter,
                  0,
                  context.gutter,
                  12,
                ),
                child: TypeToggle(
                  value: _c.type,
                  onChanged: (v) {
                    _c.type = v;
                    _c.filter = browseKinds.first;
                    _restart();
                  },
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(right: context.gutter),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: ListView.separated(
                        padding: EdgeInsets.only(
                          left: context.gutter,
                          right: 12,
                        ),
                        scrollDirection: Axis.horizontal,
                        itemCount: filters.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final f = filters[i];
                          return Center(
                            child: Pill(
                              label: f.label,
                              selected: f.key == _c.filter.key,
                              onTap: () {
                                _c.filter = f;
                                _restart();
                              },
                            ),
                          ).animate().fadeIn(delay: (20 * i.clamp(0, 15)).ms);
                        },
                      ),
                    ),
                  ),
                  SortMenu<SortMode>(
                    value: _c.sort,
                    options: SortMode.values,
                    labelOf: (s) => s.label,
                    iconOf: (s) => s.icon,
                    onChanged: (s) {
                      _c.sort = s;
                      _restart();
                    },
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          BrowseGrid(controller: _c),
          BrowseFooter(controller: _c),
        ],
      ),
    );
  }
}

/// Everything in one genre, sortable, for movies or series.
class GenrePage extends ConsumerStatefulWidget {
  const GenrePage({super.key, required this.type, required this.name});
  final MediaType type;
  final String name;

  @override
  ConsumerState<GenrePage> createState() => _GenrePageState();
}

class _GenrePageState extends ConsumerState<GenrePage> {
  final _scroll = ScrollController();
  late final _c = BrowseController(() => ref.read(metadataProvider))
    ..type = widget.type;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 900) _c.loadMore();
    });
    _c.addListener(() => fillViewport(_scroll, _c));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  int _lookup = 0;

  Future<void> _load() async {
    // Quick Movies/Series flips race: only the latest lookup may apply.
    final token = ++_lookup;
    final Genre g;
    try {
      g = await ref.read(
        genreByNameProvider((type: _c.type, name: widget.name)).future,
      );
    } catch (e) {
      // Previously the page stayed blank forever when the lookup failed.
      if (mounted && token == _lookup) _c.fail(e);
      return;
    }
    if (!mounted || token != _lookup) return;
    _c.filter = BrowseFilter.genre(g);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _c.reset();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          ListenableBuilder(
            listenable: _c,
            builder: (context, _) => CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        context.gutter,
                        76,
                        context.gutter,
                        16,
                      ),
                      child: PageHeader(
                        title: widget.name,
                        subtitle: 'Genre',
                        trailing: SortMenu<SortMode>(
                          value: _c.sort,
                          options: SortMode.values,
                          labelOf: (s) => s.label,
                          iconOf: (s) => s.icon,
                          onChanged: (s) {
                            _c.sort = s;
                            _load();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      context.gutter,
                      0,
                      context.gutter,
                      16,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TypeToggle(
                        value: _c.type,
                        onChanged: (v) {
                          _c.type = v;
                          _load();
                        },
                      ),
                    ),
                  ),
                ),
                BrowseGrid(controller: _c, onRetry: _load),
                BrowseFooter(controller: _c, bottom: 80),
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
                  context.canPop() ? context.pop() : context.go('/discover'),
            ).animate().fadeIn(delay: 150.ms).slideX(begin: -0.5),
          ),
        ],
      ),
    );
  }
}

/// Movies / Series switch with a sliding gradient thumb.
class TypeToggle extends StatelessWidget {
  const TypeToggle({super.key, required this.value, required this.onChanged});
  final MediaType value;
  final ValueChanged<MediaType> onChanged;

  @override
  Widget build(BuildContext context) {
    const w = 92.0;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: SizedBox(
        width: w * 2,
        height: 30,
        child: Stack(
          children: [
            AnimatedAlign(
              alignment: value == MediaType.movie
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              duration: Motion.base,
              curve: Motion.emphasized,
              child: Container(
                width: w,
                height: 30,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.ice.withValues(alpha: 0.45),
                      blurRadius: 16,
                      spreadRadius: -3,
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                for (final t in MediaType.values)
                  SizedBox(
                    width: w,
                    child: _ToggleOption(
                      label: t == MediaType.movie ? 'Movies' : 'Series',
                      selected: t == value,
                      onTap: () => onChanged(t),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One side of [TypeToggle]: tappable, keyboard / D-pad focusable with an
/// ice rim when focused, and announced as a selected button.
class _ToggleOption extends StatefulWidget {
  const _ToggleOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ToggleOption> createState() => _ToggleOptionState();
}

class _ToggleOptionState extends State<_ToggleOption> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: widget.selected,
        inMutuallyExclusiveGroup: true,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => widget.onTap(),
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: Motion.fast,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: _focused
                      ? AppColors.ice.withValues(alpha: 0.8)
                      : Colors.transparent,
                  width: 1.4,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                widget.label,
                style: AppText.callout.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: widget.selected ? Colors.black : AppColors.textDim,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension GenreNav on BuildContext {
  void openGenre(MediaType type, String name) =>
      push('/genre/${type.stremio}/${Uri.encodeComponent(name)}');
}
