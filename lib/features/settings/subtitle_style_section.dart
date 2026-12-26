import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../player/subtitle_style.dart';
import 'settings_widgets.dart';

/// Subtitle appearance with a live preview. Used in Settings → Player and
/// from the player's own Subtitles panel.
class SubtitleStyleSection extends ConsumerWidget {
  const SubtitleStyleSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(subtitleStyleProvider);
    final set = ref.read(subtitleStyleProvider.notifier).set;
    return SettingsGroup(
      title: 'Subtitle appearance',
      footer:
          'Applies to text subtitles, including styled ones, which are shown '
          'in this look instead of their own. Timing is adjusted while '
          'watching, from the Subtitles button in the player.',
      padded: false,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.x3,
            Space.x2,
            Space.x3,
            Space.x2,
          ),
          child: _Preview(style: s),
        ),
        SettingsChoice<SubtitleSize>(
          title: 'Text size',
          value: s.size,
          options: SubtitleSize.values,
          labelOf: (v) => v.label,
          onChanged: (v) => set(s.copyWith(size: v)),
        ),
        const SettingsDivider(),
        SettingsChoice<SubtitleColor>(
          title: 'Text colour',
          value: s.color,
          options: SubtitleColor.values,
          labelOf: (v) => v.label,
          onChanged: (v) => set(s.copyWith(color: v)),
        ),
        const SettingsDivider(),
        SettingsChoice<SubtitleBackground>(
          title: 'Background',
          value: s.background,
          options: SubtitleBackground.values,
          labelOf: (v) => v.label,
          onChanged: (v) => set(s.copyWith(background: v)),
        ),
        const SettingsDivider(),
        SettingsChoice<SubtitlePosition>(
          title: 'Position',
          value: s.position,
          options: SubtitlePosition.values,
          labelOf: (v) => v.label,
          onChanged: (v) => set(s.copyWith(position: v)),
        ),
        const SettingsDivider(),
        SettingsSwitch(
          title: 'Bold text',
          value: s.bold,
          onChanged: (v) => set(s.copyWith(bold: v)),
        ),
      ],
    );
  }
}

/// A dusk scene, light at the horizon and dark at the bottom, so a style
/// can be judged against both.
class _Preview extends StatelessWidget {
  const _Preview({required this.style});
  final SubtitleStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Subtitle preview',
    child: ClipRSuperellipse(
      borderRadius: BorderRadius.circular(Radii.md),
      child: SizedBox(
        height: 190,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF27305E),
                    Color(0xFF8A6FB0),
                    Color(0xFFF3C6A5),
                    Color(0xFF3A3350),
                    Color(0xFF14121F),
                  ],
                  stops: [0, 0.35, 0.6, 0.72, 1],
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.45, 0.15),
                  radius: 0.7,
                  colors: [Color(0x99FFF1DC), Color(0x00FFF1DC)],
                ),
              ),
            ),
            SubtitleOverlay(
              lines: const ['This is how your', 'subtitles will look.'],
              style: style,
            ),
          ],
        ),
      ),
    ),
  );
}
