import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/friendly_error.dart';
import '../../core/theme.dart';
import '../../sources/models.dart';
import '../../sources/source_aggregator.dart';
import '../../sources/source_prefs.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../history/history_store.dart';
import '../player/player_engine.dart';

/// Opens the source picker: a side panel on wide screens, a tall sheet on
/// phones. Picking a source resolves it and opens the player; with
/// [replace] (used from inside the player) it replaces the current player.
Future<void> showSourcePicker(
  BuildContext context,
  StreamRequest request, {
  bool replace = false,
  bool autoPlay = false,
}) {
  final wide = context.isWide;
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close sources',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 380),
    transitionBuilder: (_, a, _, child) {
      final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return SlideTransition(
        position: Tween(
          begin: wide ? const Offset(1, 0) : const Offset(0, 1),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
    pageBuilder: (_, _, _) => Align(
      alignment: wide ? Alignment.centerRight : Alignment.bottomCenter,
      child: SizedBox(
        width: wide ? 560 : double.infinity,
        height: wide
            ? double.infinity
            : MediaQuery.sizeOf(context).height * 0.88,
        child: Padding(
          padding: wide ? const EdgeInsets.all(12) : EdgeInsets.zero,
          child: _SourcePanel(
            request: request,
            replace: replace,
            autoPlay: autoPlay,
          ),
        ),
      ),
    ),
  );
}

enum SourceSort {
  best('Best match', Icons.auto_awesome_rounded),
  quality('Highest quality', Icons.high_quality_rounded),
  size('Largest file', Icons.storage_rounded),
  smallest('Smallest file', Icons.compress_rounded),
  seeders('Most seeders', Icons.groups_rounded),
  provider('Provider', Icons.extension_rounded);

  const SourceSort(this.label, this.icon);
  final String label;
  final IconData icon;

  List<StreamSource> apply(List<StreamSource> list) {
    final out = [...list];
    switch (this) {
      case SourceSort.best:
        break; // aggregator order
      case SourceSort.quality:
        out.sort(_byQuality);
      case SourceSort.size:
        out.sort((a, b) => (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0));
      case SourceSort.smallest:
        out.sort(
          (a, b) => (a.sizeBytes ?? 1 << 52).compareTo(b.sizeBytes ?? 1 << 52),
        );
      case SourceSort.seeders:
        out.sort((a, b) {
          final s = (b.seeders ?? -1).compareTo(a.seeders ?? -1);
          return s != 0 ? s : _byQuality(a, b);
        });
      case SourceSort.provider:
        // Case-insensitive ("comet" next to "Comet"), and each provider's
        // best sources first instead of in arrival order.
        out.sort((a, b) {
          final p = a.provider.toLowerCase().compareTo(
            b.provider.toLowerCase(),
          );
          return p != 0 ? p : _byQuality(a, b);
        });
    }
    return out;
  }

  static int _byQuality(StreamSource a, StreamSource b) {
    final q = b.quality.rank.compareTo(a.quality.rank);
    return q != 0 ? q : (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0);
  }
}

class _SourcePanel extends ConsumerStatefulWidget {
  const _SourcePanel({
    required this.request,
    this.replace = false,
    this.autoPlay = false,
  });
  final StreamRequest request;
  final bool replace;

  /// Up next: play the best instant source by itself unless the user
  /// touches the panel first.
  final bool autoPlay;

  @override
  ConsumerState<_SourcePanel> createState() => _SourcePanelState();
}

class _SourcePanelState extends ConsumerState<_SourcePanel> {
  StreamQuality? _quality;
  bool _instantOnly = false;
  SourceSort _sort = SourceSort.best;
  String? _resolving;

  /// Also list the sources the user's preferences hid.
  bool _showHidden = false;

  // Background preload of the most likely pick.
  late final PlayerWarmup _warmup = ref.read(playerWarmupProvider);
  Timer? _preloadTimer;
  String? _preloaded;
  int _preloads = 0;
  late bool _autoPlay = widget.autoPlay;
  Timer? _autoTimer;

  @override
  void initState() {
    super.initState();
    // Start mpv and its video surface now, while the list loads.
    _warmup.warmSoon(Duration.zero);
    if (_autoPlay) {
      // Give slower providers a moment, then take the best so far.
      _autoTimer = Timer(const Duration(seconds: 12), _autoPick);
      // Any key means the user is choosing too: D-pad and keyboard users
      // browse the list with arrows, and up next must not start playing
      // under them while they do.
      HardwareKeyboard.instance.addHandler(_onKey);
    }
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent) _cancelAuto();
    return false;
  }

  @override
  void dispose() {
    _preloadTimer?.cancel();
    _autoTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _warmup.dropPreparedSoon();
    super.dispose();
  }

  static bool _instant(StreamSource s) => s.url != null || s.cached == true;

  StreamSource? _best(SourcesState state) =>
      state.sources.where(_instant).firstOrNull;

  void _onSources(SourcesState state) {
    _preloadTimer?.cancel();
    _preloadTimer = Timer(
      Duration(milliseconds: state.loading ? 1200 : 200),
      () => _preload(state),
    );
    if (_autoPlay && !state.loading) _autoPick();
  }

  Future<void> _preload(SourcesState state) async {
    final best = _best(state);
    if (best == null || !mounted || _resolving != null) return;
    if (_preloaded == best.dedupeKey || _preloads >= 2) return;
    _preloaded = best.dedupeKey;
    _preloads++;
    try {
      final resolver = ref.read(streamResolverProvider);
      final history = ref.read(historyStoreProvider);
      final playable = await resolver.resolve(best, widget.request);
      final saved = await history.get(widget.request);
      if (!mounted || _resolving != null) return;
      await _warmup.prepare(
        playable,
        start: saved != null && saved.resumable ? saved.position : null,
      );
    } catch (_) {
      // The tap path reports errors; a failed preload is silent.
    }
  }

  void _autoPick() {
    if (!_autoPlay || !mounted || _resolving != null) return;
    final best = _best(ref.read(sourcesProvider(widget.request)));
    if (best == null) return;
    _autoPlay = false;
    _autoTimer?.cancel();
    _play(best);
  }

  void _cancelAuto() {
    if (!_autoPlay) return;
    _autoTimer?.cancel();
    setState(() => _autoPlay = false);
  }

  Future<void> _play(StreamSource s) async {
    _preloadTimer?.cancel();
    setState(() => _resolving = s.dedupeKey);
    try {
      final playable = await ref
          .read(streamResolverProvider)
          .resolve(s, widget.request);
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      widget.replace
          ? router.pushReplacement('/play', extra: playable)
          : router.push('/play', extra: playable);
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolving = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not open this source. ${describeError(e).message}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sourcesProvider(widget.request), (_, next) => _onSources(next));
    final state = ref.watch(sourcesProvider(widget.request));
    bool keep(StreamSource s) {
      if (_quality != null && s.quality != _quality) return false;
      if (_instantOnly && !(s.cached == true || s.url != null)) return false;
      return true;
    }

    final visible = _sort.apply(state.sources.where(keep).toList());
    final hidden = state.hidden.where((h) => keep(h.source)).toList();
    final radius = context.isWide
        ? BorderRadius.circular(24)
        : const BorderRadius.vertical(top: Radius.circular(28));

    return Listener(
      // Any touch on the panel means the user is choosing themselves.
      onPointerDown: (_) => _cancelAuto(),
      child: ClipRRect(
        borderRadius: radius,
        child: Glass(
          radius: 0,
          opacity: 0.1,
          blur: 30,
          child: ColoredBox(
            color: AppColors.background.withValues(alpha: 0.75),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Sources', style: AppText.title2),
                            Text(
                              widget.request.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.textDim),
                            ),
                            if (state.providers.isNotEmpty)
                              AnimatedSwitcher(
                                duration: Motion.base,
                                child: Text(
                                  key: ValueKey(state.loading),
                                  state.loading
                                      ? '${state.sources.length} found · '
                                            '${state.providers.values.where((p) => p.state != ProviderState.loading).length}'
                                            ' of ${state.providers.length} sources answered'
                                      : '${_plural(state.sources.length, 'stream')} from '
                                            '${_plural(state.providers.length, 'source')}'
                                            '${state.hidden.isEmpty ? '' : ' · ${state.hidden.length} hidden'}',
                                  style: AppText.footnote,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (state.sources.isNotEmpty)
                        SortMenu<SourceSort>(
                          value: _sort,
                          options: SourceSort.values,
                          labelOf: (s) => s.label,
                          iconOf: (s) => s.icon,
                          onChanged: (s) => setState(() => _sort = s),
                        ),
                      IconButton(
                        tooltip: 'Close sources',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                if (state.providers.isNotEmpty)
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        for (final e in state.providers.entries)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _ProviderChip(name: e.key, status: e.value),
                          ),
                      ],
                    ),
                  ),
                if (state.sources.isNotEmpty)
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      children: [
                        Center(
                          child: Pill(
                            label: 'Instant',
                            icon: Icons.bolt_rounded,
                            selected: _instantOnly,
                            onTap: () =>
                                setState(() => _instantOnly = !_instantOnly),
                          ),
                        ),
                        const SizedBox(width: 8),
                        for (final q in [
                          null,
                          StreamQuality.uhd,
                          StreamQuality.fhd,
                          StreamQuality.hd,
                          StreamQuality.sd,
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Center(
                              child: Pill(
                                label: q?.label ?? 'All',
                                selected: _quality == q,
                                onTap: () => setState(() => _quality = q),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (_autoPlay) _AutoPlayBanner(onCancel: _cancelAuto),
                if (state.loading)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  const SizedBox(height: 2),
                if (!state.noProviders &&
                    !state.missingImdb &&
                    !state.providers.values.any(
                      (p) => p.kind == SourceKind.plugin,
                    ))
                  _HttpCallout(onOpenSettings: _openSettings),
                Expanded(child: _body(state, visible, hidden)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool get _filtered => _quality != null || _instantOnly;

  void _clearFilters() => setState(() {
    _quality = null;
    _instantOnly = false;
  });

  void _openSettings() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go('/settings');
  }

  Widget _body(
    SourcesState state,
    List<StreamSource> visible,
    List<HiddenSource> hidden,
  ) {
    if (state.missingImdb) {
      return const _Message(
        icon: Icons.link_off_rounded,
        text: 'This title has no IMDb id, so sources can\'t look it up.',
      );
    }
    if (state.noProviders) {
      return _Message(
        icon: Icons.extension_rounded,
        text:
            'No sources set up yet.\nAdd a plugin repository or a Stremio '
            'addon in Settings. TorBox needs an addon or plugin that returns '
            'torrents.',
        action: TextButton(
          onPressed: _openSettings,
          child: const Text('Open Settings'),
        ),
      );
    }
    if (visible.isEmpty && (hidden.isEmpty || !_showHidden)) {
      // The quick filters emptied the list: clearing them is the fix,
      // whatever the source preferences hide on top.
      final total = state.sources.length + state.hidden.length;
      if (_filtered && total > 0) {
        return _Message(
          icon: Icons.filter_alt_off_rounded,
          text: 'None of the ${_plural(total, 'stream')} match these filters.',
          action: TextButton(
            onPressed: _clearFilters,
            child: const Text('Clear filters'),
          ),
        );
      }
      if (hidden.isNotEmpty && !state.loading) {
        return _Message(
          icon: Icons.filter_alt_rounded,
          text:
              'All ${hidden.length} sources were hidden by your source '
              'preferences.',
          action: TextButton(
            onPressed: () => setState(() => _showHidden = true),
            child: const Text('Show them'),
          ),
        );
      }
      return state.loading
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (var i = 0; i < 6; i++)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Skeleton(height: 82),
                  ),
              ],
            )
          : const _Message(
              icon: Icons.search_off_rounded,
              text: 'No matching sources found.',
            );
    }
    final best = _sort == SourceSort.best ? state.sources.firstOrNull : null;
    final shown = _showHidden ? hidden : const <HiddenSource>[];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      // Visible sources, then the hidden footer, then (when shown) the
      // hidden sources themselves.
      itemCount: visible.length + (hidden.isEmpty ? 0 : 1) + shown.length,
      itemBuilder: (_, i) {
        if (i == visible.length) {
          return _HiddenFooter(
            count: hidden.length,
            showing: _showHidden,
            onToggle: () => setState(() => _showHidden = !_showHidden),
          );
        }
        final h = i > visible.length ? shown[i - visible.length - 1] : null;
        final s = h?.source ?? visible[i];
        return _SourceTile(
              key: ValueKey(s.dedupeKey),
              source: s,
              busy: _resolving == s.dedupeKey,
              disabled: _resolving != null,
              best: identical(s, best),
              hiddenReason: h?.reason,
              onTap: () => _play(s),
            )
            .animate()
            .fadeIn(delay: (25 * i.clamp(0, 12)).ms, duration: 300.ms)
            .slideX(begin: 0.06);
      },
    );
  }
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

class _ProviderChip extends StatelessWidget {
  const _ProviderChip({required this.name, required this.status});
  final String name;
  final ProviderStatus status;

  @override
  Widget build(BuildContext context) {
    final icon = switch (status.state) {
      ProviderState.loading => const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      ProviderState.done => const Icon(
        Icons.check_circle_rounded,
        size: 16,
        color: AppColors.green,
      ),
      ProviderState.failed => const Icon(
        Icons.error_rounded,
        size: 16,
        color: AppColors.pink,
      ),
    };
    final t = status.elapsed;
    final time = t == null
        ? ''
        : t.inMilliseconds < 1000
        ? ' · ${t.inMilliseconds}ms'
        : ' · ${(t.inMilliseconds / 1000).toStringAsFixed(1)}s';
    final kind = switch (status.kind) {
      SourceKind.addon => 'Stremio addon',
      SourceKind.plugin => 'HTTP plugin',
      SourceKind.indexer => 'Torznab indexer',
    };
    return Tooltip(
      message: status.error == null ? kind : '$kind: ${status.error}',
      child: Chip(
        avatar: icon,
        visualDensity: VisualDensity.compact,
        label: Text(switch (status.state) {
          ProviderState.done => '$name · ${status.count}$time',
          ProviderState.failed => '$name$time',
          ProviderState.loading => name,
        }, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}

class _SourceTile extends StatefulWidget {
  const _SourceTile({
    super.key,
    required this.source,
    required this.busy,
    required this.disabled,
    required this.onTap,
    this.best = false,
    this.hiddenReason,
  });

  final StreamSource source;
  final bool busy;
  final bool disabled;
  final VoidCallback onTap;

  /// The top pick under the user's preferences: gets the ice rim.
  final bool best;

  /// Set when the preferences hid this source and the user asked to see it.
  final String? hiddenReason;

  @override
  State<_SourceTile> createState() => _SourceTileState();
}

class _SourceTileState extends State<_SourceTile> {
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) {
    final s = widget.source;
    final instant = s.cached == true || s.url != null;
    final meta = [
      if (widget.hiddenReason != null) 'Hidden: ${widget.hiddenReason}',
      s.provider,
      if (formatBytes(s.sizeBytes).isNotEmpty) formatBytes(s.sizeBytes),
      if (s.seeders != null) '${s.seeders} seeds',
      if (s.isTorrent && s.cached == false) 'not cached',
    ];
    final best = widget.best;
    Widget tile = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: _hot ? 0.1 : 0.05),
        borderRadius: BorderRadius.circular(Radii.card),
        border: best
            ? null
            : Border.all(
                color: Colors.white.withValues(alpha: _hot ? 0.16 : 0.06),
              ),
        boxShadow: best
            ? [
                BoxShadow(
                  color: AppColors.ice.withValues(alpha: _hot ? 0.28 : 0.16),
                  blurRadius: 22,
                  spreadRadius: -6,
                ),
              ]
            : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: widget.disabled ? null : widget.onTap,
        onHover: (v) => setState(() => _hover = v),
        onFocusChange: (v) => setState(() => _focus = v),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _QualityBadge(quality: s.quality),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.description?.isNotEmpty == true
                          ? s.description!.split('\n').first
                          : s.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta.join('  ·  '),
                      style: const TextStyle(
                        color: AppColors.textDim,
                        fontSize: 12,
                      ),
                    ),
                    if (s.tags.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final tag in s.tags)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Text(
                                tag,
                                style: const TextStyle(fontSize: 10.5),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 28,
                height: 28,
                child: Semantics(
                  label: widget.busy
                      ? 'Opening'
                      : instant
                      ? 'Plays instantly'
                      : 'Needs download',
                  child: widget.busy
                      ? const CircularProgressIndicator(strokeWidth: 2.5)
                      : instant
                      ? context.reduceMotion
                            ? const Icon(
                                Icons.bolt_rounded,
                                color: AppColors.gold,
                              )
                            : const Icon(
                                    Icons.bolt_rounded,
                                    color: AppColors.gold,
                                  )
                                  .animate(
                                    onPlay: (c) => c.repeat(reverse: true),
                                  )
                                  .scaleXY(
                                    begin: 0.9,
                                    end: 1.1,
                                    duration: 900.ms,
                                  )
                      : const Icon(
                          Icons.cloud_download_outlined,
                          color: AppColors.textDim,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (best) {
      tile = Stack(
        children: [
          tile,
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: RimPainter(
                  radius: Radii.card,
                  gradient: AppColors.focusRim,
                  width: 1.2,
                  opacity: _hot ? 1 : 0.75,
                ),
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: 8,
            child: IgnorePointer(
              child: Text(
                'BEST MATCH',
                style: AppText.footnote.copyWith(
                  color: AppColors.ice,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        label: best ? 'Best match' : null,
        child: Opacity(
          opacity: widget.hiddenReason != null ? 0.62 : 1,
          child: tile,
        ),
      ),
    );
  }
}

/// "12 hidden by your preferences · Show" under the list.
class _HiddenFooter extends StatelessWidget {
  const _HiddenFooter({
    required this.count,
    required this.showing,
    required this.onToggle,
  });
  final int count;
  final bool showing;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
    child: Row(
      children: [
        const Icon(
          Icons.filter_alt_rounded,
          size: 16,
          color: AppColors.textFaint,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$count hidden by your preferences',
            style: AppText.footnote,
          ),
        ),
        TextButton(onPressed: onToggle, child: Text(showing ? 'Hide' : 'Show')),
      ],
    ),
  );
}

class _QualityBadge extends StatelessWidget {
  const _QualityBadge({required this.quality});
  final StreamQuality quality;

  @override
  Widget build(BuildContext context) {
    final premium = quality == StreamQuality.uhd;
    return Container(
      width: 58,
      padding: const EdgeInsets.symmetric(vertical: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: premium ? Colors.white : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Text(
        quality.label,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 12,
          letterSpacing: 0.4,
          color: premium
              ? Colors.black
              : quality == StreamQuality.cam
              ? AppColors.pink
              : Colors.white,
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: AppColors.textDim),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textDim, height: 1.5),
          ),
          ?action,
        ],
      ).animate().fadeIn(),
    ),
  );
}

/// Shown when no HTTP plugin providers ran: they are the fallback that
/// works when addons and TorBox come back empty.
class _HttpCallout extends StatelessWidget {
  const _HttpCallout({required this.onOpenSettings});
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: AppColors.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: const BorderSide(color: AppColors.hairline, width: 0.8),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            const Icon(Icons.hub_rounded, size: 20, color: AppColors.textDim),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'No HTTP sources are set up. Add a plugin repository in '
                'Settings for direct streams that work without TorBox or '
                'addons.',
                style: TextStyle(color: AppColors.textDim, fontSize: 13),
              ),
            ),
            TextButton(
              onPressed: onOpenSettings,
              child: const Text('Add plugins'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AutoPlayBanner extends StatelessWidget {
  const _AutoPlayBanner({required this.onCancel});
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.md),
        color: AppColors.violet.withValues(alpha: 0.14),
        border: Border.all(color: AppColors.violet.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.bolt_rounded, size: 18, color: AppColors.violet),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Up next: playing the best instant source',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(onPressed: onCancel, child: const Text('Choose myself')),
        ],
      ),
    ),
  ).animate().fadeIn(duration: 250.ms).slideY(begin: -0.2);
}
