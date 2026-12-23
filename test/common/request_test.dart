import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:funclash/common/constant.dart';
import 'package:funclash/common/request.dart';
import 'package:funclash/common/update_transfer_native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

class _StalledHttpClient extends Fake implements HttpClient {
  @override
  Duration? connectionTimeout;

  @override
  String Function(Uri url)? findProxy;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      Completer<HttpClientRequest>().future;
}

class _HostAdapter implements HttpClientAdapter {
  _HostAdapter(this.byHost);

  final Map<String, ResponseBody Function()> byHost;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return byHost[options.uri.host]!();
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('getTextResponseForUrl propagates the typed DioException', () async {
    // flutter_test's mocked HttpClient answers every request with HTTP 400,
    // which Dio surfaces as a badResponse DioException.
    await expectLater(
      request.getTextResponseForUrl('http://127.0.0.1/anything'),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.badResponse,
        ),
      ),
    );
  });

  test('getFileResponseForUrl propagates the typed DioException', () async {
    await expectLater(
      request.getFileResponseForUrl('http://127.0.0.1/anything'),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.badResponse,
        ),
      ),
    );
  });

  group('stable release downloads', () {
    setUpAll(initEditorNative);
    UpdateAsset? updateAsset(Map<String, dynamic> release, String abi) =>
        updateOffer(release, abi).asset;

    const digest =
        'sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    Map<String, dynamic> release(String suffix) {
      final name = 'FunClash-3.0.10-$suffix';
      return {
        'tag_name': 'v3.0.10',
        'draft': false,
        'prerelease': false,
        'assets': [
          {
            'name': name,
            'browser_download_url':
                'https://github.com/$repository/releases/download/v3.0.10/$name',
            'digest': digest,
            'state': 'uploaded',
            'size': 3,
          },
        ],
      };
    }

    test('matches only the expected platform and architecture', () {
      const products = {
        'android_arm': 'android-native-arm.apk',
        'android_arm64': 'android-native-arm64.apk',
        'android_x64': 'android-native-x64.apk',
        'macos_x64': 'macos-native-x64.dmg',
        'macos_arm64': 'macos-native-arm64.dmg',
        'windows_x64': 'windows-native-x64.zip',
        'linux_x64': 'linux-native-x64.tar.gz',
        'linux_arm64': 'linux-native-arm64.tar.gz',
      };
      for (final entry in products.entries) {
        final data = release(entry.value);
        for (final abi in [...products.keys, 'unknown']) {
          expect(updateAsset(data, abi) != null, abi == entry.key);
        }
      }
    });

    test('a later upload enables an update without changing the tag', () {
      final data = release('android-native-arm.apk');
      final windows = release('windows-native-x64.zip')['assets'].single;
      expect(updateAsset(data, 'windows_x64'), isNull);
      data['assets'].add(windows);
      windows['state'] = 'starter';
      expect(updateAsset(data, 'windows_x64'), isNull);
      windows['state'] = 'uploaded';
      expect(updateAsset(data, 'windows_x64'), isNotNull);
      expect(updateAsset(data, 'android_arm'), isNotNull);
    });

    test('rejects previews, missing assets and untrusted links', () {
      final data = release('android-native-arm.apk');
      expect(newerStableRelease(data, '3.0.9'), isTrue);
      expect(newerStableRelease(data, '3.0.10'), isFalse);
      expect(newerStableRelease(data, '3.1.0'), isFalse);
      for (final key in ['draft', 'prerelease']) {
        expect(newerStableRelease({...data, key: true}, '3.0.1'), isFalse);
      }
      expect(newerStableRelease({'tag_name': 'v3.0.11-rc1'}, '3.0.1'), isFalse);
      expect(updateAsset({'tag_name': 'v3.0.10'}, 'android_arm'), isNull);
      final asset = data['assets'][0] as Map;
      for (final badSize in [0, -1, 268435457, '3']) {
        asset['size'] = badSize;
        expect(updateAsset(data, 'android_arm'), isNull);
      }
      asset['size'] = 3;
      asset['digest'] = 'sha256:bad';
      expect(updateAsset(data, 'android_arm'), isNull);
      asset['digest'] = digest;
      asset['browser_download_url'] = 'https://example.org/app.apk';
      expect(updateAsset(data, 'android_arm'), isNull);
    });

    test('only returns matching bytes and respects cancellation', () async {
      final asset = updateAsset(release('windows-native-x64.zip'), 'windows_x64')!;
      final client = Request();
      var content = 'bad';
      client.dio.httpClientAdapter = _HostAdapter({
        'github.com': () => ResponseBody.fromString(content, 200),
      });
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final transfer = UpdateTransfer(asset, tempRoot: root.path);
      Future<void> fetch(CancelToken token) =>
          transfer.download(client.dio, token, (_, _) {});
      await expectLater(fetch(CancelToken()), throwsFormatException);
      content = 'abc';
      await expectLater(fetch(CancelToken()..cancel()), throwsA(isA<DioException>()));
      await expectLater(transfer.save(), throwsStateError);
      content = 'a';
      await expectLater(fetch(CancelToken()), throwsFormatException);
      client.dio.httpClientAdapter = _HostAdapter({
        'github.com': () => ResponseBody.fromString('bc', 206, headers: {
          'content-range': ['bytes 1-2/3'],
        }),
      });
      await fetch(CancelToken());
      final file = root.listSync(recursive: true).whereType<File>().single;
      expect(await file.readAsString(), 'abc');
      client.dio.httpClientAdapter = _HostAdapter({
        'github.com': () => throw StateError('verified file was downloaded again'),
      });
      await fetch(CancelToken());
      await file.writeAsString('bad');
      client.dio.httpClientAdapter = _HostAdapter({
        'github.com': () => ResponseBody.fromString('abc', 200),
      });
      await fetch(CancelToken());
      expect(await file.readAsString(), 'abc');
      await transfer.dispose();
      expect(root.listSync(), isEmpty);
    });
  });

  group('latestRelease', () {
    Request requestAnswering(Map<String, ResponseBody Function()> byHost) {
      return Request()..dio.httpClientAdapter = _HostAdapter(byHost);
    }

    test('reads the release from the API', () async {
      final request = requestAnswering({
        'api.github.com': () => ResponseBody.fromString(
          '{"tag_name":"v1.2.3","body":"notes"}',
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      });

      expect(await request.latestRelease(), {
        'tag_name': 'v1.2.3',
        'body': 'notes',
      });
    });

    test(
      'falls back to the release page when the API is rate limited',
      () async {
        final request = requestAnswering({
          'api.github.com': () => ResponseBody.fromString('{}', 403),
          'github.com': () => ResponseBody.fromString(
            '',
            302,
            headers: {
              HttpHeaders.locationHeader: [
                'https://github.com/owner/repo/releases/tag/v1.2.4',
              ],
            },
          ),
        });

        expect(await request.latestRelease(), {'tag_name': 'v1.2.4'});
      },
    );

    test('fails instead of answering when neither endpoint does', () async {
      final request = requestAnswering({
        'api.github.com': () => ResponseBody.fromString('{}', 403),
        'github.com': () => ResponseBody.fromString('', 503),
      });

      await expectLater(request.latestRelease(), throwsA(isA<DioException>()));
    });
  });

  group('downloadTarget', () {
    test('sends a URL without credentials unchanged', () {
      final target = downloadTarget('https://example.com/a.yaml?x=1');

      expect(target.uri.toString(), 'https://example.com/a.yaml?x=1');
      expect(target.headers, isEmpty);
    });

    test('moves decoded credentials into the Authorization header', () {
      for (final url in [
        'https://me@mail.com:p:w@dav.example.com/dav/a.yaml',
        'https://me%40mail.com:p%3Aw@dav.example.com/dav/a.yaml',
      ]) {
        final target = downloadTarget(url);

        expect(target.uri.toString(), 'https://dav.example.com/dav/a.yaml');
        expect(
          target.headers[HttpHeaders.authorizationHeader],
          'Basic ${base64.encode(utf8.encode('me@mail.com:p:w'))}',
        );
      }
    });
  });

  group('decompressUnlabeled', () {
    final yaml = utf8.encode('proxies: []\n');

    test('inflates a gzip or zlib body that arrived unlabeled', () {
      for (final codec in [gzip, zlib]) {
        final body = Uint8List.fromList(codec.encode(yaml));

        expect(decompressUnlabeled(body), yaml);
      }
    });

    test('leaves a plain body untouched', () {
      final body = Uint8List.fromList(yaml);

      expect(decompressUnlabeled(body), same(body));
    });

    test('distinguishes a truncated gzip header from empty data', () {
      final truncated = Uint8List.fromList([0x1f, 0x8b, 0x08, 0]);
      expect(decompressUnlabeled(truncated), same(truncated));
      expect(decompressUnlabeled(Uint8List.fromList(gzip.encode([]))), isEmpty);
    });

    test('keeps a body that only starts like gzip', () {
      final body = Uint8List.fromList([0x1f, 0x8b, 1, 2, 3]);

      expect(decompressUnlabeled(body), same(body));
    });
  });

  testWidgets('a stalled download fails at the shared download deadline', (
    tester,
  ) async {
    late final Future<Response<String>> pending;
    HttpOverrides.runZoned(() {
      pending = Request().getTextResponseForUrl('http://127.0.0.1/stalled');
    }, createHttpClient: (_) => _StalledHttpClient());
    var settled = false;
    final outcome = expectLater(
      pending.whenComplete(() => settled = true),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.receiveTimeout,
        ),
      ),
    );

    await tester.pump(downloadTimeoutDuration - const Duration(seconds: 1));
    expect(settled, isFalse);
    await tester.pump(const Duration(seconds: 1));
    await outcome;
  });
}
