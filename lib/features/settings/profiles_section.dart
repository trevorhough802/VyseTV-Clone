import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/theme.dart';
import '../profiles/profile_picker_page.dart';
import 'settings_widgets.dart';

/// Settings → Profiles: every profile on this device, with a tap to switch
/// (asking for a PIN where one is set) and a way into Manage profiles.
class ProfilesSection extends ConsumerWidget {
  const ProfilesSection({super.key});

  Future<void> _switch(BuildContext context, WidgetRef ref, Profile p) async {
    if (!await confirmProfilePin(context, p)) return;
    ref.read(profilesProvider.notifier).select(p.id);
    ref.read(profileChosenProvider.notifier).set();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(profilesProvider);
    final rows = <Widget>[];
    for (final (i, p) in state.profiles.indexed) {
      final current = p.id == state.currentId;
      if (i > 0) rows.add(const SettingsDivider(indent: 64));
      rows.add(
        Semantics(
          key: ValueKey('settings-profile-${p.id}'),
          selected: current,
          button: !current,
          label: current ? '${p.name}, watching now' : 'Switch to ${p.name}',
          excludeSemantics: true,
          child: SettingsTile(
            leading: ProfileAvatar(
              profile: p,
              size: 36,
              glow: current ? 0.6 : 0,
            ),
            title: p.name,
            subtitle: current
                ? 'Watching now'
                : p.locked
                ? 'Locked with a PIN'
                : null,
            trailing: current
                ? const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.ice,
                    size: 20,
                  )
                : Icon(
                    p.locked ? Icons.lock_rounded : Icons.swap_horiz_rounded,
                    color: AppColors.textFaint,
                    size: 18,
                  ),
            onTap: current ? null : () => _switch(context, ref, p),
          ),
        ),
      );
    }
    rows
      ..add(const SettingsDivider())
      ..add(
        SettingsTile(
          leading: const SettingsIcon(
            icon: Icons.edit_rounded,
            tint: Color(0xFF8E8E93),
          ),
          title: 'Manage profiles',
          subtitle: state.profiles.length < ProfilesNotifier.maxProfiles
              ? 'Add, rename, recolour, set a PIN or delete'
              : 'Rename, recolour, set a PIN or delete',
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textFaint,
          ),
          onTap: () => context.push('/profiles?manage=1'),
        ),
      );
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}
