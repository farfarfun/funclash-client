import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/plugins/app.dart';
import 'package:path/path.dart' as p;

Future<String> _digest(String path) async =>
    'sha256:${await sha256.bind(File(path).openRead()).single}';

class UpdateTransfer {
  UpdateTransfer(this.asset, {String? tempRoot}) : _root = tempRoot;

  final UpdateAsset asset;
  final String? _root;
  Directory? _directory;
  File? _verified;
  bool _busy = false;
  bool _disposed = false;

  Future<void> download(
    Dio client,
    CancelToken cancel,
    ProgressCallback progress,
  ) async {
    if (_disposed || _busy) throw StateError('Inactive transfer');
    _busy = true;
    _verified = null;
    try {
      if (asset.name != p.basename(asset.name) || asset.name == '..' || asset.name == '.') {
        throw const FormatException('Invalid file name');
      }
      _directory ??= await Directory(_root ?? await appPath.tempPath)
          .createTemp('funclash-update-');
      final file = File(p.join(_directory!.path, asset.name));
      var offset = await file.exists() ? await file.length() : 0;
      if (cancel.isCancelled) throw cancel.cancelError!;
      if (offset == asset.size && offset > 0) {
        if (await compute(_digest, file.path) == asset.digest) {
          if (cancel.isCancelled) throw cancel.cancelError!;
          progress(offset, asset.size);
          _verified = file;
          return;
        }
        await file.safeDelete();
        offset = 0;
      } else if (offset > asset.size) {
        await file.safeDelete();
        offset = 0;
      }
      final response = await client.get<ResponseBody>(
        asset.url,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: downloadStallDuration,
          headers: {
            'Accept-Encoding': 'identity',
            if (offset > 0) 'Range': 'bytes=$offset-',
          },
        ),
        cancelToken: cancel,
      );
      final stream = response.data!.stream;
      if (response.statusCode == 200) {
        offset = 0;
      } else if (response.statusCode != 206 ||
          response.headers.value('content-range') !=
              'bytes $offset-${asset.size - 1}/${asset.size}') {
        await stream.listen(null).cancel();
        await file.safeDelete();
        throw const FormatException('Content-Range');
      }
      final sink = file.openWrite(mode: offset > 0 ? FileMode.append : FileMode.write);
      try {
        await sink.addStream(stream.timeout(downloadStallDuration).map((bytes) {
          if (cancel.isCancelled) throw cancel.cancelError!;
          offset += bytes.length;
          if (offset > asset.size) throw const FormatException('Size');
          progress(offset, asset.size);
          return bytes;
        }));
      } finally {
        await sink.close();
      }
      if (offset != asset.size) throw const FormatException('Incomplete');
      if (await compute(_digest, file.path) != asset.digest) {
        await file.safeDelete();
        throw const FormatException('SHA-256');
      }
      if (cancel.isCancelled) throw cancel.cancelError!;
      _verified = file;
    } finally {
      _busy = false;
      if (_disposed) await dispose();
    }
  }

  Future<bool> save() async {
    final source = _verified;
    if (_disposed || _busy || source == null) throw StateError('Unverified');
    _busy = true;
    try {
      if (system.isAndroid) {
        return await app!.saveUpdate(source.path);
      }
      final dir = await FilePicker.getDirectoryPath(
        initialDirectory: await appPath.downloadDirPath,
      );
      if (dir == null || _disposed) return false;
      final target = File(p.join(dir, asset.name));
      if (await target.exists()) {
        throw MessageException(currentAppLocalizations.existsTip(asset.name));
      }
      await target.create(exclusive: true);
      try {
        final staging = await Directory(dir).createTemp('.funclash-');
        try {
          final file = await source.copy(p.join(staging.path, asset.name));
          await file.rename(target.path);
        } finally {
          await staging.delete(recursive: true);
        }
      } catch (_) {
        await target.safeDelete();
        rethrow;
      }
      return true;
    } finally {
      _busy = false;
      if (_disposed) await dispose();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    if (!_busy && _directory != null) {
      final dir = _directory!;
      _directory = null;
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } on FileSystemException {
        commonPrint.log('Unable to remove temporary update', logLevel: LogLevel.warning);
      }
    }
  }
}
