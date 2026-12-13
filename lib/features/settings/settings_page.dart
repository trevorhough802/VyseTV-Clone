import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/tmdb_client.dart';
import '../../sources/torbox.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../core/updater.dart';
import 'addons_section.dart';
import 'diagnostics_section.dart';
import 'plugins_section.dart';
import 'torznab_section.dart';
import 'simkl_section.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    final sections = <Widget>[
      _Section(
        title: 'Metadata',
        icon: Icons.auto_awesome_rounded,
        children: [
          _KeyField(
            label: 'TMDB API key or read access token',
            hint: 'Leave empty to use Cinemeta (no key needed)',
            value: s.tmdbKey,
            onSave: n.setTmdbKey,
            validate: (v) => TmdbClient(v).validate(),
            helpUrl: 'https://www.themoviedb.org/settings/api',
          ),
          const SizedBox(height: 8),
          Text(
            s.hasTmdb
                ? 'Using TMDB for posters, cast, logos and episodes.'
                : 'Using Cinemeta. A free TMDB key adds cast photos, person '
                      'pages, title logos and richer episode data.',
            style: const TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
        ],
      ),
      _Section(
        title: 'Sources',
        icon: Icons.bolt_rounded,
        children: [
          _KeyField(
            label: 'TorBox API key',
            hint: 'From torbox.app → Settings → API',
            value: s.torboxKey,
            onSave: n.setTorboxKey,
            validate: (v) => TorboxClient(v).validate(),
            helpUrl: 'https://torbox.app/settings',
          ),
          const SizedBox(height: 8),
          const Text(
            'TorBox turns torrent results from your addons and plugins into '
            'instant streams, and marks which ones are cached. It needs at '
            'least one addon or plugin that returns torrents.',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
        ],
      ),
      _Section(
        title: 'Simkl',
        icon: Icons.sync_rounded,
        children: [
          const SimklSection(),
          const SizedBox(height: Space.x4),
          _KeyField(
            label: 'Simkl client ID',
            hint: 'An AUTH V2 app from simkl.com/settings/developer',
            value: s.simklClientId,
            onSave: n.setSimklClientId,
            helpUrl: 'https://simkl.com/settings/developer/',
            obscure: false,
          ),
        ],
      ),
      _Section(
        title: 'Discord',
        icon: Icons.discord,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show what I\'m watching on Discord'),
            subtitle: const Text(
              'Title, season and episode, poster and time left. '
              'Windows, macOS and Linux with the Discord app running.',
            ),
            value: s.discordEnabled,
            onChanged: n.setDiscordEnabled,
          ),
          const SizedBox(height: 8),
          _KeyField(
            label: 'Discord application ID',
            hint: 'Create an app named Cinevora at discord.com/developers',
            value: s.discordClientId,
            onSave: n.setDiscordClientId,
            helpUrl: 'https://discord.com/developers/applications',
            obscure: false,
          ),
        ],
      ),
      const _Section(
        title: 'Torrent indexers',
        icon: Icons.travel_explore_rounded,
        children: [TorznabSection()],
      ),
      const _Section(
        title: 'Plugin repositories',
        icon: Icons.hub_rounded,
        children: [
          Text(
            'Plugins are the HTTP sources: they find direct streams on the '
            'web, so things play even when addons and TorBox find nothing. '
            'Paste a Nuvio or VyseTV-style plugin repository URL here.',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
          SizedBox(height: Space.x4),
          PluginsSection(),
        ],
      ),
      const _Section(
        title: 'Stremio addons',
        icon: Icons.extension_rounded,
        children: [AddonsSection()],
      ),
      _Section(
        title: 'Updates',
        icon: Icons.system_update_alt_rounded,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Install updates automatically'),
            subtitle: const Text(
              'Checks GitHub Releases at launch, then downloads and installs '
              'new versions.',
            ),
            value: s.autoUpdate,
            onChanged: n.setAutoUpdate,
          ),
          const _UpdateRow(),
        ],
      ),
      _Section(
        title: 'Playback and effects',
        icon: Icons.movie_filter_rounded,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Autoplay trailers on Home'),
            value: s.autoplayTrailers,
            onChanged: n.setAutoplayTrailers,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Play trailer sound by default'),
            value: s.trailerSound,
            onChanged: n.setTrailerSound,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reduce background motion'),
            subtitle: const Text('Stops the animated ambient background'),
            value: s.reduceMotion,
            onChanged: n.setReduceMotion,
          ),
        ],
      ),
      const _Section(
        title: 'Diagnostics',
        icon: Icons.monitor_heart_rounded,
        children: [DiagnosticsSection()],
      ),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(
        context.gutter,
        MediaQuery.paddingOf(context).top + 28,
        context.gutter,
        120,
      ),
      children: [
        const PageHeader(title: 'Settings'),
        const SizedBox(height: Space.x8),
        for (final (i, w) in sections.indexed)
          w
              .animate()
              .fadeIn(
                delay: (50 * i).ms,
                duration: Motion.slow,
                curve: Motion.emphasized,
              )
              .moveY(begin: 12, end: 0, curve: Motion.emphasized),
        const SizedBox(height: 12),
        const Center(
          child: Text(
            'Cinevora 1.0.0 · keys are stored only on this device',
            style: TextStyle(color: AppColors.textDim, fontSize: 12),
          ),
        ),
      ],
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

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  static const _tints = {
    'Metadata': Color(0xFF5E5CE6),
    'Sources': Color(0xFFFF9F0A),
    'Discord': Color(0xFF5865F2),
    'Simkl': Color(0xFF0A84FF),
    'Updates': Color(0xFF30D158),
    'Plugin repositories': Color(0xFF64D2FF),
    'Stremio addons': Color(0xFFBF5AF2),
    'Playback and effects': Color(0xFFFF375F),
    'Torrent indexers': Color(0xFFFFD60A),
    'Diagnostics': Color(0xFF8E8E93),
  };

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x8),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: Space.x1, bottom: Space.x3),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: ShapeDecoration(
                    color: _tints[title] ?? AppColors.violet,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  child: Icon(icon, size: 16, color: Colors.white),
                ),
                const SizedBox(width: Space.x3),
                Flexible(child: Text(title, style: AppText.title3)),
              ],
            ),
          ),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: AppColors.surface.withValues(alpha: 0.85),
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(Radii.lg),
                side: const BorderSide(color: AppColors.hairline, width: 0.8),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.all(Space.x5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: children,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Obscured key input with save, optional validation and a help link.
class _KeyField extends StatefulWidget {
  const _KeyField({
    required this.label,
    required this.hint,
    required this.value,
    required this.onSave,
    this.validate,
    this.helpUrl,
    this.obscure = true,
  });

  final String label;
  final String hint;
  final String value;
  final ValueChanged<String> onSave;
  final Future<bool> Function(String)? validate;
  final String? helpUrl;
  final bool obscure;

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  late final _c = TextEditingController(text: widget.value);
  late bool _obscure = widget.obscure;
  bool _busy = false;
  bool? _ok;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = _c.text.trim();
    if (v.isNotEmpty && widget.validate != null) {
      setState(() => _busy = true);
      final ok = await widget.validate!(v);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ok = ok;
      });
      if (!ok) return;
    }
    widget.onSave(v);
    if (mounted) {
      setState(() => _ok = v.isEmpty ? null : true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(v.isEmpty ? 'Key cleared' : 'Key saved')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _c,
          obscureText: _obscure,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            errorText: _ok == false ? 'That key did not work' : null,
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_ok == true)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.green,
                  ).animate().scale(curve: Motion.emphasized),
                IconButton(
                  tooltip: _obscure ? 'Show' : 'Hide',
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_rounded),
              label: const Text('Save'),
            ),
            if (widget.helpUrl != null)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(widget.helpUrl!)),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Get a key'),
              ),
          ],
        ),
      ],
    );
  }
}
