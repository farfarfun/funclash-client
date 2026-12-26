import 'dart:async';
import 'dart:convert';

import 'package:funclash/common/boot_record.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/common/system_dns.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/remote/panel_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Preferences {
  static Preferences? _instance;
  Completer<SharedPreferences?> sharedPreferencesCompleter = Completer();

  Future<bool> get isInit async =>
      await sharedPreferencesCompleter.future != null;

  Preferences._internal() {
    SharedPreferences.getInstance()
        .then((value) => sharedPreferencesCompleter.complete(value))
        .onError((_, _) => sharedPreferencesCompleter.complete(null));
  }

  factory Preferences() {
    _instance ??= Preferences._internal();
    return _instance!;
  }

  Future<int> getVersion() async {
    final preferences = await sharedPreferencesCompleter.future;
    return preferences?.getInt('version') ?? 0;
  }

  Future<void> setVersion(int version) async {
    final preferences = await sharedPreferencesCompleter.future;
    await preferences?.setInt('version', version);
  }

  Future<void> saveShareState(SharedState shareState) async {
    final preferences = await sharedPreferencesCompleter.future;
    await preferences?.setString('sharedState', json.encode(shareState));
  }

  Future<Map<String, Object?>?> getConfigMap() async {
    final preferences = await sharedPreferencesCompleter.future;
    final raw = preferences?.getString(configKey);
    if (raw == null) return null;
    final Map<String, dynamic> ui;
    try {
      ui = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (ui.remove('settingsVersion') != 1) return ui;
    final settings = await database.loadSettings();
    ui['appSettingProps'] = {
      if (ui['appSettingProps'] case final Map app) ...app.cast<String, dynamic>(),
      'checkCertificate': settings.remove('checkCertificate'),
    };
    return {...ui, ...settings};
  }

  Future<void> migrateSettings(Config config) async {
    final store = await sharedPreferencesCompleter.future;
    final raw = store?.getString(configKey);
    if (raw == null) return;
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (data is Map && !data.containsKey('settingsVersion') && !await saveConfig(config)) {
      throw StateError('Cannot migrate settings');
    }
  }

  Future<Map<String, Object?>?> getClashConfigMap() async {
    try {
      final preferences = await sharedPreferencesCompleter.future;
      final clashConfigString = preferences?.getString(clashConfigKey);
      if (clashConfigString == null) return null;
      return json.decode(clashConfigString);
    } catch (e) {
      commonPrint.log(
        'getClashConfigMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> clearClashConfig() async {
    try {
      final preferences = await sharedPreferencesCompleter.future;
      await preferences?.remove(clashConfigKey);
      return;
    } catch (e) {
      commonPrint.log(
        'clearClashConfig error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return;
    }
  }

  Future<Config?> getConfig() async {
    final configMap = await getConfigMap();
    if (configMap == null) {
      return null;
    }
    return Config.fromJson(configMap);
  }

  Future<bool> saveConfig(Config config) async {
    final preferences = await sharedPreferencesCompleter.future;
    if (preferences == null) return false;
    await database.saveSettings(config);
    return preferences.setString(configKey, jsonEncode({
      'settingsVersion': 1,
      'appSettingProps': config.appSettingProps.toJson()..remove('checkCertificate'),
      'windowProps': config.windowProps,
      'themeProps': config.themeProps,
      'hotKeyActions': config.hotKeyActions,
      'proxiesStyleProps': config.proxiesStyleProps,
    }));
  }

  Future<SystemDnsRecord?> getSystemDnsRecord() async {
    try {
      final sharedPreferencesIns = await sharedPreferencesCompleter.future;
      final raw = sharedPreferencesIns?.getString(systemDnsRecordKey);
      if (raw == null) {
        return null;
      }
      return SystemDnsRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getSystemDnsRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> saveSystemDnsRecord(SystemDnsRecord record) async {
    final sharedPreferencesIns = await sharedPreferencesCompleter.future;
    await sharedPreferencesIns?.setString(
      systemDnsRecordKey,
      json.encode(record),
    );
  }

  Future<void> clearSystemDnsRecord() async {
    final sharedPreferencesIns = await sharedPreferencesCompleter.future;
    await sharedPreferencesIns?.remove(systemDnsRecordKey);
  }

  Future<BootRecord?> getBootRecord() async {
    try {
      final sharedPreferencesIns = await sharedPreferencesCompleter.future;
      final raw = sharedPreferencesIns?.getString(bootRecordKey);
      if (raw == null) {
        return null;
      }
      return BootRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getBootRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> saveBootRecord(BootRecord record) async {
    final sharedPreferencesIns = await sharedPreferencesCompleter.future;
    await sharedPreferencesIns?.setString(bootRecordKey, json.encode(record));
  }

  Future<PanelSettings?> getPanelSettings() async {
    try {
      final sharedPreferencesIns = await sharedPreferencesCompleter.future;
      final raw = sharedPreferencesIns?.getString(panelSettingsKey);
      if (raw == null) {
        return null;
      }
      return PanelSettings.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getPanelSettings error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> savePanelSettings(PanelSettings settings) async {
    final sharedPreferencesIns = await sharedPreferencesCompleter.future;
    final saved = await sharedPreferencesIns?.setString(
      panelSettingsKey,
      json.encode(settings),
    );
    if (saved != true) {
      throw StateError('Could not persist remote panel settings');
    }
  }

  Future<void> clearPreferences() async {
    final store = await sharedPreferencesCompleter.future;
    if (store == null) throw StateError('Preferences unavailable');
    for (final key in store.getKeys()) {
      if (key == systemProxyRecordKey || key == systemDnsRecordKey) continue;
      if (!await store.remove(key)) {
        throw StateError('Could not remove preference $key');
      }
    }
  }
}

final preferences = Preferences();
