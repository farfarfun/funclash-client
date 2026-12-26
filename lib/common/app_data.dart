import 'package:funclash/common/app_data_native.dart'
    if (dart.library.js_interop) 'package:funclash/common/app_data_web.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/plugins/service.dart';

Future<void> clearAppData() async {
  if (system.isWeb) throw UnsupportedError('Clear data on the host');
  await service?.stopForReset();
  try {
    await database.close();
  } catch (error) {
    commonPrint.log(
      'close database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  await preferences.clearPreferences();
  await clearManagedFiles(await appPath.homeDirPath);
}
