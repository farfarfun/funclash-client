import 'dart:convert';

import 'package:funclash/common/boot_record.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/common/constant.dart';
import 'package:funclash/common/preferences.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/remote/panel_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/store_fixture.dart';

const _sharedState = SharedState(
  stopTip: 'stop',
  startTip: 'start',
  localNetworkTip: 'local',
  currentProfileName: 'profile',
  stopText: 'stopped',
  onlyStatisticsProxy: true,
  crashlytics: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late SharedPreferences store;

  setUp(() async {
    database = storeFixture();
    store = await SharedPreferences.getInstance();
    await store.clear();
  });

  group('version', () {
    test('defaults to 0 when never written', () async {
      expect(await preferences.getVersion(), 0);
    });

    test('round-trips a written version', () async {
      await preferences.setVersion(7);

      expect(await preferences.getVersion(), 7);
    });
  });

  group('config', () {
    test('getConfig returns null when nothing is stored', () async {
      expect(await preferences.getConfig(), isNull);
    });

    test('saveConfig then getConfig round-trips the model', () async {
      const config = Config(
        themeProps: defaultThemeProps,
        currentProfileId: 42,
        excludeSSIDs: ['home'],
      );

      await database.profilesDao.put(Profile.normal(id: 42));
      await database.resumeSubscriptions(42);
      await store.setString(configKey, jsonEncode(config));
      final legacy = await preferences.getConfig();
      await preferences.migrateSettings(legacy!);
      final ui = jsonDecode(store.getString(configKey)!) as Map;
      expect(ui['settingsVersion'], 1);
      expect(ui.keys, isNot(contains('currentProfileId')));
      expect(ui.keys, isNot(contains('networkProps')));
      expect(ui.keys, isNot(contains('davProps')));
      expect(ui.keys, isNot(contains('vpnProps')));
      expect(ui.keys, isNot(contains('excludeSSIDs')));
      expect(ui.keys, isNot(contains('patchClashConfig')));
      expect(await preferences.saveConfig(config), isTrue);
      final restored = await preferences.getConfig();

      expect(restored, isNotNull);
      expect(restored!.currentProfileId, 42);
      expect(restored.excludeSSIDs, ['home']);
    });

    test('getConfigMap returns null for malformed JSON', () async {
      await store.setString(configKey, 'not-json');

      expect(await preferences.getConfigMap(), isNull);
    });

    test('getConfigMap returns null when the payload is not a map', () async {
      await store.setString(configKey, '123');

      expect(await preferences.getConfigMap(), isNull);
    });
  });

  group('clash config', () {
    test('getClashConfigMap returns null when nothing is stored', () async {
      expect(await preferences.getClashConfigMap(), isNull);
    });

    test('getClashConfigMap decodes a stored map', () async {
      await store.setString(clashConfigKey, json.encode({'mode': 'rule'}));

      expect(await preferences.getClashConfigMap(), {'mode': 'rule'});
    });

    test('getClashConfigMap returns null for malformed JSON', () async {
      await store.setString(clashConfigKey, '{oops');

      expect(await preferences.getClashConfigMap(), isNull);
    });

    test('clearClashConfig removes only the clash config entry', () async {
      await store.setString(clashConfigKey, json.encode({'mode': 'rule'}));
      await preferences.setVersion(3);

      await preferences.clearClashConfig();

      expect(await preferences.getClashConfigMap(), isNull);
      expect(await preferences.getVersion(), 3);
    });
  });

  test('saveShareState writes the encoded shared state', () async {
    await preferences.saveShareState(_sharedState);

    final raw = store.getString('sharedState');
    expect(raw, isNotNull);
    expect(
      SharedState.fromJson(json.decode(raw!) as Map<String, Object?>),
      _sharedState,
    );
  });

  test('clearPreferences removes the saved version and config', () async {
    await preferences.setVersion(9);
    await preferences.saveConfig(const Config(themeProps: defaultThemeProps));

    await preferences.clearPreferences();

    expect(await preferences.getVersion(), 0);
    expect(await preferences.getConfig(), isNull);
  });

  test('isInit resolves true once shared preferences are available', () async {
    expect(await preferences.isInit, isTrue);
  });

  group('boot record', () {
    test('getBootRecord returns null when nothing is stored', () async {
      expect(await preferences.getBootRecord(), isNull);
    });

    test('saveBootRecord then getBootRecord round-trips the record', () async {
      const record = BootRecord(
        stage: BootStage.starting,
        profileId: 5,
        startedAt: 111,
        failureCount: 1,
        lastFailedProfileId: 4,
        handledExitAt: 99,
      );

      await preferences.saveBootRecord(record);

      expect(await preferences.getBootRecord(), record);
    });

    test('getBootRecord survives a corrupt entry', () async {
      await store.setString(bootRecordKey, 'not json');

      expect(await preferences.getBootRecord(), isNull);
    });
  });

  group('panel settings', () {
    test('getPanelSettings returns null when nothing is stored', () async {
      expect(await preferences.getPanelSettings(), isNull);
    });

    test('savePanelSettings then getPanelSettings round-trips them', () async {
      final settings = PanelSettings.fresh(enabled: true, allowLan: true);

      await preferences.savePanelSettings(settings);

      expect(await preferences.getPanelSettings(), settings);
    });

    test('getPanelSettings survives a corrupt entry', () async {
      await store.setString(panelSettingsKey, 'not json');

      expect(await preferences.getPanelSettings(), isNull);
    });

    test('getPanelSettings reads a stored non-map as nothing', () async {
      await store.setString(panelSettingsKey, '"text"');

      expect(await preferences.getPanelSettings(), isNull);
    });
  });
}
