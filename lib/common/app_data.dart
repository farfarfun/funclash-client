import 'package:funclash/common/common.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/enum/enum.dart';
import 'package:path/path.dart' show join;

Future<void> clearAppData() async {
  await preferences.clearPreferences();
  try {
    await database.close();
  } catch (error) {
    commonPrint.log(
      'close database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  final db = await appPath.databasePath;
  for (final suffix in ['', '-wal', '-shm', '-journal']) {
    await safeDeletePath('$db$suffix');
  }
  await safeDeletePath(join(await appPath.homeDirPath, '.database.sqlite.recovery'));
  await safeDeletePath(await appPath.settingsPath);
  await safeDeletePath(await appPath.settingsKeyPath);
  await safeDeletePath(await appPath.profilesPath);
}
