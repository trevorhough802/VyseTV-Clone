import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/updater.dart';
import '../../metadata/tmdb_client.dart';
import '../../sources/plugins/plugin_repos.dart';
import '../../sources/source_prefs.dart';
import '../../sources/stremio_addons.dart';
import '../../sources/torbox.dart';
import '../../sources/torznab.dart';
import '../../sync/simkl.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../player/player_prefs.dart';
import 'addons_section.dart';
import 'diagnostics_section.dart';
import 'plugins_section.dart';
import 'profiles_section.dart';
import 'settings_widgets.dart';
import 'simkl_section.dart';
import 'source_prefs_section.dart';
import 'subtitle_style_section.dart';
import 'torznab_section.dart';

/// One page of Settings: shown in the sidebar on wide screens and as a
/// row that opens a sub-page on phones.
class _Category {
  const _Category({
    required this.id,
    required this.title,
    required this.blurb,
    required this.icon,
    required this.tint,
    required this.build,
    this.status,
  });

  final String id;
  final String title;

  /// One line under the title on the page header and phone list.
  final String blurb;
  final IconData icon;
  final Color tint;
  final List<Widget> Function(BuildContext, WidgetRef) build;

  /// Short live summary shown at the end of the row ("3 on", "Connected").
  final String? Function(WidgetRef)? status;
}

final _categories = <_Category>[
  _Category(
    id: 'metadata',
    title: 'Metadata',
    blurb: 'Where posters, cast, logos and episode details come from.',
    icon: Icons.auto_awesome_rounded,
    tint: const Color(0xFF6E6BFF),
    status: (ref) => ref.watch(settingsProvider).hasTmdb ? 'TMDB' : 'Cinemeta',
    build: (context, ref) {
      final s = ref.watch(settingsProvider);
      final n = ref.read(settingsProvider.notifier);
      return [
        SettingsGroup(
          title: 'TMDB',
          footer: s.hasTmdb
              ? 'Using TMDB for posters, cast, logos, episodes and franchises.'
              : 'Using Cinemeta. A free TMDB key adds cast photos, person '
                    'pages, title logos, richer episodes and the "More from '
                    'this franchise" row.',
          children: [
            KeyField(
              label: 'TMDB API key or read access token',
              hint: 'Leave empty to use Cinemeta (no key needed)',
              value: s.tmdbKey,
              onSave: n.setTmdbKey,
              validate: (v) => TmdbClient(v).validate(),
              helpUrl: 'https://www.themoviedb.org/settings/api',
            ),
          ],
        ),
      ];
    },
  ),
  _Category(
    id: 'streaming',
    title: 'Streaming',
    blurb: 'TorBox, torrent indexers and which sources you prefer.',
    icon: Icons.bolt_rounded,
    tint: const Color(0xFFFF9F0A),
    status: (ref) {
      final tb = ref.watch(settingsProvider).torboxKey.isNotEmpty;
      final ix = ref.watch(torznabProvider).where((i) => i.enabled).length;
      final rules = ref.watch(sourcePrefsProvider).activeRules;
      return [
        if (tb) 'TorBox',
        if (ix > 0) '$ix indexer${ix == 1 ? '' : 's'}',
        if (rules > 0) '$rules rule${rules == 1 ? '' : 's'}',
      ].join(' · ');
    },
    build: (context, ref) {
      final s = ref.watch(settingsProvider);
      final n = ref.read(settingsProvider.notifier);
      return [
        SettingsGroup(
          title: 'TorBox',
          footer:
              'TorBox turns torrent results from your addons, plugins and '
              'indexers into instant streams, and marks which ones are cached.',
          children: [
            KeyField(
              label: 'TorBox API key',
              hint: 'From torbox.app → Settings → API',
              value: s.torboxKey,
              onSave: n.setTorboxKey,
              validate: (v) => TorboxClient(v).validate(),
              helpUrl: 'https://torbox.app/settings',
            ),
          ],
        ),
        const SettingsGroup(
          title: 'Source preferences',
          footer:
              'Hidden sources stay one tap away in the Sources panel. The '
              'same ranking picks the preloaded and Up next source.',
          padded: false,
          children: [SourcePrefsSection()],
        ),
        const SettingsGroup(
          title: 'Torrent indexers',
          children: [TorznabSection()],
        ),
      ];
    },
  ),
  _Category(
    id: 'addons',
    title: 'Stremio addons',
    blurb: 'Install, order and switch addons that find streams.',
    icon: Icons.extension_rounded,
    tint: const Color(0xFFBF5AF2),
    status: (ref) {
      final on = ref.watch(addonsProvider).where((a) => a.enabled).length;
      return on == 0 ? null : '$on on';
    },
    build: (context, ref) => const [AddonsSection()],
  ),
  _Category(
    id: 'plugins',
    title: 'Plugins',
    blurb: 'Nuvio and VyseTV-style provider repositories for HTTP streams.',
    icon: Icons.hub_rounded,
    tint: const Color(0xFF32ADE6),
    status: (ref) {
      final n = ref.watch(pluginReposProvider).length;
      return n == 0 ? null : '$n repo${n == 1 ? '' : 's'}';
    },
    build: (context, ref) => const [
      SettingsGroup(
        title: 'Repositories',
        footer:
            'Plugins find direct streams on the web, so things play even when '
            'addons and TorBox find nothing.',
        children: [PluginsSection()],
      ),
    ],
  ),
  _Category(
    id: 'sync',
    title: 'Sync and presence',
    blurb: 'Simkl watch sync and Discord status.',
    icon: Icons.sync_rounded,
    tint: const Color(0xFF30D158),
    status: (ref) => ref.watch(simklProvider) != null ? 'Simkl on' : null,
    build: (context, ref) {
      final s = ref.watch(settingsProvider);
      final n = ref.read(settingsProvider.notifier);
      return [
        SettingsGroup(
          title: 'Simkl',
          children: [
            const SimklSection(),
            const SizedBox(height: Space.x4),
            KeyField(
              label: 'Simkl client ID',
              hint: 'An AUTH V2 app from simkl.com/settings/developer',
              value: s.simklClientId,
              onSave: n.setSimklClientId,
              helpUrl: 'https://simkl.com/settings/developer/',
              helpLabel: 'Create an app',
              obscure: false,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Discord',
          footer:
              'Shows the title, season and episode, poster and time left. '
              'Windows, macOS and Linux with the Discord app running.',
          padded: false,
          children: [
            SettingsSwitch(
              title: 'Show what I\'m watching on Discord',
              value: s.discordEnabled,
              onChanged: n.setDiscordEnabled,
            ),
            const SettingsDivider(),
            Padding(
              padding: const EdgeInsets.all(Space.x4),
              child: KeyField(
                label: 'Discord application ID',
                hint: 'Create an app named Cinevora at discord.com/developers',
                value: s.discordClientId,
                onSave: n.setDiscordClientId,
                helpUrl: 'https://discord.com/developers/applications',
                helpLabel: 'Developer portal',
                obscure: false,
              ),
            ),
          ],
        ),
      ];
    },
  ),
  _Category(
    id: 'profiles',
    title: 'Profiles',
    blurb: 'Who watches on this device, and switching between them.',
    icon: Icons.people_alt_rounded,
    tint: const Color(0xFFFF6482),
    status: (ref) => ref.watch(currentProfileProvider).name,
    build: (context, ref) => const [
      SettingsGroup(
        title: 'On this device',
        footer:
            'Each profile has its own Library, Continue watching, recent '
            'searches, Simkl account, trailer sound and languages. Addons, '
            'sources and the rest of Settings are shared.',
        padded: false,
        children: [ProfilesSection()],
      ),
    ],
  ),
  _Category(
    id: 'player',
    title: 'Player',
    blurb: 'Start speed, seeking, languages, chapters and skipping.',
    icon: Icons.play_circle_fill_rounded,
    tint: const Color(0xFFFF375F),
    status: (ref) => ref.watch(playerPrefsProvider).startup.label,
    build: (context, ref) {
      final p = ref.watch(playerPrefsProvider);
      final n = ref.read(playerPrefsProvider.notifier);
      String sub(String v) => switch (v) {
        subsOff => 'Off',
        subsForcedOnly => 'Forced only',
        _ => v,
      };
      return [
        SettingsGroup(
          title: 'Speed',
          footer:
              'Preloading opens the best instant source in the background '
              'while the Sources panel is open, so Play starts right away. '
              'It uses a little data even if you pick something else.',
          padded: false,
          children: [
            SettingsChoice<StartupMode>(
              title: 'Start and buffering',
              subtitle: p.startup.blurb,
              value: p.startup,
              options: StartupMode.values,
              labelOf: (m) => m.label,
              onChanged: n.setStartup,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Preload the best source',
              value: p.preload,
              onChanged: n.setPreload,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Hardware decoding',
              subtitle:
                  'Uses the GPU (D3D11 on Windows, MediaCodec on Android). '
                  'Turn off only if video shows glitches or green frames.',
              value: p.hardwareDecoding,
              onChanged: n.setHardwareDecoding,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Seeking',
          padded: false,
          children: [
            SettingsSwitch(
              title: 'Fast seeking',
              subtitle:
                  'Seek-bar jumps land on the nearest keyframe, much faster '
                  'on streams. 10-second skips stay exact.',
              value: p.fastSeek,
              onChanged: n.setFastSeek,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Thumbnails while seeking',
              subtitle: 'Shows a preview frame above the seek bar.',
              value: p.thumbnails,
              onChanged: n.setThumbnails,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Chapter marks on the seek bar',
              subtitle:
                  'Chapter names show while seeking, and the previous/next '
                  'chapter buttons (Shift+arrow keys) jump between them.',
              value: p.chapterMarks,
              onChanged: n.setChapterMarks,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Languages',
          footer:
              'Used whenever a stream has a matching track. If the file has '
              'no subtitles in your language, one from your subtitle addons '
              'is used instead.',
          padded: false,
          children: [
            SettingsChoice<String>(
              title: 'Audio',
              value: p.audioLanguage,
              options: ['', for (final l in trackLanguages) l.name],
              labelOf: (v) => v.isEmpty ? 'Original (file default)' : v,
              onChanged: n.setAudioLanguage,
            ),
            const SettingsDivider(),
            SettingsChoice<String>(
              title: 'Subtitles',
              value: p.subtitleLanguage,
              options: [
                subsForcedOnly,
                subsOff,
                for (final l in trackLanguages) l.name,
              ],
              labelOf: sub,
              onChanged: n.setSubtitleLanguage,
            ),
          ],
        ),
        const SubtitleStyleSection(),
        SettingsGroup(
          title: 'Skipping',
          footer:
              'Times come from the file\'s chapter markers first, then '
              'TheIntroDB and IntroDB. With post-credits protection, '
              'skipping credits lands on any scene after them instead of '
              'jumping past it, and movies TMDB marks as having a scene '
              'during or after the credits are never skipped to the end.',
          padded: false,
          children: [
            SettingsChoice<SkipMode>(
              title: 'Intros',
              value: p.skipIntro,
              options: SkipMode.values,
              labelOf: (m) => m.label,
              onChanged: n.setSkipIntro,
            ),
            const SettingsDivider(),
            SettingsChoice<SkipMode>(
              title: 'Recaps',
              value: p.skipRecap,
              options: SkipMode.values,
              labelOf: (m) => m.label,
              onChanged: n.setSkipRecap,
            ),
            const SettingsDivider(),
            SettingsChoice<SkipMode>(
              title: 'Credits and previews',
              value: p.skipCredits,
              options: SkipMode.values,
              labelOf: (m) => m.label,
              onChanged: n.setSkipCredits,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Protect post-credits scenes',
              value: p.protectPostCredits,
              onChanged: n.setProtectPostCredits,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Play the next episode automatically',
              subtitle:
                  'Counts down when the credits start, then plays the best '
                  'instant source for the next episode.',
              value: p.autoNext,
              onChanged: n.setAutoNext,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Look up intro and credits times online',
              subtitle: 'Asks TheIntroDB and IntroDB by IMDb/TMDB id.',
              value: p.onlineTimestamps,
              onChanged: n.setOnlineTimestamps,
            ),
          ],
        ),
      ];
    },
  ),
  _Category(
    id: 'playback',
    title: 'Trailers and look',
    blurb: 'Trailers, sound and motion.',
    icon: Icons.movie_filter_rounded,
    tint: const Color(0xFFFF9F0A),
    build: (context, ref) {
      final s = ref.watch(settingsProvider);
      final n = ref.read(settingsProvider.notifier);
      return [
        SettingsGroup(
          title: 'Trailers',
          padded: false,
          children: [
            SettingsSwitch(
              title: 'Autoplay trailers on Home',
              value: s.autoplayTrailers,
              onChanged: n.setAutoplayTrailers,
            ),
            const SettingsDivider(),
            SettingsSwitch(
              title: 'Play trailer sound by default',
              value: s.trailerSound,
              onChanged: n.setTrailerSound,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Motion',
          padded: false,
          children: [
            SettingsSwitch(
              title: 'Reduce background motion',
              subtitle: 'Stops the drifting aurora and pointer parallax',
              value: s.reduceMotion,
              onChanged: n.setReduceMotion,
            ),
          ],
        ),
      ];
    },
  ),
  _Category(
    id: 'updates',
    title: 'Updates',
    blurb: 'New builds from GitHub Releases.',
    icon: Icons.system_update_alt_rounded,
    tint: const Color(0xFF0A84FF),
    status: (ref) =>
        ref.watch(updaterProvider).info != null ? 'Available' : null,
    build: (context, ref) {
      final s = ref.watch(settingsProvider);
      final n = ref.read(settingsProvider.notifier);
      return [
        SettingsGroup(
          padded: false,
          children: [
            SettingsSwitch(
              title: 'Install updates automatically',
              subtitle:
                  'Checks GitHub Releases at launch, then downloads and '
                  'installs new versions.',
              value: s.autoUpdate,
              onChanged: n.setAutoUpdate,
            ),
            const SettingsDivider(),
            const Padding(
              padding: EdgeInsets.all(Space.x4),
              child: _UpdateRow(),
            ),
          ],
        ),
      ];
    },
  ),
  _Category(
    id: 'diagnostics',
    title: 'Diagnostics',
    blurb: 'A log of what sources, trailers and the player did.',
    icon: Icons.monitor_heart_rounded,
    tint: const Color(0xFF8E8E93),
    build: (context, ref) => const [
      SettingsGroup(children: [DiagnosticsSection()]),
    ],
  ),
];

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String _selected = _categories.first.id;

  void _open(_Category c) {
    if (context.isWide) {
      setState(() => _selected = c.id);
      return;
    }
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: Motion.page,
        reverseTransitionDuration: Motion.base,
        pageBuilder: (_, _, _) => _CategoryPage(category: c),
        transitionsBuilder: (_, a, _, child) {
          final t = CurvedAnimation(parent: a, curve: Motion.emphasized);
          return FadeTransition(
            opacity: t,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0.08, 0),
                end: Offset.zero,
              ).animate(t),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 28;
    final gutter = context.gutter;
    if (!context.isWide) {
      // Phones: a list of categories, each opening its own page.
      return ListView(
        padding: EdgeInsets.fromLTRB(gutter, top, gutter, 140),
        children: [
          const PageHeader(title: 'Settings'),
          const SizedBox(height: Space.x6),
          Glass(
            radius: Radii.lg,
            opacity: 0.05,
            blur: 20,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x1),
              child: Column(
                children: [
                  for (final (i, c) in _categories.indexed) ...[
                    if (i > 0) const SettingsDivider(indent: 62),
                    _CategoryRow(category: c, onTap: () => _open(c)),
                  ],
                ],
              ),
            ),
          ).animate().fadeIn(duration: Motion.slow).moveY(begin: 12, end: 0),
          const SizedBox(height: Space.x4),
          const _AboutLine(),
        ],
      );
    }

    // Wide: sidebar of categories, the selected page beside it.
    final current = _categories.firstWhere((c) => c.id == _selected);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, top, gutter, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: context.isExpandedNav ? 300 : 260,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PageHeader(title: 'Settings'),
                const SizedBox(height: Space.x6),
                Flexible(
                  child: Glass(
                    radius: Radii.xl,
                    opacity: 0.05,
                    blur: 24,
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(Space.x2),
                      children: [
                        for (final (i, c) in _categories.indexed)
                          _SidebarItem(
                                category: c,
                                selected: c.id == _selected,
                                onTap: () => _open(c),
                              )
                              .animate()
                              .fadeIn(delay: (30 * i).ms, duration: Motion.slow)
                              .moveX(
                                begin: -8,
                                end: 0,
                                curve: Motion.emphasized,
                              ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.x4),
                const _AboutLine(),
                const SizedBox(height: Space.x6),
              ],
            ),
          ),
          const SizedBox(width: Space.x10),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.slow,
              switchInCurve: Motion.emphasized,
              switchOutCurve: Motion.exit,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 0.02),
                    end: Offset.zero,
                  ).animate(a),
                  child: child,
                ),
              ),
              layoutBuilder: (cur, prev) => Stack(
                alignment: Alignment.topLeft,
                children: [...prev, ?cur],
              ),
              child: _CategoryBody(
                key: ValueKey(current.id),
                category: current,
                showHeader: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A category's groups in a scrolling column, capped at a readable width.
class _CategoryBody extends ConsumerWidget {
  const _CategoryBody({
    super.key,
    required this.category,
    this.showHeader = false,
  });
  final _Category category;
  final bool showHeader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = category.build(context, ref);
    return ListView(
      padding: EdgeInsets.only(top: showHeader ? Space.x2 : 0, bottom: 140),
      children: [
        if (showHeader) ...[
          Row(
            children: [
              SettingsIcon(
                icon: category.icon,
                tint: category.tint,
                size: 44,
                lit: true,
              ),
              const SizedBox(width: Space.x4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(category.title, style: AppText.title1),
                    const SizedBox(height: 2),
                    Text(category.blurb, style: AppText.subhead),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x8),
        ],
        for (final (i, g) in groups.indexed)
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: g
                  .animate()
                  .fadeIn(
                    delay: (60 * i).ms,
                    duration: Motion.slow,
                    curve: Motion.emphasized,
                  )
                  .moveY(begin: 10, end: 0, curve: Motion.emphasized),
            ),
          ),
      ],
    );
  }
}

/// Phone sub-page for one category.
class _CategoryPage extends StatelessWidget {
  const _CategoryPage({required this.category});
  final _Category category;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.gutter,
              top + 64,
              context.gutter,
              0,
            ),
            child: _CategoryBody(category: category, showHeader: true),
          ),
          Positioned(
            top: top + Space.x3,
            left: Space.x3,
            child: GlassButton(
              icon: Icons.arrow_back_rounded,
              label: 'Settings',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends ConsumerStatefulWidget {
  const _SidebarItem({
    required this.category,
    required this.selected,
    required this.onTap,
  });
  final _Category category;
  final bool selected;
  final VoidCallback onTap;

  @override
  ConsumerState<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends ConsumerState<_SidebarItem> {
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) {
    final c = widget.category;
    final sel = widget.selected;
    final status = c.status?.call(ref);
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Motion.base,
          curve: Motion.emphasized,
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.md),
            color: sel
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.white.withValues(alpha: _hot ? 0.05 : 0),
            boxShadow: [
              BoxShadow(
                color: c.tint.withValues(alpha: sel ? 0.22 : 0),
                blurRadius: 24,
                spreadRadius: -8,
              ),
            ],
          ),
          foregroundDecoration: sel
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.8,
                  ),
                )
              : null,
          child: Row(
            children: [
              SettingsIcon(icon: c.icon, tint: c.tint, size: 30, lit: sel),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Text(
                  c.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.callout.copyWith(
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                    color: sel ? AppColors.label : const Color(0xD9FFFFFF),
                  ),
                ),
              ),
              if (status != null && status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: Space.x2),
                  child: Text(
                    status,
                    style: AppText.footnote.copyWith(fontSize: 11),
                  ),
                ),
              AnimatedContainer(
                duration: Motion.base,
                curve: Motion.emphasized,
                margin: const EdgeInsets.only(left: Space.x2),
                width: 3,
                height: sel ? 18 : 0,
                decoration: BoxDecoration(
                  gradient: AppColors.accent,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.indigo.withValues(alpha: 0.8),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryRow extends ConsumerWidget {
  const _CategoryRow({required this.category, required this.onTap});
  final _Category category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = category.status?.call(ref);
    return SettingsTile(
      onTap: onTap,
      leading: SettingsIcon(icon: category.icon, tint: category.tint),
      title: category.title,
      subtitle: category.blurb,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status != null && status.isNotEmpty)
            Text(status, style: AppText.footnote),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textFaint),
        ],
      ),
    );
  }
}

class _AboutLine extends ConsumerWidget {
  const _AboutLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(updaterProvider).currentVersion;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x2),
      child: Text(
        'Cinevora ${v ?? ''} · keys stay on this device',
        style: AppText.footnote.copyWith(color: AppColors.textFaint),
      ),
    );
  }
}

class _UpdateRow extends ConsumerWidget {
  const _UpdateRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updaterProvider);
    final n = ref.read(updaterProvider.notifier);
    final info = u.info;
    final status = switch (u.phase) {
      UpdatePhase.checking => 'Checking…',
      UpdatePhase.upToDate => 'You have the latest version.',
      UpdatePhase.downloading => 'Downloading ${(u.progress * 100).round()}%',
      UpdatePhase.installing => 'Installing…',
      UpdatePhase.failed => 'Could not update: ${u.error ?? 'unknown error'}',
      UpdatePhase.idle =>
        info != null ? 'Build ${info.build} is available.' : '',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          GlassButton(
            icon: info != null && u.phase == UpdatePhase.idle
                ? Icons.download_rounded
                : Icons.refresh_rounded,
            label: info != null && u.phase == UpdatePhase.idle
                ? 'Install update'
                : 'Check for updates',
            onPressed:
                u.phase == UpdatePhase.checking ||
                    u.phase == UpdatePhase.downloading ||
                    u.phase == UpdatePhase.installing
                ? null
                : () => info != null && u.phase == UpdatePhase.idle
                      ? n.install(info)
                      : n.check(),
          ),
          Text(
            [?u.currentVersion, if (status.isNotEmpty) status].join('  ·  '),
            style: const TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
