import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../sources/source_prefs.dart';
import '../../widgets/controls.dart';
import 'settings_widgets.dart';

/// Settings → Streaming → Source preferences: rules that hide and rank
/// sources everywhere (picker, preload and Up next autoplay).
class SourcePrefsSection extends ConsumerWidget {
  const SourcePrefsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(sourcePrefsProvider);
    final n = ref.read(sourcePrefsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.x4,
            Space.x3,
            Space.x4,
            Space.x2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Preferred quality', style: AppText.body),
              const SizedBox(height: Space.x2),
              Wrap(
                spacing: Space.x2,
                runSpacing: Space.x2,
                children: [
                  for (final q in PreferredQuality.values)
                    Semantics(
                      selected: p.quality == q,
                      button: true,
                      child: Pill(
                        label: q.label,
                        dense: true,
                        selected: p.quality == q,
                        onTap: () => n.setQuality(q),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SettingsDivider(),
        SettingsChoice<int>(
          title: 'Largest file',
          subtitle: isHandheld
              ? 'On this device. Bigger files are hidden.'
              : 'Bigger files are hidden. Phones keep their own limit.',
          value: sourceSizeCaps.contains(p.maxSizeGb) ? p.maxSizeGb : 0,
          options: sourceSizeCaps,
          labelOf: (v) => v == 0 ? 'No limit' : '$v GB',
          onChanged: n.setMaxSizeGb,
        ),
        const SettingsDivider(),
        SettingsSwitch(
          title: 'Hide CAM and telesync',
          value: p.hideCam,
          onChanged: n.setHideCam,
        ),
        const SettingsDivider(),
        SettingsSwitch(
          title: 'Hide unknown quality',
          subtitle: 'Sources whose name gives no resolution.',
          value: p.hideUnknown,
          onChanged: n.setHideUnknown,
        ),
        const SettingsDivider(),
        SettingsChoice<String>(
          title: 'Preferred audio language',
          subtitle: 'Ranks releases in this language (or multi-audio) first.',
          value: p.audioLanguage,
          options: ['', for (final l in sourceLanguages) l.name],
          labelOf: (v) => v.isEmpty ? 'Any' : v,
          onChanged: n.setAudioLanguage,
        ),
        const SettingsDivider(),
        SettingsSwitch(
          title: 'Prefer HDR and Dolby Vision',
          value: p.preferHdr,
          onChanged: n.setPreferHdr,
        ),
        const SettingsDivider(),
        const _ExcludedWords(),
      ],
    );
  }
}

class _ExcludedWords extends ConsumerStatefulWidget {
  const _ExcludedWords();

  @override
  ConsumerState<_ExcludedWords> createState() => _ExcludedWordsState();
}

class _ExcludedWordsState extends ConsumerState<_ExcludedWords> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    if (ref.read(sourcePrefsProvider.notifier).addExcluded(_controller.text)) {
      _controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = ref.watch(sourcePrefsProvider.select((p) => p.excluded));
    final n = ref.read(sourcePrefsProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x3,
        Space.x4,
        Space.x3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Excluded words', style: AppText.body),
          const SizedBox(height: Space.x1),
          const Text(
            'Hides sources whose name contains one, like "HC" or "dubbed".',
            style: AppText.footnote,
          ),
          const SizedBox(height: Space.x2),
          if (words.isNotEmpty) ...[
            Wrap(
              spacing: Space.x2,
              runSpacing: Space.x2,
              children: [
                for (final w in words)
                  InputChip(
                    label: Text(w),
                    visualDensity: VisualDensity.compact,
                    onDeleted: () => n.removeExcluded(w),
                    deleteButtonTooltipMessage: 'Remove $w',
                  ),
              ],
            ),
            const SizedBox(height: Space.x2),
          ],
          TextField(
            controller: _controller,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Add a word',
              suffixIcon: IconButton(
                tooltip: 'Add word',
                icon: const Icon(Icons.add_rounded),
                onPressed: _add,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
