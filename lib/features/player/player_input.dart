import 'package:shared_preferences/shared_preferences.dart';

/// Remembers the volume across mute toggles and between titles, so
/// unmuting goes back to the level the viewer chose instead of 100%.
class VolumeMemory {
  VolumeMemory({double initial = 100}) : _restore = _valid(initial);

  static const prefsKey = 'player.volume';

  /// The last level saved with [save], or 100 for a new install.
  factory VolumeMemory.fromPrefs(SharedPreferences p) =>
      VolumeMemory(initial: p.getDouble(prefsKey) ?? 100);

  double _restore;

  /// The level to go back to when unmuting; never 0.
  double get level => _restore;

  static double _valid(double v) => v > 0 && v <= 100 ? v : 100;

  /// The volume after pressing mute at [current].
  double toggleMute(double current) {
    if (current > 0) {
      _restore = _valid(current);
      return 0;
    }
    return _restore;
  }

  /// The volume after a step of [delta] from [current], kept in 0..100.
  double step(double current, double delta) {
    final v = (current + delta).clamp(0, 100).toDouble();
    noteChanged(v);
    return v;
  }

  /// Tracks levels set elsewhere (the slider), so mute restores them.
  void noteChanged(double v) {
    if (v > 0) _restore = _valid(v);
  }

  /// Saves the last audible level. A muted exit doesn't start the next
  /// title silent.
  Future<void> save(SharedPreferences p) => p.setDouble(prefsKey, _restore);
}

/// Toast text for a volume change.
String volumeLabel(double v) => v <= 0 ? 'Muted' : 'Volume ${v.round()}%';

/// Makes quick repeated seek presses add up. The player's position only
/// moves once a seek lands, so three fast presses of → used to seek from
/// the same spot three times and only skip 10 seconds; now they skip 30.
class SeekAccumulator {
  SeekAccumulator({
    this.window = const Duration(milliseconds: 900),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Presses closer together than this chain onto the previous target.
  final Duration window;
  final DateTime Function() _clock;

  Duration? _target;
  DateTime? _at;
  int _total = 0;

  /// Seconds jumped by the current run of presses (signed).
  int get total => _total;

  /// The seek target for a press of [seconds] at [position], clamped to
  /// 0..[duration] when the duration is known.
  Duration next(Duration position, int seconds, Duration duration) {
    final now = _clock();
    final chained =
        _target != null &&
        _at != null &&
        now.difference(_at!) < window &&
        seconds.sign == _total.sign;
    final base = chained ? _target! : position;
    _total = chained ? _total + seconds : seconds;
    var t = base + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (duration > Duration.zero && t > duration) t = duration;
    _target = t;
    _at = now;
    return t;
  }

  /// Forgets the run, e.g. after a seek from the seek bar.
  void reset() {
    _target = null;
    _at = null;
    _total = 0;
  }
}
