import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';

/// Thrown when a plugin script fails or times out.
class PluginException implements Exception {
  PluginException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Runs Nuvio/VyseTV-style provider scripts: CommonJS modules exporting
/// `getStreams(tmdbId, mediaType, season, episode)` that return a promise of
/// `[{name, title, url, quality, size, headers}]`.
///
/// Each call gets a fresh QuickJS (JavaScriptCore on Apple) context so
/// plugins can't see each other. `fetch` and timers are bridged to Dart;
/// URL, atob/btoa, Buffer, cheerio and crypto-js come from the bundled
/// `assets/js/plugin_runtime.js` (built from tool/plugin_runtime).
class JsPluginRunner {
  JsPluginRunner({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
              followRedirects: true,
              validateStatus: (_) => true,
              responseType: ResponseType.bytes,
              headers: {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/131.0 Safari/537.36',
              },
            ),
          );

  final Dio _dio;
  static Future<String>? _polyfills;

  /// The bundled polyfills; load on the main isolate and pass them to
  /// [run] when running in a background isolate.
  static Future<String> loadPolyfills() =>
      _polyfills ??= rootBundle.loadString('assets/js/plugin_runtime.js');

  /// Runs a plugin on a background isolate so slow scripts (HTML parsing,
  /// crypto) never stall the UI or delay other sources' results. Falls back
  /// to the UI isolate if the JS engine can't start off the main isolate.
  static bool _isolateBroken = false;
  static Future<List<Map<String, dynamic>>> runIsolated(
    String script, {
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final polyfills = await loadPolyfills();
    if (!_isolateBroken) {
      try {
        return await Isolate.run(
          () => JsPluginRunner().run(
            script,
            tmdbId: tmdbId,
            mediaType: mediaType,
            season: season,
            episode: episode,
            timeout: timeout,
            polyfills: polyfills,
          ),
          debugName: 'plugin',
        );
      } on PluginException {
        rethrow;
      } on TimeoutException {
        rethrow;
      } catch (e) {
        // Engine failed to load in the isolate: use the main isolate.
        _isolateBroken = true;
        debugPrint('Plugin isolate unavailable, using main isolate: $e');
      }
    }
    return JsPluginRunner().run(
      script,
      tmdbId: tmdbId,
      mediaType: mediaType,
      season: season,
      episode: episode,
      timeout: timeout,
      polyfills: polyfills,
    );
  }

  /// JS glue: CommonJS wrapper, bridged fetch/timers, and the entry point.
  static const _bridge = r'''
(function () {
  var g = globalThis;
  var pendingFetch = {}, fetchSeq = 0;
  var timers = {}, timerSeq = 0;

  function Headers(init) {
    this._h = {};
    if (init) {
      if (init instanceof Headers) init = init._h;
      if (Array.isArray(init)) {
        for (var i = 0; i < init.length; i++) this._h[String(init[i][0]).toLowerCase()] = String(init[i][1]);
      } else {
        for (var k in init) this._h[k.toLowerCase()] = String(init[k]);
      }
    }
  }
  Headers.prototype.get = function (k) { var v = this._h[String(k).toLowerCase()]; return v === undefined ? null : v; };
  Headers.prototype.set = function (k, v) { this._h[String(k).toLowerCase()] = String(v); };
  Headers.prototype.append = Headers.prototype.set;
  Headers.prototype.has = function (k) { return String(k).toLowerCase() in this._h; };
  Headers.prototype.delete = function (k) { delete this._h[String(k).toLowerCase()]; };
  Headers.prototype.forEach = function (cb) { for (var k in this._h) cb(this._h[k], k, this); };
  Headers.prototype.entries = function () { var h = this._h; return Object.keys(h).map(function (k) { return [k, h[k]]; })[Symbol.iterator](); };
  Headers.prototype[Symbol.iterator] = Headers.prototype.entries;
  g.Headers = Headers;

  function Response(r) {
    this.status = r.status;
    this.statusText = r.statusText || '';
    this.ok = r.status >= 200 && r.status < 300;
    this.url = r.url;
    this.redirected = !!r.redirected;
    this.headers = new Headers(r.headers);
    this._body = r.body;
  }
  Response.prototype.text = function () { return Promise.resolve(this._body); };
  Response.prototype.json = function () {
    var b = this._body;
    return new Promise(function (res, rej) { try { res(JSON.parse(b)); } catch (e) { rej(e); } });
  };
  Response.prototype.arrayBuffer = function () {
    var s = this._body, a = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) a[i] = s.charCodeAt(i) & 255;
    return Promise.resolve(a.buffer);
  };
  Response.prototype.clone = function () { return this; };
  g.Response = Response;

  g.fetch = function (input, opts) {
    opts = opts || {};
    var url = typeof input === 'string' ? input : (input && (input.href || input.url)) || String(input);
    var headers = opts.headers instanceof Headers ? opts.headers._h : (opts.headers || {});
    var body = opts.body;
    if (body != null && typeof body !== 'string') {
      body = (typeof URLSearchParams !== 'undefined' && body instanceof URLSearchParams) ? body.toString() : JSON.stringify(body);
    }
    return new Promise(function (resolve, reject) {
      var id = ++fetchSeq;
      pendingFetch[id] = { resolve: resolve, reject: reject };
      sendMessage('cvFetch', JSON.stringify({
        id: id, url: url, method: (opts.method || 'GET').toUpperCase(),
        headers: headers, body: body == null ? null : body,
        redirect: opts.redirect || 'follow'
      }));
    });
  };
  g.__cvFetchDone = function (id, r) {
    var p = pendingFetch[id]; delete pendingFetch[id];
    if (!p) return;
    if (r.error) p.reject(new TypeError(r.error)); else p.resolve(new Response(r));
  };

  g.setTimeout = function (fn, ms) {
    var id = ++timerSeq;
    var args = Array.prototype.slice.call(arguments, 2);
    timers[id] = function () { fn.apply(null, args); };
    sendMessage('cvTimer', JSON.stringify({ id: id, ms: ms || 0 }));
    return id;
  };
  g.clearTimeout = function (id) { delete timers[id]; };
  g.setInterval = function () { return 0; };
  g.clearInterval = function () {};
  g.__cvTimerFire = function (id) { var t = timers[id]; delete timers[id]; if (t) t(); };

  g.__cvLoad = function (src) {
    var module = { exports: {} };
    var fn = new Function('module', 'exports', 'require', src);
    fn(module, module.exports, g.require);
    g.__cvProvider = module.exports;
  };

  g.__cvRun = function (tmdbId, mediaType, season, episode) {
    var p = g.__cvProvider;
    var getStreams = p && (p.getStreams || (p.default && p.default.getStreams));
    if (typeof getStreams !== 'function' && typeof g.getStreams === 'function') getStreams = g.getStreams;
    if (typeof getStreams !== 'function') {
      sendMessage('cvDone', JSON.stringify({ error: 'Plugin has no getStreams()' }));
      return;
    }
    Promise.resolve()
      .then(function () { return getStreams(tmdbId, mediaType, season, episode); })
      .then(function (r) { sendMessage('cvDone', JSON.stringify({ streams: r || [] })); },
            function (e) { sendMessage('cvDone', JSON.stringify({ error: String((e && e.message) || e) })); });
  };
})();
''';

  /// Runs [script] and returns its raw stream objects.
  Future<List<Map<String, dynamic>>> run(
    String script, {
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    Duration timeout = const Duration(seconds: 30),
    String? polyfills,
  }) async {
    polyfills ??= await loadPolyfills();
    final rt = getJavascriptRuntime(xhr: false);
    var alive = true;
    final done = Completer<Map<String, dynamic>>();

    void pump() {
      if (alive) rt.executePendingJob();
    }

    void eval(String code) {
      if (!alive) return;
      final r = rt.evaluate(code);
      if (r.isError) throw PluginException(r.stringResult);
      pump();
    }

    rt.onMessage('cvDone', (args) {
      if (!done.isCompleted) {
        done.complete((args as Map).cast<String, dynamic>());
      }
      return null;
    });
    rt.onMessage('cvTimer', (args) {
      final a = (args as Map).cast<String, dynamic>();
      Timer(
        Duration(milliseconds: (a['ms'] as num).toInt().clamp(0, 15000)),
        () {
          try {
            eval('__cvTimerFire(${a['id']})');
          } catch (_) {}
        },
      );
      return null;
    });
    rt.onMessage('cvFetch', (args) {
      final a = (args as Map).cast<String, dynamic>();
      _fetch(a).then((res) {
        try {
          eval('__cvFetchDone(${a['id']}, ${jsonEncode(res)})');
        } catch (_) {}
      });
      return null;
    });

    try {
      eval(polyfills);
      eval(_bridge);
      eval('__cvLoad(${jsonEncode(script)})');
      eval(
        '__cvRun(${jsonEncode(tmdbId)}, ${jsonEncode(mediaType)}, '
        '${season ?? 'undefined'}, ${episode ?? 'undefined'})',
      );
      final out = await done.future.timeout(
        timeout,
        onTimeout: () => throw PluginException('Timed out'),
      );
      if (out['error'] != null) throw PluginException('${out['error']}');
      final list = out['streams'];
      if (list is! List) return const [];
      return [
        for (final s in list)
          if (s is Map) s.cast<String, dynamic>(),
      ];
    } finally {
      alive = false;
      // Let any in-flight bridge callbacks see `alive == false` first.
      scheduleMicrotask(() {
        try {
          rt.dispose();
        } catch (e) {
          debugPrint('Plugin runtime dispose: $e');
        }
      });
    }
  }

  Future<Map<String, dynamic>> _fetch(Map<String, dynamic> a) async {
    try {
      final headers = <String, dynamic>{
        for (final e in ((a['headers'] as Map?) ?? const {}).entries)
          '${e.key}': '${e.value}',
      };
      final r = await _dio.request<List<int>>(
        a['url'] as String,
        data: a['body'],
        options: Options(
          method: a['method'] as String? ?? 'GET',
          headers: headers,
          followRedirects: a['redirect'] != 'manual',
          maxRedirects: a['redirect'] == 'manual' ? 0 : 8,
        ),
      );
      final bytes = r.data ?? const <int>[];
      final ct = r.headers.value('content-type') ?? '';
      final body = ct.contains('octet-stream') || ct.startsWith('image/')
          ? latin1.decode(bytes, allowInvalid: true)
          : utf8.decode(bytes, allowMalformed: true);
      return {
        'status': r.statusCode ?? 0,
        'statusText': r.statusMessage ?? '',
        'url': r.realUri.toString(),
        'redirected': r.redirects.isNotEmpty,
        'headers': {
          for (final e in r.headers.map.entries) e.key: e.value.join(', '),
        },
        'body': body,
      };
    } catch (e) {
      return {'error': e is DioException ? (e.message ?? '$e') : '$e'};
    }
  }
}
