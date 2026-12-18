import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Minimal Discord Rich Presence client over Discord's local IPC
/// (named pipe on Windows, Unix socket on macOS/Linux). Desktop only:
/// Discord offers no presence API for Android or iOS apps.
class DiscordIpc {
  DiscordIpc(this.clientId, {this.searchDirs});

  final String clientId;

  /// Overrides where the Unix socket is looked for (tests).
  final List<String>? searchDirs;
  _Transport? _t;
  bool _connecting = false;
  int _nonce = 0;

  /// Every command runs through this chain, one at a time: the Windows pipe
  /// allows a single pending read or write, and the socket transport reads
  /// replies through one iterator, so overlapping commands used to fail and
  /// drop the connection (or the "stopped watching" clear) on the floor.
  Future<void> _tail = Future.value();

  /// Bumped by every [setActivity]; a queued update that a newer one has
  /// superseded is skipped instead of being sent late.
  int _generation = 0;

  static bool get supported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  bool get connected => _t != null;

  /// Connects and performs the handshake. Returns false when Discord isn't
  /// running; callers simply try again on the next update.
  Future<bool> connect() async {
    if (_t != null) return true;
    if (_connecting || !supported || clientId.isEmpty) return false;
    _connecting = true;
    try {
      for (var i = 0; i < 10; i++) {
        final t = await _Transport.open(i, searchDirs);
        if (t == null) continue;
        t.onClosed = () {
          if (identical(_t, t)) _t = null;
        };
        await t.send(0, {'v': 1, 'client_id': clientId});
        final ready = await t.next().timeout(const Duration(seconds: 5));
        if (ready.op == 1 && ready.data['evt'] == 'READY') {
          _t = t;
          return true;
        }
        await t.close();
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      _connecting = false;
    }
  }

  /// Sets (or with null, clears) the activity. Calls are queued and
  /// coalesced: only the newest pending activity is sent.
  Future<void> setActivity(Map<String, dynamic>? activity) {
    final generation = ++_generation;
    return _enqueue(() async {
      if (generation != _generation) return;
      await _sendActivity(activity);
    });
  }

  Future<void> _sendActivity(Map<String, dynamic>? activity) async {
    if (!await connect()) return;
    try {
      await _t!.request(1, {
        'cmd': 'SET_ACTIVITY',
        'args': {'pid': pid, 'activity': activity},
        'nonce': '${DateTime.now().microsecondsSinceEpoch}-${_nonce++}',
      });
    } catch (_) {
      await _t?.close();
      _t = null;
    }
  }

  /// Closes the connection once any queued update (such as the final
  /// clear) has gone out.
  Future<void> close() => _enqueue(() async {
    await _t?.close();
    _t = null;
  });

  Future<void> _enqueue(Future<void> Function() job) {
    final next = _tail.then((_) => job()).catchError((Object _) {});
    _tail = next;
    return next;
  }
}

class _Frame {
  const _Frame(this.op, this.data);
  final int op;
  final Map<String, dynamic> data;
}

/// Frame codec shared by both transports: little-endian op + length header
/// followed by UTF-8 JSON.
Uint8List encodeFrame(int op, Map<String, dynamic> payload) {
  final body = utf8.encode(jsonEncode(payload));
  final out = Uint8List(8 + body.length);
  final view = ByteData.sublistView(out);
  view.setInt32(0, op, Endian.little);
  view.setInt32(4, body.length, Endian.little);
  out.setRange(8, out.length, body);
  return out;
}

class _Transport {
  _Transport._({this.socket, this.pipe});

  final Socket? socket;
  final RandomAccessFile? pipe;
  final _buffer = BytesBuilder();
  final _frames = StreamController<_Frame>();
  late final StreamIterator<_Frame> _iter = StreamIterator(_frames.stream);
  void Function()? onClosed;
  bool _closed = false;

  static Future<_Transport?> open(int index, [List<String>? dirs]) async {
    try {
      if (Platform.isWindows) {
        final f = await File('\\\\?\\pipe\\discord-ipc-$index')
            .open(mode: FileMode.append);
        // RandomAccessFile allows one pending operation at a time, so the
        // pipe is used strictly request/response (see [next]).
        return _Transport._(pipe: f);
      }
      for (final dir in dirs ?? _unixDirs()) {
        final path = '$dir/discord-ipc-$index';
        if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
          continue;
        }
        final s = await Socket.connect(
          InternetAddress(path, type: InternetAddressType.unix),
          0,
          timeout: const Duration(seconds: 2),
        );
        final t = _Transport._(socket: s);
        s.listen(t._onBytes, onDone: t._onDone, onError: (_) => t._onDone());
        return t;
      }
    } catch (_) {}
    return null;
  }

  static Iterable<String> _unixDirs() sync* {
    final env = Platform.environment;
    final bases =
        [env['XDG_RUNTIME_DIR'], env['TMPDIR'], env['TMP'], env['TEMP'], '/tmp']
            .whereType<String>()
            .map((d) => d.endsWith('/') ? d.substring(0, d.length - 1) : d);
    for (final b in bases) {
      yield b;
      // Flatpak and Snap builds of Discord.
      yield '$b/app/com.discordapp.Discord';
      yield '$b/snap.discord';
    }
  }

  void _onBytes(List<int> data) {
    _buffer.add(data);
    var bytes = _buffer.takeBytes();
    while (bytes.length >= 8) {
      final view = ByteData.sublistView(bytes);
      final op = view.getInt32(0, Endian.little);
      final len = view.getInt32(4, Endian.little);
      if (len < 0 || len > _maxFrame) {
        // Out of sync: drop the connection rather than buffer forever.
        bytes = Uint8List(0);
        socket?.destroy();
        _onDone();
        break;
      }
      if (bytes.length < 8 + len) break;
      final json = utf8.decode(bytes.sublist(8, 8 + len));
      try {
        _frames.add(
          _Frame(op, (jsonDecode(json) as Map).cast<String, dynamic>()),
        );
      } catch (_) {}
      bytes = Uint8List.sublistView(bytes, 8 + len);
    }
    _buffer.add(bytes);
  }

  void _onDone() {
    if (_closed) return;
    _closed = true;
    _frames.close();
    onClosed?.call();
  }

  Future<_Frame> next() async {
    final p = pipe;
    if (p != null) {
      final header = await _readExactly(p, 8);
      final view = ByteData.sublistView(header);
      final len = view.getInt32(4, Endian.little);
      if (len < 0 || len > _maxFrame) {
        _onDone();
        throw const SocketException('Discord IPC sent a bad frame');
      }
      final body = await _readExactly(p, len);
      return _Frame(
        view.getInt32(0, Endian.little),
        (jsonDecode(utf8.decode(body)) as Map).cast<String, dynamic>(),
      );
    }
    if (await _iter.moveNext()) return _iter.current;
    throw const SocketException('Discord IPC closed');
  }

  /// Largest frame accepted; anything bigger means the stream is out of
  /// sync, not a real Discord reply.
  static const _maxFrame = 1 << 20;

  /// Pipe reads can return fewer bytes than asked for; keep reading until
  /// the whole header or body has arrived.
  Future<Uint8List> _readExactly(RandomAccessFile p, int n) async {
    final out = BytesBuilder(copy: false);
    while (out.length < n) {
      final chunk = await p.read(n - out.length);
      if (chunk.isEmpty) {
        _onDone();
        throw const SocketException('Discord IPC closed');
      }
      out.add(chunk);
    }
    return out.takeBytes();
  }

  /// Sends a command and consumes its reply so the pipe never backs up.
  Future<void> request(int op, Map<String, dynamic> payload) async {
    await send(op, payload);
    try {
      await next().timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // Discord replies to every command; a missing reply isn't fatal.
    }
  }

  Future<void> send(int op, Map<String, dynamic> payload) async {
    final frame = encodeFrame(op, payload);
    if (socket != null) {
      socket!.add(frame);
      await socket!.flush();
    } else {
      await pipe!.writeFrom(frame);
      await pipe!.flush();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await send(2, {});
    } catch (_) {}
    await socket?.close();
    await pipe?.close();
    // Not awaited: close() only completes once a listener drains the stream.
    if (!_frames.isClosed) unawaited(_frames.close());
    await _iter.cancel();
  }
}
