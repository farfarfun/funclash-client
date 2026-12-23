import 'package:funclash/common/common.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/enum/enum.dart';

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
  await safeDeletePath(await appPath.databasePath);
  await safeDeletePath(await appPath.settingsPath);
  await safeDeletePath(await appPath.settingsKeyPath);
  await safeDeletePath(await appPath.profilesPath);
}
