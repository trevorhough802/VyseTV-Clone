import 'dart:async';

import 'package:flutter/foundation.dart';

enum DiagLevel { info, warn, error }

class DiagEntry {
  DiagEntry(this.area, this.message, this.level) : time = DateTime.now();
  final DateTime time;

  /// Where it happened: Sources, Player, Trailers, TorBox, Indexers…
  final String area;
  final String message;
  final DiagLevel level;

  String format() {
    final t = time.toIso8601String().substring(11, 23);
    final l = switch (level) {
      DiagLevel.info => ' ',
      DiagLevel.warn => '!',
      DiagLevel.error => 'x',
    };
    return '$t $l [$area] $message';
  }
}

/// In-app log of what the app tried and how long it took, shown under
/// Settings → Diagnostics so problems on a real device can be read and
/// copied without a debugger. Keeps the most recent [capacity] entries.
class Diagnostics extends ChangeNotifier {
  Diagnostics({this.capacity = 600});
  final int capacity;
  final _entries = <DiagEntry>[];

  /// Shared instance, for code that has no Riverpod ref (isolates excluded).
  static final instance = Diagnostics();

  List<DiagEntry> get entries => List.unmodifiable(_entries);

  void log(String area, String message, [DiagLevel level = DiagLevel.info]) {
    final e = DiagEntry(area, message, level);
    _entries.add(e);
    if (_entries.length > capacity) {
      _entries.removeRange(0, _entries.length - capacity);
    }
    debugPrint(e.format());
    _schedule();
  }

  bool _pending = false;

  // Logging can happen mid-build; tell listeners afterwards, once per batch.
  void _schedule() {
    if (_pending) return;
    _pending = true;
    scheduleMicrotask(() {
      _pending = false;
      notifyListeners();
    });
  }

  void warn(String area, String message) => log(area, message, DiagLevel.warn);
  void error(String area, String message) =>
      log(area, message, DiagLevel.error);

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  String export() => _entries.map((e) => e.format()).join('\n');
}

/// Shorthand.
Diagnostics get diag => Diagnostics.instance;

/// Milliseconds since [start], formatted.
String elapsed(Stopwatch sw) {
  final ms = sw.elapsedMilliseconds;
  return ms < 1000 ? '${ms}ms' : '${(ms / 1000).toStringAsFixed(1)}s';
}
