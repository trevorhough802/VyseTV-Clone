import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../features/details/details_page.dart';
import '../features/discover/discover_page.dart';
import '../features/home/home_page.dart';
import '../features/library/library_page.dart';
import '../features/library/list_page.dart';
import '../features/person/person_page.dart';
import '../features/player/player_page.dart';
import '../features/profiles/profile_picker_page.dart';
import '../features/search/search_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shell/app_shell.dart';
import '../metadata/models.dart';
import '../sources/models.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Fade + gentle zoom used for full-screen pages.
CustomTransitionPage<void> _zoomPage(GoRouterState s, Widget child) =>
    CustomTransitionPage(
      key: s.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 450),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      transitionsBuilder: (_, a, _, c) {
        final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween(begin: 1.04, end: 1.0).animate(curved),
            child: c,
          ),
        );
      },
    );

/// Cross-fade between tabs.
NoTransitionPage<void> _tab(GoRouterState s, Widget child) =>
    NoTransitionPage(key: s.pageKey, child: child);

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/home',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/home',
              pageBuilder: (_, s) => _tab(s, const HomePage()),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/discover',
              pageBuilder: (_, s) => _tab(s, const DiscoverPage()),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/search',
              pageBuilder: (_, s) => _tab(s, const SearchPage()),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/library',
              pageBuilder: (_, s) => _tab(s, const LibraryPage()),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              pageBuilder: (_, s) => _tab(s, const SettingsPage()),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/title/:type/:id',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (_, s) => _zoomPage(
        s,
        DetailsPage(
          type: MediaType.parse(s.pathParameters['type']!),
          id: s.pathParameters['id']!,
          preview: s.extra is MediaItem ? s.extra as MediaItem : null,
        ),
      ),
    ),
    GoRoute(
      path: '/play',
      parentNavigatorKey: rootNavigatorKey,
      redirect: (_, s) => s.extra is PlayableStream ? null : '/home',
      pageBuilder: (_, s) =>
          _zoomPage(s, PlayerPage(stream: s.extra! as PlayableStream)),
    ),
    GoRoute(
      path: '/profiles',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (_, s) => _zoomPage(
        s,
        ProfilePickerPage(
          launch: s.uri.queryParameters['launch'] == '1',
          manage: s.uri.queryParameters['manage'] == '1',
        ),
      ),
    ),
    GoRoute(
      path: '/list/:id',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (_, s) =>
          _zoomPage(s, ListPage(id: s.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/person/:id',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (_, s) =>
          _zoomPage(s, PersonPage(id: s.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/genre/:type/:name',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (_, s) => _zoomPage(
        s,
        GenrePage(
          type: MediaType.parse(s.pathParameters['type']!),
          name: s.pathParameters['name']!,
        ),
      ),
    ),
  ],
);
