import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:funclash/common/rust_runtime.dart';

final class DAVException implements Exception {
  final String method;
  final String path;
  final int? statusCode;
  final String? reasonPhrase;

  const DAVException({
    required this.method,
    required this.path,
    this.statusCode,
    this.reasonPhrase,
  });

  @override
  String toString() => 'WebDAV $method failed: ${statusCode ?? 'no response'}';
}

/// Requests go through `Dio`, so they inherit the app-wide HttpOverrides: the
/// user's proxy selection and the TLS certificate setting apply here too.
class DAVTransport {
  DAVTransport({
    required String uri,
    required this.user,
    required this.password,
    this.allowRedirects = true,
    Dio? dio,
  }) : _base = uri,
       _dio = dio ?? Dio() {
    _dio.options
      ..connectTimeout = const Duration(seconds: 8)
      ..sendTimeout = const Duration(seconds: 60)
      ..receiveTimeout = const Duration(seconds: 60);
  }

  final bool allowRedirects;
  final String user;
  final String password;
  final String _base;
  final Dio _dio;

  Future<void> options(String path) async {
    await _send('OPTIONS', path);
  }

  Future<void> mkcol(String path) async {
    await _send('MKCOL', path);
  }

  Future<void> put(
    String path,
    Stream<List<int>> Function() open,
    int length,
  ) async {
    await _send(
      'PUT',
      path,
      body: open,
      headers: {
        Headers.contentTypeHeader: 'application/octet-stream',
        Headers.contentLengthHeader: length,
      },
    );
  }

  Future<Stream<Uint8List>> get(String path) async {
    final response = await _send(
      'GET',
      path,
      responseType: ResponseType.stream,
    );
    return (response.data as ResponseBody).stream;
  }

  Future<Response<dynamic>> _send(
    String method,
    String path, {
    Stream<List<int>> Function()? body,
    Map<String, dynamic> headers = const {},
    ResponseType responseType = ResponseType.plain,
  }) async {
    if (!isRustRuntimeReady) await initRustRuntime();
    final request = DavRequest.start(
      base: _base,
      user: user,
      password: password,
      method: method,
      path: path,
    );
    if (request == null) throw DAVException(method: method, path: path);
    try {
      while (true) {
        final next = request.headers();
        if (next == null) throw DAVException(method: method, path: path);
        final (url, authorization) = next;
        final response = await _dio.requestUri<dynamic>(
          Uri.parse(url),
          data: body?.call(),
          options: Options(
            method: method,
            headers: {...headers, 'authorization': ?authorization},
            responseType: responseType,
            followRedirects: false,
            maxRedirects: 0,
            validateStatus: (_) => true,
          ),
        );
        final accepted = request.response(
          status: response.statusCode ?? 0,
          location: allowRedirects ? response.headers['location']?.firstOrNull : null,
          challenges: response.headers[Headers.wwwAuthenticateHeader] ?? const [],
        );
        if (accepted == true) return response;
        if (response.data case final ResponseBody data) {
          await data.stream.listen(null).cancel();
        }
        if (accepted == null) {
          throw DAVException(
            method: method,
            path: path,
            statusCode: response.statusCode,
            reasonPhrase: response.statusMessage,
          );
        }
      }
    } finally {
      request.dispose();
    }
  }
}
