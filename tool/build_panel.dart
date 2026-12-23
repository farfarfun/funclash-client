import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:funclash/remote/panel_version.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

const panelBundlePath = 'assets/panel/panel.zip';

String get panelVersion =>
    (loadYaml(File('pubspec.yaml').readAsStringSync())['version'] as String)
        .split('+')
        .first;

Future<void> buildPanelBundle() async {
  final build = await Process.start(
    'flutter',
    ['build', 'web', '--release', '--wasm', '--no-web-resources-cdn', '--dart-define=DESKTOP_PANEL=true'],
    workingDirectory: 'controller',
    mode: ProcessStartMode.inheritStdio,
    runInShell: Platform.isWindows,
  );
  if (await build.exitCode != 0) throw StateError('The Web panel build failed');
  final api = await Process.start(
    'bash',
    ['../funclash-api/profile/web/build.sh', 'controller/build/web'],
    mode: ProcessStartMode.inheritStdio,
  );
  if (await api.exitCode != 0) throw StateError('The Web API build failed');
  File('controller/build/web/LICENSE').writeAsStringSync(
    File('controller/NOTICE').readAsStringSync() +
        File('controller/LICENSE').readAsStringSync(),
  );
  await archivePanelBundle(
    Directory('controller/build/web'),
    panelBundlePath,
    version: panelVersion,
  );
}

Future<void> archivePanelBundle(
  Directory root,
  String outputPath, {
  required String version,
}) async {
  for (final file in root.listSync(recursive: true).whereType<File>()) {
    if (file.path.endsWith('.symbols') || file.path.endsWith('.map')) {
      file.deleteSync();
    }
  }
  File(
    p.join(root.path, '.funclash-panel'),
  ).writeAsStringSync(panelBuildVersion(version));
  File(outputPath).parent.createSync(recursive: true);
  final encoder = ZipFileEncoder();
  await encoder.zipDirectory(
    root,
    filename: outputPath,
    filter: (entry, _) => entry is Directory
        ? ZipFileOperation.skip
        : ZipFileOperation.include,
    level: DeflateLevel.bestCompression,
  );
}

void stagePanelBundle(String archivePath) {
  final file = File(archivePath);
  final archive = ZipDecoder().decodeBytes(file.readAsBytesSync());
  final stamp = archive.findFile('.funclash-panel');
  if (archive.findFile('index.html') == null ||
      stamp == null ||
      String.fromCharCodes(stamp.readBytes() ?? []).trim() !=
          panelBuildVersion(panelVersion)) {
    throw StateError(
      'The panel archive must match application version $panelVersion',
    );
  }
  if (p.absolute(archivePath) != p.absolute(panelBundlePath)) {
    File(panelBundlePath).parent.createSync(recursive: true);
    file.copySync(panelBundlePath);
  }
}

Future<void> main() => buildPanelBundle();
