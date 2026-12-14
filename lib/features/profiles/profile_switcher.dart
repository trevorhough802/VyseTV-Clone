import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/theme.dart';
import '../../sync/simkl.dart';
import '../../widgets/effects.dart';
import 'profile_avatar.dart';

/// Opens the profile switcher: a glass popover under the toolbar chip on
/// wide screens, a bottom sheet on phones.
Future<void> showProfileSwitcher(BuildContext context) {
  if (context.isWide) {
    final top = MediaQuery.paddingOf(context).top + 72;
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close profiles',
      barrierColor: Colors.black.withValues(alpha: 0.25),
      transitionDuration: Motion.base,
      pageBuilder: (_, _, _) => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: EdgeInsets.only(top: top - 8, right: context.gutter - 4),
            child: const SizedBox(width: 300, child: ProfileSwitcherPanel()),
          ),
        ),
      ),
      transitionBuilder: (_, a, _, child) {
        final c = CurvedAnimation(parent: a, curve: Motion.emphasized);
        return FadeTransition(
          opacity: c,
          child: ScaleTransition(
            alignment: Alignment.topRight,
            scale: Tween(begin: 0.94, end: 1.0).animate(c),
            child: child,
          ),
        );
      },
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const SafeArea(
      minimum: EdgeInsets.all(Space.x3),
      child: ProfileSwitcherPanel(),
    ),
  );
}

class ProfileSwitcherPanel extends ConsumerWidget {
  const ProfileSwitcherPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(profilesProvider);
    final current = s.current;
    final simkl = ref.watch(simklProvider);
    final nav = Navigator.of(context);
    final router = GoRouter.of(context);

    void pick(Profile p) {
      nav.pop();
      if (p.locked) {
        // Locked profiles go through the PIN pad.
        ref.read(profileGateProvider.notifier).open();
      } else {
        ref.read(profilesProvider.notifier).select(p.id);
      }
    }

    return Glass(
      radius: Radii.xl,
      opacity: 0.1,
      glow: current.colors.first,
      padding: const EdgeInsets.symmetric(vertical: Space.x3),
      child: FocusTraversalGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x4,
                Space.x2,
                Space.x4,
                Space.x3,
              ),
              child: Row(
                children: [
                  ProfileAvatar(profile: current, size: 48, lit: true),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.name,
                          style: AppText.title3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          simkl == null
                              ? 'Not synced'
                              : 'Synced with Simkl as ${simkl.user ?? 'you'}',
                          style: AppText.footnote,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            for (final p in s.profiles)
              if (p.id != current.id)
                ListTile(
                  leading: ProfileAvatar(profile: p, size: 34),
                  title: Text(p.name, style: AppText.callout),
                  trailing: p.locked
                      ? const Icon(
                          Icons.lock_rounded,
                          size: 16,
                          color: AppColors.textDim,
                        )
                      : null,
                  onTap: () => pick(p),
                ),
            if (s.multiple)
              ListTile(
                leading: const Icon(Icons.people_alt_outlined),
                title: const Text("Who's watching?"),
                onTap: () {
                  nav.pop();
                  ref.read(profileGateProvider.notifier).open();
                },
              ),
            ListTile(
              leading: const Icon(Icons.manage_accounts_outlined),
              title: Text(s.multiple ? 'Manage profiles' : 'Add a profile'),
              onTap: () {
                nav.pop();
                router.push('/profiles');
              },
            ),
          ],
        ),
      ),
    );
  }
}
