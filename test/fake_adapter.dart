import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Serves canned JSON by path suffix so clients can be tested offline.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.routes);
  final Map<String, Object> routes;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final path = Uri.decodeFull(options.uri.path);
    for (final e in routes.entries) {
      if (path.endsWith(e.key)) {
        return ResponseBody.fromString(
          jsonEncode(e.value),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
    }
    return ResponseBody.fromString(
      '{}',
      404,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
