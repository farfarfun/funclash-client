import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/state.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;

class Request {
  late final Dio dio;
  late final Dio _clashDio;
  String? userAgent;

  ProviderReader? _read;

  void attach(ProviderReader read) {
    _read = read;
  }

  Request() {
    dio = Dio(BaseOptions(headers: {'User-Agent': browserUa}));
    _clashDio = Dio();
    final adapter = proxiedHttpClientAdapter(
      reader: () => _read,
      userAgent: () => globalState.ua,
    );
    if (adapter != null) {
      _clashDio.httpClientAdapter = adapter;
    }
  }

  Future<Response<T>> _download<T>(String url, ResponseType responseType) {
    final target = downloadTarget(url);
    final cancelToken = CancelToken();
    return _clashDio
        .getUri<T>(
          target.uri,
          options: Options(responseType: responseType, headers: target.headers),
          cancelToken: cancelToken,
        )
        .timeout(
          downloadTimeoutDuration,
          onTimeout: () {
            cancelToken.cancel();
            throw DioException.receiveTimeout(
              timeout: downloadTimeoutDuration,
              requestOptions: RequestOptions(path: url),
            );
          },
        );
  }

  /// Stalls out rather than timing out: megabytes over a slow link are fine.
  Future<Uint8List> getLargeFile(
    String url, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final target = downloadTarget(url);
    final response = await _clashDio.getUri<Uint8List>(
      target.uri,
      options: Options(
        responseType: ResponseType.bytes,
        headers: target.headers,
        receiveTimeout: downloadStallDuration,
      ),
      onReceiveProgress: onProgress,
      cancelToken: cancelToken,
    );
    return response.data ?? Uint8List(0);
  }

  Future<Response<Uint8List>> getFileResponseForUrl(String url) async {
    try {
      return await _download<Uint8List>(url, ResponseType.bytes);
    } catch (e) {
      commonPrint.log(
        'getFileResponseForUrl error ${compactError(e)}',
        logLevel: LogLevel.warning,
      );
      rethrow;
    }
  }

  Future<Response<String>> getTextResponseForUrl(String url) async {
    try {
      return await _download<String>(url, ResponseType.plain);
    } catch (e) {
      commonPrint.log(
        'getTextResponseForUrl error ${compactError(e)}',
        logLevel: LogLevel.warning,
      );
      rethrow;
    }
  }

  /// Null when this build is current; throws when GitHub cannot be asked.
  Future<Map<String, dynamic>?> checkForUpdate() async {
    final release = await latestRelease();
    return newerStableRelease(release, globalState.packageInfo.version)
        ? release
        : null;
  }

  Future<Uint8List> downloadUpdate(
    UpdateAsset asset,
    CancelToken cancel,
    ProgressCallback progress,
  ) async {
    final response = await dio.get<Uint8List>(
      asset.url,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: downloadStallDuration,
      ),
      cancelToken: cancel,
      onReceiveProgress: (received, _) {
        if (received > asset.size) {
          cancel.cancel('oversized');
          return;
        }
        progress(received, asset.size);
      },
    );
    final bytes = response.data;
    if (bytes == null ||
        bytes.length != asset.size ||
        await compute(_checksum, bytes) != asset.digest) {
      throw const FormatException('SHA-256');
    }
    if (cancel.isCancelled) throw cancel.cancelError!;
    return bytes;
  }

  /// The release page redirect still answers once the hourly API quota is spent.
  @visibleForTesting
  Future<Map<String, dynamic>> latestRelease() async {
    try {
      final response = await dio.get<Map<String, dynamic>>(
        'https://api.github.com/repos/$repository/releases/latest',
        options: Options(responseType: ResponseType.json),
      );
      return response.data!;
    } on DioException catch (error) {
      commonPrint.log(
        'latest release API failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
    final response = await dio.get<void>(
      'https://github.com/$repository/releases/latest',
      options: Options(
        followRedirects: false,
        validateStatus: (status) => status != null && status < 400,
      ),
    );
    final location = response.headers.value('location');
    final segments = Uri.tryParse(location ?? '')?.pathSegments ?? const [];
    final tagIndex = segments.indexOf('tag') + 1;
    if (tagIndex == 0 || tagIndex >= segments.length) {
      throw FormatException('No release tag in the redirect', location);
    }
    return {'tag_name': segments[tagIndex]};
  }
}

final request = Request();

/// Some subscription servers send a gzip or zlib body without saying so in
/// Content-Encoding, which is the only signal an HTTP client decompresses on.
Uint8List decompressUnlabeled(Uint8List bytes) {
  final inflate = switch (bytes) {
    [0x1f, 0x8b, ...] => () => const GZipDecoder().decodeBytes(bytes),
    [0x78, final flags, ...] when (0x78 << 8 | flags) % 31 == 0 =>
      () => const ZLibDecoder().decodeBytes(bytes),
    _ => null,
  };
  if (inflate == null) {
    return bytes;
  }
  try {
    return inflate();
  } on FormatException {
    return bytes;
  }
}

/// dart:io turns [Uri.userInfo] into Basic credentials still percent-encoded.
@visibleForTesting
({Uri uri, Map<String, Object> headers}) downloadTarget(String url) {
  final uri = url.webUri ?? Uri.parse(url);
  if (uri.userInfo.isEmpty) {
    return (uri: uri, headers: const {});
  }
  final credentials = uri.userInfo.split(':').map(_decodeUserInfo).join(':');
  return (
    uri: uri.replace(userInfo: ''),
    headers: {
      'authorization': 'Basic ${base64.encode(utf8.encode(credentials))}',
    },
  );
}

String _decodeUserInfo(String value) {
  try {
    return Uri.decodeComponent(value);
  } on ArgumentError {
    return value;
  }
}

String? getFileNameForDisposition(String? disposition) {
  if (disposition == null) return null;
  final parameters = _headerParameters(disposition);
  final encoded = parameters['filename*']?.split("''") ?? const [];
  if (encoded.length >= 2) {
    return Uri.decodeComponent(encoded[1]);
  }
  return parameters['filename'];
}

/// `HeaderValue.parse` without dart:io: a quoted value may hold the separator.
Map<String, String> _headerParameters(String header) {
  final parameters = <String, String>{};
  for (final part in _splitUnquoted(header, ';').skip(1)) {
    final separator = part.indexOf('=');
    if (separator < 0) {
      continue;
    }
    final name = part.substring(0, separator).trim().toLowerCase();
    parameters[name] = _unquote(part.substring(separator + 1).trim());
  }
  return parameters;
}

List<String> _splitUnquoted(String value, String separator) {
  final parts = <String>[];
  var start = 0;
  var quoted = false;
  for (var index = 0; index < value.length; index++) {
    final char = value[index];
    if (char == '"') {
      quoted = !quoted;
    } else if (quoted && char == r'\') {
      index++;
    } else if (!quoted && char == separator) {
      parts.add(value.substring(start, index));
      start = index + 1;
    }
  }
  parts.add(value.substring(start));
  return parts;
}

String _unquote(String value) {
  if (value.length < 2 || !value.startsWith('"') || !value.endsWith('"')) {
    return value;
  }
  final body = value.substring(1, value.length - 1);
  final unescaped = StringBuffer();
  for (var index = 0; index < body.length; index++) {
    if (body[index] == r'\' && index + 1 < body.length) {
      index++;
    }
    unescaped.write(body[index]);
  }
  return unescaped.toString();
}

String _checksum(Uint8List bytes) => 'sha256:${sha256.convert(bytes)}';

bool newerStableRelease(Map<String, dynamic> release, String current) {
  final tag = release['tag_name'];
  return tag is String &&
      RegExp(r'^v[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}$').hasMatch(tag) &&
      release['draft'] != true &&
      release['prerelease'] != true &&
      compareVersions(tag.substring(1), current) > 0;
}

typedef UpdateAsset = ({String name, String url, String digest, int size});

UpdateAsset? updateAsset(Map<String, dynamic> release, String abi) {
  final suffix = switch (abi) {
    'android_arm' => 'android-native-arm.apk',
    'android_arm64' => 'android-native-arm64.apk',
    'android_x64' => 'android-native-x64.apk',
    'windows_x64' => 'windows-native-x64.zip',
    'macos_arm64' => 'macos-native-arm64.dmg',
    'macos_x64' => 'macos-native-x64.dmg',
    'linux_arm64' => 'linux-native-arm64.tar.gz',
    'linux_x64' => 'linux-native-x64.tar.gz',
    _ => null,
  };
  final assets = release['assets'];
  if (suffix == null || assets is! List ||
      !newerStableRelease(release, '0.0.0')) return null;
  final tag = release['tag_name'] as String;
  final name = 'FunClash-${tag.substring(1)}-$suffix';
  final url = 'https://github.com/$repository/releases/download/$tag/$name';
  for (final asset in assets.whereType<Map>()) {
    final digest = asset['digest'];
    final size = asset['size'];
    if (asset['name'] == name &&
        asset['browser_download_url'] == url &&
        asset['state'] == 'uploaded' &&
        digest is String &&
        RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest) &&
        size is int && size > 0 && size <= 256 * 1024 * 1024) {
      return (name: name, url: url, digest: digest, size: size);
    }
  }
  return null;
}
