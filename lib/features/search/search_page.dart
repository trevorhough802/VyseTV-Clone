import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_provider.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../discover/discover_page.dart';
import '../../widgets/media_cards.dart';

/// The text being searched, shared by the toolbar field and this page.
class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() {
    // Switching profiles starts with an empty search, so one person's
    // query isn't left showing for the next.
    ref.watch(currentProfileIdProvider);
    return '';
  }

  void set(String v) => state = v;

  /// Recent searches belong to the active profile.
  String get _recentKey =>
      profileScoped('recentSearches', ref.read(currentProfileIdProvider));

  /// Adds a finished query to recent searches.
  void remember(String q) {
    q = q.trim();
    if (q.isEmpty) return;
    final prefs = ref.read(sharedPrefsProvider);
    final recent = prefs.getStringList(_recentKey) ?? const [];
    prefs.setStringList(
      _recentKey,
      [q, ...recent.where((e) => e != q)].take(10).toList(),
    );
  }

  /// Removes one recent search.
  void forget(String q) {
    final prefs = ref.read(sharedPrefsProvider);
    final recent = prefs.getStringList(_recentKey) ?? const [];
    prefs.setStringList(_recentKey, [
      for (final e in recent)
        if (e != q) e,
    ]);
  }

  /// Clears every recent search.
  void clearRecent() => ref.read(sharedPrefsProvider).remove(_recentKey);
}

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  String _query = '';
  MediaType? _typeFilter;
  SortMode _sort = SortMode.popular;

  /// The last results shown. They stay up, dimmed, while the next query
  /// loads, so typing doesn't flash the page empty on every pause.
  List<MediaItem>? _shown;

  List<String> get _recent =>
      ref
          .read(sharedPrefsProvider)
          .getStringList(
            profileScoped('recentSearches', ref.read(currentProfileIdProvider)),
          ) ??
      const [];

  @override
  void initState() {
    super.initState();
    _controller.text = ref.read(searchQueryProvider);
    _query = _controller.text.trim();
  }

  void _onChanged(String v) {
    // Show or hide the clear button right away, not after the debounce.
    if (v.isEmpty != _controller.text.isEmpty || v.isEmpty) setState(() {});
    ref.read(searchQueryProvider.notifier).set(v);
  }

  /// Debounced follow of the shared query, wherever it was typed.
  void _follow(String v) {
    if (v != _controller.text) {
      // Typed in the toolbar: mirror it with the caret at the end (a bare
      // `.text =` resets the selection, so further typing landed oddly).
      _controller.value = TextEditingValue(
        text: v,
        selection: TextSelection.collapsed(offset: v.length),
      );
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  void _submit(String v) {
    _debounce?.cancel();
    ref.read(searchQueryProvider.notifier)
      ..set(v)
      ..remember(v);
    setState(() => _query = v.trim());
  }

  List<MediaItem> _filtered(List<MediaItem> items) => _sort.apply(
    _typeFilter == null
        ? items
        : items.where((e) => e.type == _typeFilter).toList(),
  );

  /// Opening a result counts as a finished search, so it's in Recent next
  /// time even though Enter was never pressed.
  Widget _grid(List<MediaItem> items, {bool dimmed = false}) =>
      SliverAnimatedOpacity(
        opacity: dimmed ? 0.45 : 1,
        duration: Motion.base,
        sliver: PosterGrid(
          items: items,
          onOpen: () =>
              ref.read(searchQueryProvider.notifier).remember(_controller.text),
        ),
      );

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(searchQueryProvider, (_, v) => _follow(v));
    // Rebuild with the new profile's recent searches after a switch.
    ref.watch(currentProfileIdProvider);
    final results = _query.isEmpty ? null : ref.watch(searchProvider(_query));
    if (results == null) {
      _shown = null;
    } else if (results.hasValue) {
      _shown = results.value;
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                context.gutter,
                28,
                context.gutter,
                8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PageHeader(
                    title: 'Search',
                    subtitle: 'Find any movie or show, or browse a genre.',
                  ),
                  const SizedBox(height: 18),
                  ListenableBuilder(
                    listenable: _focus,
                    builder: (_, child) => AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(Radii.md),
                        boxShadow: [
                          if (_focus.hasFocus)
                            BoxShadow(
                              color: AppColors.violet.withValues(alpha: 0.18),
                              blurRadius: 20,
                            ),
                        ],
                      ),
                      child: child,
                    ),
                    child: Glass(
                      radius: Radii.md,
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        autofocus: context.isWide,
                        onChanged: _onChanged,
                        onSubmitted: _submit,
                        textInputAction: TextInputAction.search,
                        style: AppText.body.copyWith(fontSize: 17),
                        decoration: InputDecoration(
                          hintText: 'Movies, shows…',
                          prefixIcon: const Icon(Icons.search_rounded),
                          fillColor: Colors.transparent,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 16,
                          ),
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          suffixIcon: _controller.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () {
                                    _controller.clear();
                                    _onChanged('');
                                    setState(() => _query = '');
                                  },
                                ),
                        ),
                      ),
                    ),
                  ).animate().fadeIn(delay: 100.ms).slideY(begin: 0.2),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (label, type, icon) in [
                              ('All', null, Icons.apps_rounded),
                              ('Movies', MediaType.movie, Icons.movie_rounded),
                              ('Series', MediaType.series, Icons.tv_rounded),
                            ])
                              Pill(
                                label: label,
                                icon: icon,
                                selected: _typeFilter == type,
                                onTap: () => setState(() => _typeFilter = type),
                              ),
                          ],
                        ),
                      ),
                      if (_query.isNotEmpty)
                        SortMenu<SortMode>(
                          value: _sort,
                          options: SortMode.values,
                          labelOf: (s) =>
                              s == SortMode.popular ? 'Best match' : s.label,
                          iconOf: (s) => s == SortMode.popular
                              ? Icons.auto_awesome_rounded
                              : s.icon,
                          onChanged: (s) => setState(() => _sort = s),
                        ).animate().fadeIn().scale(),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (results == null)
          _Recent(
            recent: _recent,
            type: _typeFilter ?? MediaType.movie,
            onTap: (q) {
              _controller.text = q;
              _submit(q);
            },
            onRemove: (q) {
              ref.read(searchQueryProvider.notifier).forget(q);
              setState(() {});
            },
            onClear: () {
              ref.read(searchQueryProvider.notifier).clearRecent();
              setState(() {});
            },
          )
        else
          ...results.when(
            data: (items) {
              final filtered = _filtered(items);
              if (filtered.isEmpty) {
                // Matches exist, just none of the chosen type.
                final hidden = items.isNotEmpty;
                return [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _Empty(
                      icon: Icons.sentiment_dissatisfied_rounded,
                      text: hidden
                          ? 'No ${_typeFilter == MediaType.movie ? 'movies' : 'series'} '
                                'match "$_query".'
                          : 'Nothing found. Try another title.',
                      action: hidden ? 'Show all results' : null,
                      onAction: () => setState(() => _typeFilter = null),
                    ),
                  ),
                ];
              }
              return [_grid(filtered)];
            },
            loading: () {
              final previous = _filtered(_shown ?? const []);
              return [
                if (previous.isEmpty)
                  const PosterGridSkeleton()
                else
                  _grid(previous, dimmed: true),
              ];
            },
            error: (e, _) => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: ErrorView(
                  error: e,
                  onRetry: () => ref.invalidate(searchProvider(_query)),
                ),
              ),
            ],
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

class _Recent extends ConsumerWidget {
  const _Recent({
    required this.recent,
    required this.type,
    required this.onTap,
    required this.onRemove,
    required this.onClear,
  });
  final List<String> recent;
  final MediaType type;
  final ValueChanged<String> onTap;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final genres = ref.watch(genresProvider(type)).value ?? const <Genre>[];
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: context.gutter, vertical: 16),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (recent.isEmpty && genres.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: _Empty(
                  icon: Icons.travel_explore_rounded,
                  text:
                      'Find any movie or show.\n'
                      'Sources come from your addons and plugins.',
                ),
              ),
            if (recent.isNotEmpty) ...[
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Recent',
                      style: TextStyle(
                        color: AppColors.textDim,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onClear,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textDim,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (i, q) in recent.indexed)
                    InputChip(
                      key: ValueKey(q),
                      avatar: const Icon(Icons.history_rounded, size: 16),
                      label: Text(q),
                      onPressed: () => onTap(q),
                      onDeleted: () => onRemove(q),
                      deleteIcon: const Icon(Icons.close_rounded, size: 16),
                      deleteButtonTooltipMessage: 'Remove "$q"',
                    ).animate().fadeIn(delay: (40 * i).ms).scale(),
                ],
              ),
              const SizedBox(height: 28),
            ],
            if (genres.isNotEmpty) ...[
              Text(
                'Browse ${type == MediaType.movie ? 'movie' : 'series'} genres',
                style: const TextStyle(
                  color: AppColors.textDim,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: context.isCompact ? 180 : 240,
                  mainAxisExtent: context.isCompact ? 64 : 84,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: genres.length,
                itemBuilder: (_, i) => GenreTile(
                  name: genres[i].name,
                  index: i,
                  onTap: () => context.openGenre(type, genres[i].name),
                ).animate().fadeIn(delay: (25 * i).ms).slideY(begin: 0.3),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });
  final IconData icon;
  final String text;

  /// Label of the button below the text; none when null.
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (context.reduceMotion)
          Icon(icon, size: 52, color: AppColors.textFaint)
        else
          Icon(icon, size: 52, color: AppColors.textFaint)
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .moveY(
                begin: -4,
                end: 4,
                duration: 1800.ms,
                curve: Curves.easeInOut,
              ),
        const SizedBox(height: 16),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textDim, height: 1.5),
        ),
        if (action != null) ...[
          const SizedBox(height: Space.x4),
          TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ],
    ).animate().fadeIn(duration: 500.ms),
  );
}

/// Colourful, hover-lifting tile for a genre.
class GenreTile extends StatelessWidget {
  const GenreTile({
    super.key,
    required this.name,
    required this.index,
    required this.onTap,
  });
  final String name;
  final int index;
  final VoidCallback onTap;

  static const _palette = [
    Color(0xFF8B7DFF),
    Color(0xFFFF6482),
    Color(0xFFFFB340),
    Color(0xFF64D2FF),
    Color(0xFF30D158),
    Color(0xFFBF5AF2),
    Color(0xFFFF9F0A),
    Color(0xFF5E5CE6),
  ];

  @override
  Widget build(BuildContext context) {
    final tint = _palette[index % _palette.length];
    final radius = BorderRadius.circular(Radii.lg);
    return Pressable(
      onTap: onTap,
      hotScale: 1.03,
      builder: (hot, _) => AnimatedContainer(
        duration: Motion.base,
        curve: Motion.emphasized,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(
            borderRadius: radius,
            side: BorderSide(
              color: Colors.white.withValues(alpha: hot ? 0.2 : 0.07),
              width: 0.8,
            ),
          ),
          color: AppColors.surface,
          shadows: [
            BoxShadow(
              color: hot
                  ? tint.withValues(alpha: 0.25)
                  : const Color(0x40000000),
              blurRadius: hot ? 28 : 12,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Soft coloured light from one corner.
            Positioned.fill(
              child: AnimatedOpacity(
                duration: Motion.base,
                opacity: hot ? 1 : 0.7,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(1.1, 1.3),
                      radius: 1.4,
                      colors: [
                        tint.withValues(alpha: 0.55),
                        tint.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.title3.copyWith(fontSize: 17),
                      ),
                    ),
                    AnimatedSlide(
                      offset: hot ? Offset.zero : const Offset(-0.3, 0),
                      duration: Motion.base,
                      curve: Motion.emphasized,
                      child: AnimatedOpacity(
                        opacity: hot ? 1 : 0,
                        duration: Motion.base,
                        child: const Icon(
                          Icons.arrow_forward_rounded,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
