import 'dart:io';

import 'package:path/path.dart' show basename;

final _files = RegExp(
  r'^(?:(?:database|settings)\.sqlite(?:-wal|-shm|-journal|-mj[0-9A-F]{6}9[0-9A-F]{2})?|settings\.key'
  r'|config\.yaml(?:\.pending)?(?:\.\d+\.tmp)?'
  r'|shared_preferences\.json\.\d+\.tmp'
  r'|profiles/[1-9]\d*\.yaml|scripts/[1-9]\d*\.js'
  r'|providers/rules/[a-fA-F0-9]{32}(?:\.new)?(?:\.mrs)?'
  r'|traffic-v1/(?:settings|\.pending|(?:0|[1-9]\d*)\.(?:json|corrupt-\d+)))$',
);

final _containers = RegExp(
  r'^(?:profiles(?:/providers|/[1-9]\d*)?|scripts|providers(?:/rules)?'
  r'|traffic-v1|\.database\.sqlite\.recovery)$',
);

final _privateTrees = RegExp(
  r'^(?:profiles/providers/[1-9]\d*|\.database\.sqlite\.(?:recovery/|conflict-)\d+)$',
);

Future<void> clearManagedFiles(String home) async {
  Future<void> prune(Directory directory, String prefix) async {
    await for (final entry in directory.list(followLinks: false)) {
      final name = '$prefix${basename(entry.path)}';
      if (_files.hasMatch(name)) {
        if (entry is! File) throw FileSystemException('Expected a file', entry.path);
        await entry.delete();
      } else if (_containers.hasMatch(name)) {
        if (entry is! Directory) throw FileSystemException('Expected a directory', entry.path);
        await prune(entry, '$name/');
      } else if (_privateTrees.hasMatch(name)) {
        if (entry is! Directory) throw FileSystemException('Expected a directory', entry.path);
        await entry.delete(recursive: true);
      }
    }
    if (prefix.isNotEmpty && await directory.list(followLinks: false).isEmpty) {
      await directory.delete();
    }
  }

  await prune(Directory(home), '');
}
