import 'dart:typed_data';

import 'package:flutter/painting.dart';

Never _unsupported() =>
    throw UnsupportedError('Host files are unavailable to the panel');

ImageProvider pathImage(String path) => _unsupported();
Future<bool> pathExists(String path) async => false;
Future<void> safeWritePathAsString(String path, String content) async =>
    _unsupported();
Future<void> safeWritePathAsBytes(
  String path,
  List<int> bytes, {
  bool flush = false,
}) async => _unsupported();
Future<void> writePathAtomically(
  String path,
  Future<void> Function(String) write,
) async => _unsupported();
Future<void> writePathAsStringAtomically(String path, String content) async =>
    _unsupported();
Future<void> safeCopyPath(String path, String newPath) async => _unsupported();
Future<void> renamePath(String path, String newPath) async => _unsupported();
void movePathSync(String path, String newPath) => _unsupported();
Future<Uint8List> readPathAsBytes(String path) async => _unsupported();
Future<Uint8List> readPathAsBytesOrEmpty(String path) async => Uint8List(0);
Future<Uint8List?> readPathAsBytesOrNull(String path) async => null;
Future<String> readPathAsStringOrEmpty(String path) async => '';
Future<List<int>?> readPathHead(String path, int length) async => null;
Future<({int size, DateTime? lastModified})?> readPathStat(String path) async =>
    null;
Future<bool> isPathAgeEncrypted(String path) async => _unsupported();
Future<void> ensurePathDir(String path) async => _unsupported();
List<({String path, bool isDirectory})> listPathEntriesSync(String path) =>
    _unsupported();
Future<void> safeDeletePath(String path) async => _unsupported();
