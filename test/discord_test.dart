import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/platform/discord_ipc.dart';
import 'package:cinevora/platform/discord_presence.dart';
import 'package:cinevora/sources/models.dart';
import 'package:flutter_test/flutter_test.dart';

const show = MediaItem(
  id: 'tt9',
  imdbId: 'tt9',
  type: MediaType.series,
  title: 'Great Show',
  posterUrl: 'https://img/p.jpg',
);

void main() {
  test('activity shows title, episode and progress timestamps', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1000000);
    final a = buildActivity(
      request: const StreamRequest(
        item: show,
        season: 2,
        episode: 5,
        episodeTitle: 'Pilot',
      ),
      position: const Duration(minutes: 10),
      duration: const Duration(minutes: 45),
      playing: true,
      now: now,
    );
    expect(a['type'], 3);
    expect(a['details'], 'Great Show');
    expect(a['state'], 'S2 · E5 · Pilot');
    final ts = a['timestamps'] as Map;
    expect(ts['start'], 1000000 - 600000);
    expect(ts['end'], 1000000 + 35 * 60000);
    expect((a['assets'] as Map)['large_image'], 'https://img/p.jpg');
    expect((a['buttons'] as List).single['url'], contains('tt9'));

    final paused = buildActivity(
      request: const StreamRequest(item: show, season: 2, episode: 5),
      position: Duration.zero,
      duration: const Duration(minutes: 45),
      playing: false,
    );
    expect(paused['state'], 'S2 · E5 · Paused');
    expect(paused.containsKey('timestamps'), isFalse);
  });

  test('frames are little-endian op + length + JSON', () {
    final f = encodeFrame(1, {'a': 1});
    final v = ByteData.sublistView(f);
    expect(v.getInt32(0, Endian.little), 1);
    expect(v.getInt32(4, Endian.little), f.length - 8);
    expect(utf8.decode(f.sublist(8)), '{"a":1}');
  });

  test('handshakes and sets activity over a Unix socket', () async {
    if (Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('ipc');
    addTearDown(() => dir.delete(recursive: true));
    final server = await ServerSocket.bind(
      InternetAddress(
        '${dir.path}/discord-ipc-0',
        type: InternetAddressType.unix,
      ),
      0,
    );
    addTearDown(server.close);
    final received = <Map<String, dynamic>>[];
    final gotActivity = Completer<void>();

    server.listen((client) {
      var buf = <int>[];
      client.listen((data) {
        buf = [...buf, ...data];
        while (buf.length >= 8) {
          final v = ByteData.sublistView(Uint8List.fromList(buf));
          final op = v.getInt32(0, Endian.little);
          final len = v.getInt32(4, Endian.little);
          if (buf.length < 8 + len) break;
          final msg = (jsonDecode(utf8.decode(buf.sublist(8, 8 + len))) as Map)
              .cast<String, dynamic>();
          buf = buf.sublist(8 + len);
          received.add({'op': op, ...msg});
          if (op == 0) {
            client.add(encodeFrame(1, {'cmd': 'DISPATCH', 'evt': 'READY'}));
          } else if (msg['cmd'] == 'SET_ACTIVITY') {
            client.add(
              encodeFrame(1, {'cmd': 'SET_ACTIVITY', 'nonce': msg['nonce']}),
            );
            if (!gotActivity.isCompleted) gotActivity.complete();
          }
        }
      });
    });

    final ipc = DiscordIpc('123', searchDirs: [dir.path]);
    expect(await ipc.connect(), isTrue);
    await ipc.setActivity({'details': 'hi'});
    await gotActivity.future.timeout(const Duration(seconds: 5));
    await ipc.close();

    expect(received.first['op'], 0);
    expect(received.first['client_id'], '123');
    final set = received.firstWhere((m) => m['cmd'] == 'SET_ACTIVITY');
    expect((set['args'] as Map)['activity'], {'details': 'hi'});
    expect((set['args'] as Map)['pid'], pid);
  });

  test('connect fails quietly when Discord is not running', () async {
    final dir = await Directory.systemTemp.createTemp('noipc');
    addTearDown(() => dir.delete(recursive: true));
    expect(await DiscordIpc('1', searchDirs: [dir.path]).connect(), isFalse);
  });

  test('overlapping updates are serialized and the newest wins', () async {
    if (Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('ipcq');
    addTearDown(() => dir.delete(recursive: true));
    final server = await ServerSocket.bind(
      InternetAddress(
        '${dir.path}/discord-ipc-0',
        type: InternetAddressType.unix,
      ),
      0,
    );
    addTearDown(server.close);
    final activities = <Object?>[];
    var closed = false;
    server.listen((client) {
      var buf = <int>[];
      client.listen((data) {
        buf = [...buf, ...data];
        while (buf.length >= 8) {
          final v = ByteData.sublistView(Uint8List.fromList(buf));
          final op = v.getInt32(0, Endian.little);
          final len = v.getInt32(4, Endian.little);
          if (buf.length < 8 + len) break;
          final msg = (jsonDecode(utf8.decode(buf.sublist(8, 8 + len))) as Map)
              .cast<String, dynamic>();
          buf = buf.sublist(8 + len);
          if (op == 0) {
            client.add(encodeFrame(1, {'cmd': 'DISPATCH', 'evt': 'READY'}));
          } else if (msg['cmd'] == 'SET_ACTIVITY') {
            activities.add((msg['args'] as Map)['activity']);
            // Reply late so the next command would overlap without a queue.
            Future.delayed(const Duration(milliseconds: 30), () {
              client.add(
                encodeFrame(1, {'cmd': 'SET_ACTIVITY', 'nonce': msg['nonce']}),
              );
            });
          }
        }
      }, onDone: () => closed = true);
    });

    final ipc = DiscordIpc('123', searchDirs: [dir.path]);
    final first = ipc.setActivity({'details': 'one'});
    final skipped = ipc.setActivity({'details': 'two'});
    final last = ipc.setActivity(null);
    final done = ipc.close();
    await Future.wait([first, skipped, last, done]);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // 'one' is superseded before the connection is even up, so only the
    // final clear is sent, and close waits for it.
    expect(activities, [null]);
    expect(closed, isTrue);
  });
}
