import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

/// What went wrong, in broad strokes, so error views can pick an icon.
enum ErrorKind { offline, timeout, auth, notFound, server, data, other }

/// A failure explained for people rather than developers.
typedef FriendlyError = ({ErrorKind kind, String message});

/// Turns exceptions from Dio, sockets and parsing into a short sentence a
/// viewer can act on. Raw exception dumps ("DioException [bad response]:
/// This exception was thrown because…") never reach the screen.
FriendlyError describeError(Object e) {
  if (e is DioException) return _dio(e);
  if (e is SocketException || e is HttpException) {
    return (
      kind: ErrorKind.offline,
      message: 'Could not reach the server. Check your connection.',
    );
  }
  if (e is TimeoutException) {
    return (
      kind: ErrorKind.timeout,
      message: 'The server took too long to answer. Try again in a moment.',
    );
  }
  if (e is FormatException || e is TypeError) {
    return (
      kind: ErrorKind.data,
      message: 'The server sent something we couldn\'t read. Try again later.',
    );
  }
  final s = e.toString();
  for (final prefix in const [
    'Bad state: ',
    'Exception: ',
    'Unsupported operation: ',
    'Invalid argument(s): ',
  ]) {
    if (s.startsWith(prefix)) {
      return (kind: ErrorKind.other, message: s.substring(prefix.length));
    }
  }
  return (kind: ErrorKind.other, message: s);
}

FriendlyError _dio(DioException e) {
  final host = e.requestOptions.uri.host;
  final tmdb = host.contains('themoviedb');
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return (
        kind: ErrorKind.timeout,
        message: 'The server took too long to answer. Try again in a moment.',
      );
    case DioExceptionType.connectionError:
      return (
        kind: ErrorKind.offline,
        message: 'Could not reach the server. Check your connection.',
      );
    case DioExceptionType.badCertificate:
      return (
        kind: ErrorKind.offline,
        message: 'The server\'s security certificate was not trusted.',
      );
    case DioExceptionType.cancel:
      return (kind: ErrorKind.other, message: 'The request was cancelled.');
    case DioExceptionType.badResponse:
      final code = e.response?.statusCode ?? 0;
      if (code == 401 || code == 403) {
        return (
          kind: ErrorKind.auth,
          message: tmdb
              ? 'The TMDB key was rejected. Check it in Settings.'
              : 'The server refused the request ($code).',
        );
      }
      if (code == 404) {
        return (
          kind: ErrorKind.notFound,
          message: 'This title isn\'t available from the server anymore.',
        );
      }
      if (code == 429) {
        return (
          kind: ErrorKind.server,
          message: 'Too many requests right now. Wait a moment and try again.',
        );
      }
      if (code >= 500) {
        return (
          kind: ErrorKind.server,
          message: 'The server is having trouble ($code). Try again later.',
        );
      }
      return (
        kind: ErrorKind.server,
        message: 'The server answered with an error ($code).',
      );
    case DioExceptionType.unknown:
      final inner = e.error;
      if (inner != null && inner is! DioException) return describeError(inner);
      return (
        kind: ErrorKind.offline,
        message: 'Could not reach the server. Check your connection.',
      );
  }
}
