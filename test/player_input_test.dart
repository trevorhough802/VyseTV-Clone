import 'package:cinevora/features/player/player_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('VolumeMemory', () {
    test('unmute restores the level before muting, not 100', () {
      final v = VolumeMemory();
      expect(v.toggleMute(40), 0);
      expect(v.toggleMute(0), 40);
    });

    test('steps clamp to 0..100 and remember the last audible level', () {
      final v = VolumeMemory();
      expect(v.step(95, 10), 100);
      expect(v.step(5, -10), 0);
      expect(v.step(60, -10), 50);
      expect(v.toggleMute(0), 50);
    });

    test('slider changes are tracked for unmute', () {
      final v = VolumeMemory()..noteChanged(25);
      expect(v.toggleMute(0), 25);
      v.noteChanged(0); // muting via the slider keeps the old level
      expect(v.level, 25);
    });

    test('saves and restores the level between titles', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      expect(VolumeMemory.fromPrefs(p).level, 100);
      final v = VolumeMemory()..noteChanged(35);
      v.toggleMute(35); // a muted exit still saves the audible level
      await v.save(p);
      expect(VolumeMemory.fromPrefs(p).level, 35);
    });

    test('ignores out of range saved values', () {
      expect(VolumeMemory(initial: 0).level, 100);
      expect(VolumeMemory(initial: 250).level, 100);
    });

    test('labels', () {
      expect(volumeLabel(0), 'Muted');
      expect(volumeLabel(62.4), 'Volume 62%');
    });
  });

  group('SeekAccumulator', () {
    late DateTime now;
    late SeekAccumulator seeks;
    const dur = Duration(minutes: 40);

    setUp(() {
      now = DateTime(2026);
      seeks = SeekAccumulator(clock: () => now);
    });

    test('quick presses add up even though position has not moved', () {
      const pos = Duration(minutes: 5);
      expect(seeks.next(pos, 10, dur), const Duration(minutes: 5, seconds: 10));
      now = now.add(const Duration(milliseconds: 200));
      expect(seeks.next(pos, 10, dur), const Duration(minutes: 5, seconds: 20));
      now = now.add(const Duration(milliseconds: 200));
      expect(seeks.next(pos, 10, dur), const Duration(minutes: 5, seconds: 30));
      expect(seeks.total, 30);
    });

    test('a pause starts a new run from the real position', () {
      seeks.next(Duration.zero, 10, dur);
      now = now.add(const Duration(seconds: 2));
      expect(
        seeks.next(const Duration(seconds: 12), 10, dur),
        const Duration(seconds: 22),
      );
      expect(seeks.total, 10);
    });

    test('changing direction starts a new run', () {
      const pos = Duration(minutes: 1);
      seeks.next(pos, 10, dur);
      now = now.add(const Duration(milliseconds: 100));
      expect(seeks.next(pos, -10, dur), const Duration(seconds: 50));
      expect(seeks.total, -10);
    });

    test('clamps to the start and the end', () {
      expect(seeks.next(const Duration(seconds: 4), -10, dur), Duration.zero);
      now = now.add(const Duration(seconds: 5));
      expect(seeks.next(dur - const Duration(seconds: 3), 10, dur), dur);
    });

    test('reset forgets the run', () {
      seeks.next(Duration.zero, 10, dur);
      seeks.reset();
      expect(seeks.next(Duration.zero, 10, dur), const Duration(seconds: 10));
    });
  });
}
