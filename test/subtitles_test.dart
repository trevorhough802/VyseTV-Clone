import 'package:cinevora/core/profiles.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/core/theme.dart';
import 'package:cinevora/features/player/subtitle_style.dart';
import 'package:cinevora/features/player/subtitle_sync.dart';
import 'package:cinevora/features/settings/subtitle_style_section.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _show = MediaItem(id: 'tt1', type: MediaType.series, title: 'Show');

Duration _s(double s) => Duration(milliseconds: (s * 1000).round());

Future<ProviderContainer> _container([
  Map<String, Object> prefs = const {},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(
        await SharedPreferences.getInstance(),
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('SubtitleSync', () {
    test('subtitles that come too early are pushed back', () {
      final s = SubtitleSync()..lineAppeared(_s(10));
      expect(s.markShown(_s(10.6)), isFalse);
      expect(s.markSpoken(_s(12)), isTrue);
      // From when the line appeared, not from the slower tap.
      expect(s.offset, _s(2));
      expect(s.shownMarked || s.spokenMarked, isFalse);
    });

    test('subtitles that come too late are pulled forward', () {
      final s = SubtitleSync();
      expect(s.markSpoken(_s(10)), isFalse);
      s.lineAppeared(_s(11.5));
      expect(s.markShown(_s(12)), isTrue);
      expect(s.offset, _s(-1.5));
    });

    test('builds on the offset already in use', () {
      final s = SubtitleSync()..set(_s(3));
      s.markSpoken(_s(20));
      s.lineAppeared(_s(21));
      s.markShown(_s(21.2));
      expect(s.offset, _s(2));
    });

    test('uses the tap when the line start is unknown or long gone', () {
      final s = SubtitleSync()..lineAppeared(null);
      s.markShown(_s(30));
      s.markSpoken(_s(31));
      expect(s.offset, _s(1));

      final old = SubtitleSync()..lineAppeared(_s(5));
      old.markShown(_s(30));
      old.markSpoken(_s(31));
      expect(old.offset, _s(1));
    });

    test('a nudge cancels half-finished matching', () {
      final s = SubtitleSync()..markSpoken(_s(5));
      s.nudge(subtitleStep);
      expect(s.spokenMarked, isFalse);
      expect(s.markShown(_s(9)), isFalse);
      expect(s.offset, subtitleStep);
    });

    test('stays within the limit', () {
      final s = SubtitleSync()..set(const Duration(minutes: 9));
      expect(s.offset, subtitleMaxOffset);
      s.set(-const Duration(minutes: 9));
      expect(s.offset, -subtitleMaxOffset);
    });

    test('labels', () {
      expect(subtitleOffsetLabel(_s(1.2)), '+1.2 s');
      expect(subtitleOffsetLabel(_s(-0.3)), '−0.3 s');
      expect(subtitleOffsetLabel(Duration.zero), '0.0 s');
      expect(subtitleOffsetLabel(_s(-0.02)), '0.0 s');
    });
  });

  test('the offset is kept per episode and per profile', () async {
    final db = await databaseFactoryMemory.openDatabase('subtitle-offsets');
    const e1 = StreamRequest(item: _show, season: 1, episode: 1);
    const e2 = StreamRequest(item: _show, season: 1, episode: 2);
    final store = SubtitleOffsetStore(db);
    await store.save(e1, _s(-1.5));
    expect(await store.get(e1), _s(-1.5));
    expect(await store.get(e2), Duration.zero);
    expect(await SubtitleOffsetStore(db, 'kid').get(e1), Duration.zero);
    await store.save(e1, Duration.zero);
    expect(await store.get(e1), Duration.zero);
  });

  group('SubtitleStyle', () {
    test('is saved per profile', () async {
      final c = await _container();
      const big = SubtitleStyle(
        size: SubtitleSize.extraLarge,
        color: SubtitleColor.yellow,
        background: SubtitleBackground.none,
        position: SubtitlePosition.high,
        bold: false,
      );
      c.read(subtitleStyleProvider.notifier).set(big);
      c.invalidate(subtitleStyleProvider);
      expect(c.read(subtitleStyleProvider), big);

      final n = c.read(profilesProvider.notifier);
      final kid = n.add('Kid');
      n.select(kid.id);
      expect(c.read(subtitleStyleProvider), const SubtitleStyle());
    });

    test('unreadable values fall back to the defaults', () async {
      final c = await _container({'player.subStyle': 'nope'});
      expect(c.read(subtitleStyleProvider), const SubtitleStyle());
      expect(
        SubtitleStyle.fromJson({'size': 'huge', 'color': 'ice', 'bold': 3}),
        const SubtitleStyle(color: SubtitleColor.ice),
      );
    });

    test('text stays readable on phones', () {
      expect(subtitleScale(const Size(1920, 1080)), 1);
      expect(subtitleScale(const Size(390, 844)), 0.5);
    });
  });

  testWidgets('subtitles lift above the controls', (tester) async {
    Widget overlay(double bottom) => MaterialApp(
      home: SubtitleOverlay(
        lines: const ['Hello', ' '],
        style: const SubtitleStyle(),
        minBottom: bottom,
      ),
    );
    await tester.pumpWidget(overlay(0));
    final low = tester.getBottomLeft(find.text('Hello')).dy;
    await tester.pumpWidget(overlay(140));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('Hello')).dy, lessThan(low - 80));
  });

  testWidgets('timing panel works from a remote', (tester) async {
    final sync = SubtitleSync();
    final page = FocusNode();
    addTearDown(page.dispose);
    var closed = false;
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Focus(
            focusNode: page,
            autofocus: true,
            // The player page takes the arrow keys for seeking and volume.
            onKeyEvent: (_, e) => switch (e.logicalKey) {
              LogicalKeyboardKey.arrowLeft ||
              LogicalKeyboardKey.arrowRight ||
              LogicalKeyboardKey.arrowUp ||
              LogicalKeyboardKey.arrowDown when e is! KeyUpEvent => fail(
                'key reached the player',
              ),
              _ => KeyEventResult.ignored,
            },
            child: StatefulBuilder(
              builder: (_, set) {
                rebuild = set;
                return Center(
                  child: SizedBox(
                    width: 380,
                    child: SubtitleTimingPanel(
                      sync: sync,
                      onNudge: (d) => rebuild(() => sync.nudge(d)),
                      onSpoken: () => rebuild(() => sync.markSpoken(_s(4))),
                      onShown: () => rebuild(() => sync.markShown(_s(3))),
                      onReset: () => rebuild(() => sync.set(Duration.zero)),
                      onClose: () => closed = true,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('+0.1 s'), findsOneWidget);

    await tester.longPress(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.text('+1.1 s'), findsOneWidget);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('0.0 s'), findsOneWidget);
    expect(find.text('Reset'), findsNothing);

    // Every button can be reached and pressed with the arrow keys and OK.
    for (var i = 0; i < 12 && !sync.spokenMarked; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final f = FocusManager.instance.primaryFocus?.context;
      if (f != null &&
          find
              .descendant(
                of: find.byWidget(f.widget),
                matching: find.text('Line spoken'),
              )
              .evaluate()
              .isNotEmpty) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
    }
    expect(sync.spokenMarked, isTrue);
    await tester.tap(find.text('Line shown'));
    await tester.pumpAndSettle();
    expect(find.text('+1.0 s'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings change the preview', (tester) async {
    final c = await _container();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(
            body: SingleChildScrollView(child: SubtitleStyleSection()),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Text colour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yellow').last);
    await tester.pumpAndSettle();
    final caption = tester.widget<Text>(
      find.descendant(
        of: find.byType(SubtitleCaption),
        matching: find.byType(Text),
      ),
    );
    expect(caption.style!.color, SubtitleColor.yellow.color);
    expect(c.read(subtitleStyleProvider).color, SubtitleColor.yellow);
  });
}
