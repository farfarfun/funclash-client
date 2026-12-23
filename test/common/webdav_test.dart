import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:funclash/common/webdav.dart';
import 'package:flutter_test/flutter_test.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._responses);

  final ResponseBody Function(RequestOptions options) _responses;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _responses(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioWith(_ScriptedAdapter adapter) => Dio()..httpClientAdapter = adapter;

void main() {
  test('errors omit private filenames and server-provided details', () {
    const error = DAVException(
      method: 'GET',
      path: '/private-user/backup.zip',
      statusCode: 401,
      reasonPhrase: 'private-token',
    );
    expect(error.toString(), 'WebDAV GET failed: 401');
  });

  test('invalid credentials fail before a backup stream is exposed', () async {
    final adapter = _ScriptedAdapter(
      (_) => ResponseBody.fromString('unauthorized', 401),
    );
    final transport = DAVTransport(
      uri: 'https://origin.example/base',
      user: 'user',
      password: 'wrong',
      dio: _dioWith(adapter),
    );
    await expectLater(
      transport.get('backup.zip'),
      throwsA(isA<DAVException>().having((e) => e.statusCode, 'status', 401)),
    );
    expect(adapter.requests, hasLength(1));
  });

  test(
    'redirect to a different origin drops the Authorization header',
    () async {
      var call = 0;
      final adapter = _ScriptedAdapter((options) {
        call++;
        if (call == 1) {
          return ResponseBody.fromString(
            '',
            302,
            headers: {
              'location': ['http://other.example/target'],
            },
          );
        }
        return ResponseBody.fromString('', 204);
      });
      final transport = DAVTransport(
        uri: 'http://origin.example/base',
        user: 'user',
        password: 'pass',
        dio: _dioWith(adapter),
      );

      await transport.options('probe');

      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[0].headers, contains('authorization'));
      expect(adapter.requests[1].uri.host, 'other.example');
      expect(adapter.requests[1].headers, isNot(contains('authorization')));
    },
  );

  test('a redirect cannot forward the backup body to another host', () async {
    final adapter = _ScriptedAdapter((_) => ResponseBody.fromString(
      '',
      307,
      headers: {
        'location': ['https://mirror.example/archive.zip'],
      },
    ));
    final transport = DAVTransport(
      uri: 'https://origin.example/base',
      user: 'user',
      password: 'pass',
      dio: _dioWith(adapter),
    );
    await expectLater(
      transport.put('archive.zip', () => Stream.value([1, 2, 3]), 3),
      throwsA(isA<DAVException>()),
    );
    expect(adapter.requests, hasLength(1));
  });

  test(
    'redirect within the same origin keeps the Authorization header',
    () async {
      var call = 0;
      final adapter = _ScriptedAdapter((options) {
        call++;
        if (call == 1) {
          return ResponseBody.fromString(
            '',
            302,
            headers: {
              'location': ['http://origin.example/base/moved'],
            },
          );
        }
        return ResponseBody.fromString('', 204);
      });
      final transport = DAVTransport(
        uri: 'http://origin.example/base',
        user: 'user',
        password: 'pass',
        dio: _dioWith(adapter),
      );

      await transport.options('probe');

      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[1].headers, contains('authorization'));
    },
  );

  test(
    'a Digest challenge is found even behind a Basic www-authenticate line',
    () async {
      var call = 0;
      final adapter = _ScriptedAdapter((options) {
        call++;
        if (call == 1) {
          return ResponseBody.fromString(
            '',
            401,
            headers: {
              'www-authenticate': [
                'Basic realm="x"',
                'Digest realm="y", nonce="abc123", qop="auth", opaque="op1"',
              ],
            },
          );
        }
        return ResponseBody.fromString('', 204);
      });
      final transport = DAVTransport(
        uri: 'http://origin.example/base',
        user: 'user',
        password: 'pass',
        dio: _dioWith(adapter),
      );

      await transport.options('probe');

      expect(adapter.requests, hasLength(2));
      final retryAuth = adapter.requests[1].headers['authorization'] as String;
      expect(retryAuth, startsWith('Digest '));
      expect(retryAuth, contains('realm="y"'));
    },
  );
}
