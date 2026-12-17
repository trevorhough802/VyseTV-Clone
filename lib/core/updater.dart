import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where releases are published (see .github/workflows/release.yml).
const releasesRepo = 'trevorhough802/VyseTV-Clone';

/// A newer release than the running build.
class UpdateInfo {
  const UpdateInfo({
    required this.tag,
    required this.build,
    required this.pageUrl,
    this.assetName,
    this.assetUrl,
    this.size,
  });

  final String tag;
  final int build;
  final String pageUrl;

  /// The file for this platform, null where we can only open the page.
  final String? assetName;
  final String? assetUrl;
  final int? size;
}

/// Build number from a tag like `v1.0.0-build.12`.
int? buildFromTag(String tag) {
  final m = RegExp(r'build\.(\d+)').firstMatch(tag);
  return m == null ? null : int.tryParse(m[1]!);
}

/// Picks the release file for a platform from asset names.
String? assetFor(String os, Iterable<String> names, {bool installed = true}) {
  bool has(String n) => names.contains(n);
  switch (os) {
    case 'windows':
      if (installed && has('Cinevora-Setup.exe')) return 'Cinevora-Setup.exe';
      if (has('Cinevora-windows-x64.zip')) return 'Cinevora-windows-x64.zip';
      return has('Cinevora-Setup.exe') ? 'Cinevora-Setup.exe' : null;
    case 'android':
      return has('Cinevora-android-universal.apk')
          ? 'Cinevora-android-universal.apk'
          : null;
    case 'linux':
      return has('Cinevora-linux-x64.tar.gz')
          ? 'Cinevora-linux-x64.tar.gz'
          : null;
    case 'macos':
      return has('Cinevora-macos.zip') ? 'Cinevora-macos.zip' : null;
  }
  return null;
}

enum UpdatePhase { idle, checking, upToDate, downloading, installing, failed }

/// A short, readable reason for an update failure, instead of a raw
/// DioException dump.
String describeUpdateError(Object e) {
  if (e is DioException) {
    final code = e.response?.statusCode;
    if (code == 403 || code == 429) {
      return 'GitHub is limiting update checks right now. Try again later.';
    }
    if (code == 404) return 'No release was found.';
    if (code != null && code >= 500) {
      return 'GitHub had a problem ($code). Try again later.';
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
        return 'Could not reach GitHub. Check your connection.';
      case DioExceptionType.receiveTimeout:
        return 'The download stalled. Check your connection and try again.';
      case DioExceptionType.connectionError:
        return 'You appear to be offline.';
      case DioExceptionType.cancel:
        return 'The update was cancelled.';
      default:
        break;
    }
    if (code != null) return 'Update server error ($code).';
  }
  if (e is FileSystemException) {
    return 'Could not save the update: ${e.osError?.message ?? e.message}';
  }
  if (e is SocketException) return 'You appear to be offline.';
  final text = '$e'.replaceFirst(RegExp(r'^\w*Exception:\s*'), '');
  return text.isEmpty ? 'Unknown error' : text;
}

/// Whole-percent progress, so the UI rebuilds at most ~100 times per
/// download instead of once per network chunk.
int progressPercent(double p) => (p.clamp(0.0, 1.0) * 100).floor();

class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.info,
    this.progress = 0,
    this.error,
    this.currentVersion,
  });

  final UpdatePhase phase;
  final UpdateInfo? info;
  final double progress;
  final String? error;
  final String? currentVersion;

  UpdateState copyWith({
    UpdatePhase? phase,
    UpdateInfo? info,
    double? progress,
    String? error,
    String? currentVersion,
  }) => UpdateState(
    phase: phase ?? this.phase,
    info: info ?? this.info,
    progress: progress ?? this.progress,
    error: error,
    currentVersion: currentVersion ?? this.currentVersion,
  );
}

/// Checks GitHub Releases for a newer build, downloads it and installs it.
///
/// - Windows: runs the installer silently (it relaunches the app), or for
///   the portable zip, copies the new files over after the app exits.
/// - Linux / macOS: replaces the app folder or bundle after exit, relaunches.
/// - Android: opens the system installer on the downloaded APK.
/// - iOS / web: opens the release page.
class UpdaterNotifier extends Notifier<UpdateState> {
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      // Fails a stalled download instead of hanging on "Downloading 37%"
      // forever (this is the gap between chunks, not the total time).
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Accept': 'application/vnd.github+json'},
    ),
  );

  @override
  UpdateState build() => const UpdateState();

  static String get _os => kIsWeb ? 'web' : Platform.operatingSystem;

  /// Local and debug builds are build 1; don't nag those.
  Future<int?> _currentBuild() async {
    final info = await PackageInfo.fromPlatform();
    state = state.copyWith(
      currentVersion: '${info.version} (build ${info.buildNumber})',
    );
    final n = int.tryParse(info.buildNumber);
    return n;
  }

  bool get _windowsInstalled {
    final dir = File(Platform.resolvedExecutable).parent.path;
    return File('$dir\\unins000.exe').existsSync();
  }

  bool get _busy =>
      state.phase == UpdatePhase.checking ||
      state.phase == UpdatePhase.downloading ||
      state.phase == UpdatePhase.installing;

  /// Returns the newer release, or null when up to date. A check while
  /// another check or an install is running is ignored and returns the
  /// release already known.
  Future<UpdateInfo?> check() async {
    if (_busy) return state.info;
    state = state.copyWith(phase: UpdatePhase.checking);
    try {
      final current = await _currentBuild();
      final r = await _dio.get<Map<String, dynamic>>(
        'https://api.github.com/repos/$releasesRepo/releases/latest',
      );
      final j = r.data!;
      final tag = j['tag_name'] as String;
      final remote = buildFromTag(tag);
      if (remote == null || current == null || remote <= current) {
        state = state.copyWith(phase: UpdatePhase.upToDate);
        return null;
      }
      final assets = {
        for (final a in (j['assets'] as List).cast<Map>())
          a['name'] as String: a,
      };
      final name = assetFor(
        _os,
        assets.keys,
        installed: _os != 'windows' || _windowsInstalled,
      );
      final a = name == null ? null : assets[name];
      final info = UpdateInfo(
        tag: tag,
        build: remote,
        pageUrl: j['html_url'] as String,
        assetName: name,
        assetUrl: a?['browser_download_url'] as String?,
        size: (a?['size'] as num?)?.toInt(),
      );
      state = UpdateState(
        phase: UpdatePhase.idle,
        info: info,
        currentVersion: state.currentVersion,
      );
      return info;
    } catch (e) {
      state = state.copyWith(
        phase: UpdatePhase.failed,
        error: describeUpdateError(e),
      );
      return null;
    }
  }

  /// Startup hook: check and, when [auto], install without asking.
  Future<void> checkOnLaunch({required bool auto}) async {
    if (kDebugMode || kIsWeb) return;
    final current = await _currentBuild();
    if (current == null || current <= 1) return;
    final info = await check();
    if (info != null && auto) await install(info);
  }

  Future<void> install(UpdateInfo info) async {
    if (info.assetUrl == null) {
      await launchUrl(Uri.parse(info.pageUrl));
      return;
    }
    // A second tap (or the launch auto-install racing a manual one) would
    // download into the same folder that the first one is writing.
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.installing) {
      return;
    }
    Directory? dir;
    try {
      state = state.copyWith(phase: UpdatePhase.downloading, progress: 0);
      final tmp = await getTemporaryDirectory();
      dir = Directory('${tmp.path}/cinevora-update-${info.build}');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
      final file = '${dir.path}/${info.assetName}';
      await _dio.download(
        info.assetUrl!,
        file,
        onReceiveProgress: (got, total) {
          final t = total > 0 ? total : (info.size ?? 0);
          if (t <= 0) return;
          final p = got / t;
          if (progressPercent(p) == progressPercent(state.progress)) return;
          state = state.copyWith(phase: UpdatePhase.downloading, progress: p);
        },
      );
      state = state.copyWith(phase: UpdatePhase.installing, progress: 1);
      await _apply(file, dir.path);
    } catch (e) {
      state = state.copyWith(
        phase: UpdatePhase.failed,
        error: describeUpdateError(e),
      );
      // Don't leave a half-downloaded installer in the temp folder.
      try {
        if (dir != null && dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _apply(String file, String workDir) async {
    switch (_os) {
      case 'android':
        final r = await OpenFilex.open(
          file,
          type: 'application/vnd.android.package-archive',
        );
        if (r.type != ResultType.done) throw Exception(r.message);
        state = state.copyWith(phase: UpdatePhase.idle);
      case 'windows':
        if (file.endsWith('.exe')) {
          // Silent per-user install; the installer relaunches the app.
          await Process.start(file, [
            '/VERYSILENT',
            '/SUPPRESSMSGBOXES',
            '/NORESTART',
            '/CLOSEAPPLICATIONS',
          ], mode: ProcessStartMode.detached);
          exit(0);
        }
        final src = '$workDir\\new';
        await extractFileToDisk(file, src);
        final app = File(Platform.resolvedExecutable).parent.path;
        final script = File('$workDir\\update.cmd');
        await script.writeAsString(
          '@echo off\r\n'
          ':wait\r\n'
          'tasklist /FI "PID eq $pid" | find "$pid" >nul && '
          '(timeout /t 1 /nobreak >nul & goto wait)\r\n'
          'robocopy "$src" "$app" /E /NFL /NDL /NJH /NJS /NP >nul\r\n'
          'start "" "${Platform.resolvedExecutable}"\r\n',
        );
        await Process.start('cmd', [
          '/c',
          script.path,
        ], mode: ProcessStartMode.detached);
        exit(0);
      case 'linux':
        final src = '$workDir/new';
        await extractFileToDisk(file, src);
        final app = File(Platform.resolvedExecutable).parent.path;
        await _runAfterExit(
          '$workDir/update.sh',
          'cp -rf "$src/." "$app/"\n'
              'chmod +x "${Platform.resolvedExecutable}"\n'
              '"${Platform.resolvedExecutable}" &\n',
        );
      case 'macos':
        final src = '$workDir/new';
        final unzip = await Process.run('ditto', ['-x', '-k', file, src]);
        if (unzip.exitCode != 0) throw Exception('${unzip.stderr}');
        final bundles = Directory(src)
            .listSync()
            .where((e) => e.path.endsWith('.app'))
            .toList();
        if (bundles.isEmpty) throw Exception('No app in the download');
        // .../Cinevora.app/Contents/MacOS/cinevora
        final app = File(Platform.resolvedExecutable).parent.parent.parent.path;
        await _runAfterExit(
          '$workDir/update.sh',
          'rm -rf "$app"\n'
              'mv "${bundles.first.path}" "$app"\n'
              'xattr -dr com.apple.quarantine "$app" 2>/dev/null\n'
              'open "$app"\n',
        );
      default:
        throw UnsupportedError('Updates are not supported here');
    }
  }

  /// Writes a shell script that waits for this process to exit, runs
  /// [body], then quits the app so the script can replace it.
  Future<void> _runAfterExit(String path, String body) async {
    await File(path).writeAsString(
      '#!/bin/sh\n'
      'while kill -0 $pid 2>/dev/null; do sleep 0.5; done\n'
      '$body',
    );
    await Process.run('chmod', ['+x', path]);
    await Process.start('/bin/sh', [path], mode: ProcessStartMode.detached);
    exit(0);
  }
}

final updaterProvider = NotifierProvider<UpdaterNotifier, UpdateState>(
  UpdaterNotifier.new,
);
