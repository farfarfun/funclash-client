import 'dart:io';

import 'package:funclash/common/app_data.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/database/database.dart' as db;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    home = Directory.systemTemp.createTempSync('funclash-app-data-');
    AppPath.supportDirectory = () async => home.path;
    AppPath.temporaryDirectory = () async => home.path;
    AppPath.cacheDirectory = () async => home.path;
    AppPath.downloadDirectory = () async => home.path;
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() async {
    await (await preferences.sharedPreferencesCompleter.future)!.clear();
    await preferences.setVersion(7);
    db.database = db.Database(':memory:');
  });

  tearDown(() async {
    await db.database.close();
    for (final entry in home.listSync(followLinks: false)) {
      entry.deleteSync(recursive: true);
    }
  });

  File sample(String name) {
    final path = joinAll([home.path, ...name.split('/')]);
    return File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('private.example');
  }

  test('clears what a startup failure left behind without the Core', () async {
    final store = (await preferences.sharedPreferencesCompleter.future)!;
    const proxy = ['linux', '7890', 'gnome'];
    const dns = '{"service":"Wi-Fi","servers":["1.1.1.1"]}';
    await store.setStringList(systemProxyRecordKey, proxy);
    await store.setString(systemDnsRecordKey, dns);
    await store.setString(panelSettingsKey, 'expired token');
    final databaseFile = File(await appPath.databasePath)
      ..writeAsStringSync('not a database');
    final profilesDir = Directory(join(await appPath.profilesPath, '1'))
      ..createSync(recursive: true);
    final journal = Directory(join(home.path, '.database.sqlite.recovery'))..createSync();
    final broken = db.Database(databaseFile.path);
    db.database = broken;
    await expectLater(broken.profilesDao.query().get(), throwsA(anything));

    await clearAppData();

    await store.reload();
    expect(await preferences.getVersion(), 0);
    expect(store.getKeys(), {systemProxyRecordKey, systemDnsRecordKey});
    expect(store.getStringList(systemProxyRecordKey), proxy);
    expect(store.getString(systemDnsRecordKey), dns);
    expect(
      databaseFile.existsSync(),
      isFalse,
      reason:
          'a database that failed to open rethrows from close, and it is '
          'the file most likely to be why startup failed',
    );
    expect(profilesDir.parent.existsSync(), isFalse);
    expect(journal.existsSync(), isFalse);
  });

  test('removes managed data and leaves neighbouring user files', () async {
    const key = '0123456789abcdef0123456789abcdef';
    final managed = [
      'database.sqlite-wal',
      'database.sqlite-mj123456978',
      '.database.sqlite.recovery/12/plan',
      '.database.sqlite.conflict-12/0.old',
      'settings.sqlite',
      'settings.sqlite-journal',
      'settings.sqlite-shm',
      'settings.key',
      'config.yaml',
      'config.yaml.pending',
      'config.yaml.pending.123.tmp',
      'shared_preferences.json.45.tmp',
      'profiles/1.yaml',
      'profiles/providers/1/rules/cache',
      'scripts/42.js',
      'providers/rules/$key',
      'providers/rules/$key.new',
      'providers/rules/$key.mrs',
      'providers/rules/$key.new.mrs',
      'traffic-v1/settings',
      'traffic-v1/.pending',
      'traffic-v1/0.json',
      'traffic-v1/20813.json',
      'traffic-v1/20811.corrupt-0',
    ].map(sample).toList();
    final personal = [
      'config.yaml.bak',
      'shared_preferences.json',
      'settings.sqlite.old',
      'profiles/work.yaml',
      'profiles/providers/notes.txt',
      'scripts/helper.js',
      'scripts/42.js.bak',
      'providers/rules/$key.txt',
      'providers/rules/saved.mrs',
      'traffic-v1/other.json',
      'traffic-v1/0001.json',
      'traffic-v1/1.json.bak',
      'notes/traffic-v1/settings',
    ].map(sample).toList();

    await clearAppData();
    await clearAppData();

    for (final file in managed) {
      expect(file.existsSync(), isFalse, reason: file.path);
    }
    for (final file in personal) {
      expect(file.readAsStringSync(), 'private.example', reason: file.path);
    }
  });

  test('reports an unexpected directory instead of deleting its contents', () async {
    final personal = sample('config.yaml/private.txt');
    await expectLater(clearAppData(), throwsA(isA<FileSystemException>()));
    expect(personal.existsSync(), isTrue);
  });

  test('never follows a link through a managed directory', () async {
    final personal = sample('elsewhere/rules/0123456789abcdef0123456789abcdef');
    Link(join(home.path, 'providers')).createSync(personal.parent.parent.path);
    await expectLater(clearAppData(), throwsA(isA<FileSystemException>()));
    expect(personal.existsSync(), isTrue);
  }, skip: Platform.isWindows);
}
