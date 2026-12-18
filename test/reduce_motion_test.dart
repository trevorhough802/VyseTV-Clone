import 'package:cinevora/app.dart';
import 'package:cinevora/core/theme.dart';
import 'package:cinevora/widgets/effects.dart';
import 'package:cinevora/widgets/player_controls.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

Widget _host(Widget child, {bool setting = false, bool os = false}) =>
    MediaQuery(
      data: MediaQueryData(disableAnimations: os),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ReduceMotionScope(enabled: setting, child: child),
      ),
    );

void main() {
  group('ReduceMotionScope', () {
    for (final (setting, os, expected) in [
      (false, false, false),
      (true, false, true),
      (false, true, true),
      (true, true, true),
    ]) {
      testWidgets('setting=$setting os=$os -> $expected', (tester) async {
        late bool seen;
        await tester.pumpWidget(
          _host(
            Builder(
              builder: (c) {
                seen = c.reduceMotion;
                return const SizedBox();
              },
            ),
            setting: setting,
            os: os,
          ),
        );
        expect(seen, expected);
      });
    }
  });

  testWidgets('AmbientBackground stops drifting when motion is reduced', (
    tester,
  ) async {
    var reduce = false;
    late StateSetter set;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (c, s) {
          set = s;
          return _host(const AmbientBackground(), setting: reduce);
        },
      ),
    );
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    set(() => reduce = true);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);

    // And picks up again when the setting is switched back off.
    set(() => reduce = false);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('PulseDot holds still and Skeleton has no sheen when reduced', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const Column(children: [PulseDot(), Skeleton(width: 40, height: 10)]),
        os: true,
      ),
    );
    expect(find.byType(Animate), findsNothing);
    expect(tester.widget<Shimmer>(find.byType(Shimmer)).enabled, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('PulseDot still breathes normally', (tester) async {
    await tester.pumpWidget(_host(const PulseDot()));
    expect(find.byType(Animate), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  test('MuteToggle restores the volume it muted from', () {
    final m = MuteToggle();
    expect(m.next(35), 0);
    expect(m.next(0), 35);
    expect(m.next(80), 0);
    expect(m.next(0), 80);
  });

  test('MuteToggle unmutes to full volume when it never muted', () {
    expect(MuteToggle().next(0), 100);
  });
}
