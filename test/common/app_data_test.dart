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
    home = Directory.systemTemp.createTempSync('funclash-app-data-');
    AppPath.supportDirectory = () async => home.path;
    AppPath.temporaryDirectory = () async => home.path;
    AppPath.cacheDirectory = () async => home.path;
    AppPath.downloadDirectory = () async => home.path;
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  test('clears what a startup failure left behind without the Core', () async {
    SharedPreferences.setMockInitialValues({});
    await preferences.setVersion(7);
    final databaseFile = File(await appPath.databasePath)
      ..writeAsStringSync('not a database');
    final profilesDir = Directory(join(await appPath.profilesPath, '1'))
      ..createSync(recursive: true);
    final journal = Directory(join(home.path, '.database.sqlite.recovery'))..createSync();
    final broken = db.Database(databaseFile.path);
    db.database = broken;
    await expectLater(broken.profilesDao.query().get(), throwsA(anything));

    await clearAppData();

    expect(await preferences.getVersion(), 0);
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
}
