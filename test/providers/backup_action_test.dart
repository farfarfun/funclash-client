import 'dart:convert';
import 'dart:io';

import '../helpers/store_fixture.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/action.dart';
import 'package:funclash/providers/config.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

Profile _profile(int id, String label) => Profile(
  id: id,
  label: label,
  autoUpdateDuration: Duration.zero,
  extendType: ExtendType.standard,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDatabase;
  late Directory home;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'version': 1});
    await AppLocalizations.load(const Locale('en'));
    home = Directory.systemTemp.createTempSync('funclash-backup-action-');
    AppPath.supportDirectory = () async => home.path;
    AppPath.temporaryDirectory = () async => home.path;
    AppPath.cacheDirectory = () async => home.path;
    AppPath.downloadDirectory = () async => home.path;
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() async {
    testDatabase = Database(await appPath.databasePath);
    database = testDatabase;
  });

  tearDown(() async {
    await testDatabase.close();
    await safeDeletePath(await appPath.databasePath);
  });

  ProviderContainer buildContainer() {
    final container = ProviderContainer();
    container.listen(configProvider, (_, _) {});
    addTearDown(container.dispose);
    return container;
  }

  BackupAction actionOf(ProviderContainer container) =>
      container.read(backupActionProvider.notifier);

  Map<String, Object?> configMapOf(ProviderContainer container) =>
      jsonDecode(jsonEncode(container.read(configProvider).toJson()))
          as Map<String, Object?>;

  group('backup and restore round trip', () {
    late Directory kept;

    setUp(() {
      kept = Directory.systemTemp.createTempSync('funclash-backup-kept-');
      addTearDown(() => kept.deleteSync(recursive: true));
    });

    Set<String> workDirs() => home
        .listSync()
        .map((entity) => basename(entity.path))
        .where((name) => name.startsWith('backup'))
        .toSet();

    Future<String> backupToKept(BackupAction action) async {
      final keptPath = join(kept.path, 'kept.zip');
      final delivered = await action.backup((archivePath) async {
        File(archivePath).copySync(keptPath);
        return true;
      });
      expect(delivered, isTrue);
      return keptPath;
    }

    test('subscription migration is additive, reversible and repeatable', () async {
      final action = actionOf(buildContainer());
      final profile = Profile.normal(
        id: 801,
        label: 'Fixture',
        url: 'https://example.invalid/fixture',
      );
      await testDatabase.profilesDao.putAll([
        profile.copyWith(order: 0),
        _profile(802, 'Local').copyWith(order: 1),
      ]);
      for (final id in ['802', '803']) {
        final fixture = File(await appPath.getProfilePath(id))
          ..createSync(recursive: true)
          ..writeAsStringSync('proxies: []');
        addTearDown(() => fixture.deleteSync());
      }
      final file = File(await appPath.getProfilePath('801'))
        ..createSync(recursive: true)
        ..writeAsStringSync('proxies: []');
      addTearDown(() {
        if (file.existsSync()) file.deleteSync();
      });
      final path = await backupToKept(action);
      await testDatabase.profilesDao.setAll([]);
      file.deleteSync();
      await testDatabase.profilesDao.putAll([_profile(803, 'Keep').copyWith(order: 0)]);

      Future<bool> migrate({bool accept = true, String error = ''}) =>
          action.importSubscriptions(
            path,
            confirm: (preview) async {
              expect(preview.added, [1]);
              expect(preview.skipped, [2]);
              return accept;
            },
            validate: (_) async => error,
          );
      expect(await migrate(accept: false), isFalse);
      await expectLater(migrate(error: 'bad'), throwsA(isA<MessageException>()));
      expect(file.existsSync(), isFalse);
      await testDatabase.customStatement(
        'CREATE TRIGGER refuse_profiles BEFORE INSERT ON profiles '
        "BEGIN SELECT RAISE(ABORT, 'refused'); END",
      );
      await expectLater(migrate(), throwsA(anything));
      expect(file.existsSync(), isFalse);
      expect(await testDatabase.profilesDao.ids().get(), [803]);
      await testDatabase.customStatement('DROP TRIGGER refuse_profiles');
      expect(await migrate(), isTrue);
      expect(file.readAsStringSync(), 'proxies: []');
      expect((await testDatabase.profilesDao.get(801))!.autoUpdate, isFalse);
      file.writeAsStringSync('keep');
      expect(await action.importSubscriptions(
        path,
        confirm: (preview) async {
          expect(preview.conflicts, [1]);
          expect(preview.added, isEmpty);
          return true;
        },
        validate: (_) async => fail('duplicate must be skipped'),
      ), isFalse);
      expect(file.readAsStringSync(), 'keep');
      expect(await testDatabase.profilesDao.ids().get(), unorderedEquals([801, 803]));
      File(path).writeAsStringSync('broken');
      await expectLater(migrate(), throwsA(isA<MessageException>()));
      expect(workDirs(), isEmpty);
    });

    test('a portable backup leaves WebDAV credentials on the source', () async {
      final source = buildContainer()..listen(configProvider, (_, _) {});
      const dav = DAVProps(
        uri: 'https://dav.example/private',
        user: 'source-user',
        password: 'source-password',
      );
      source.read(davSettingProvider.notifier).value = dav;
      final path = await backupToKept(actionOf(source));
      final target = buildContainer();
      await actionOf(target).restore(RestoreOption.all, (_) async => path);
      expect(target.read(davSettingProvider), isNull);
      expect(source.read(davSettingProvider), dav);
    });

    test('restore preview can cancel and rejects a changed local list', () async {
      final action = actionOf(buildContainer());
      await testDatabase.profilesDao.putAll([
        Profile.normal(id: 1, label: 'In backup', url: 'https://example.invalid/sub')
            .copyWith(order: 0),
      ]);
      final path = await backupToKept(action);
      await testDatabase.profilesDao.putAll([_profile(2, 'Local').copyWith(order: 1)]);
      Future<bool> preview(bool proceed) => action.restore(
        RestoreOption.all,
        (_) async => path,
        confirm: (added, replaced, local, _) async {
          expect([added, replaced, local], [0, 1, 1]);
          if (proceed) {
            await testDatabase.profilesDao.putAll([_profile(3, 'Changed').copyWith(order: 2)]);
          }
          return proceed;
        },
      );
      expect(await preview(false), isFalse);
      await expectLater(preview(true), throwsA(isA<MessageException>()));
      expect(await testDatabase.profilesDao.ids().get(), unorderedEquals([1, 2, 3]));
      expect(workDirs(), isEmpty);
    });

    test('restores the rows, files and settings a backup carries', () async {
      await testDatabase.profilesDao.putAll([
        _profile(1, 'Backed up').copyWith(order: 0),
      ]);
      await testDatabase.iconSetsDao.putAll([
        const IconSet(id: 9, name: 'Local gallery'),
      ]);
      final profileFile = File(await appPath.getProfilePath('1'))
        ..createSync(recursive: true)
        ..writeAsStringSync('proxies: []');
      final source = buildContainer()..listen(configProvider, (_, _) {});
      source.read(excludeSSIDsProvider.notifier).value = ['home-wifi'];
      final archivePath = await backupToKept(actionOf(source));

      await testDatabase.profilesDao.setAll([]);
      await testDatabase.iconSetsDao.setAll([]);
      profileFile.deleteSync();
      final target = buildContainer()..listen(configProvider, (_, _) {});
      final restored = await actionOf(
        target,
      ).restore(RestoreOption.all, (_) async => archivePath);

      expect(restored, isTrue);
      final stored = await testDatabase.profilesDao.query().get();
      expect(stored.map((item) => item.label), ['Backed up']);
      expect(
        (await testDatabase.iconSetsDao.query().get()).single.name,
        'Local gallery',
      );
      expect(profileFile.readAsStringSync(), 'proxies: []');
      expect(target.read(excludeSSIDsProvider), ['home-wifi']);
      expect(workDirs(), isEmpty);
    });

    test('removes the work directory when delivery fails', () async {
      final container = buildContainer();

      await expectLater(
        actionOf(
          container,
        ).backup((_) async => throw const SocketException('offline')),
        throwsA(isA<SocketException>()),
      );

      expect(workDirs(), isEmpty);
    });

    test('a local edit during download survives an unconfirmed restore', () async {
      final action = actionOf(buildContainer());
      final file = File(await appPath.getProfilePath('87'))
        ..createSync(recursive: true)
        ..writeAsStringSync('old');
      addTearDown(() => file.deleteSync());
      await testDatabase.profilesDao.putAll([_profile(87, 'Old').copyWith(order: 0)]);
      final path = await backupToKept(action);
      await expectLater(
        action.restore(RestoreOption.all, (download) async {
          await File(path).copy(download);
          await file.writeAsString('edited');
          await testDatabase.profilesDao.putAll([
            _profile(87, 'Edited').copyWith(order: 0),
          ]);
          return download;
        }),
        throwsA(isA<MessageException>()),
      );
      expect((await testDatabase.profilesDao.query().get()).single.label, 'Edited');
      expect(await file.readAsString(), 'edited');
      expect(workDirs(), isEmpty);
    });

    test('a rule edit during restore confirmation is retained', () async {
      final action = actionOf(buildContainer());
      final path = await backupToKept(action);
      const rule = Rule(id: 55, content: 'fresh.example', ruleTarget: 'DIRECT');
      await expectLater(
        action.restore(
          RestoreOption.all,
          (_) async => path,
          confirm: (_, _, _, _) async {
            await testDatabase.rulesDao.putRule(rule);
            return true;
          },
        ),
        throwsA(isA<MessageException>()),
      );
      expect(await testDatabase.rulesDao.queryGlobalRules().get(), [rule]);
    });

    test('failed WebDAV transfer removes partial data and keeps local rows', () async {
      final action = actionOf(buildContainer());
      await testDatabase.profilesDao.putAll([_profile(1, 'Local').copyWith(order: 0)]);
      await expectLater(
        action.restore(RestoreOption.all, (download) async {
          await File(download).writeAsBytes([80, 75, 3, 4]);
          throw const SocketException('interrupted');
        }),
        throwsA(isA<SocketException>()),
      );
      expect((await testDatabase.profilesDao.query().get()).single.label, 'Local');
      expect(workDirs(), isEmpty);
    });

    test('a cancelled fetch changes nothing', () async {
      final container = buildContainer();

      final restored = await actionOf(
        container,
      ).restore(RestoreOption.all, (_) async => null);

      expect(restored, isFalse);
    });

    test('an unreadable archive is reported and changes nothing', () async {
      await testDatabase.profilesDao.putAll([
        _profile(9, 'Pre-existing').copyWith(order: 0),
      ]);
      final bogus = File(join(kept.path, 'bogus.zip'))
        ..writeAsStringSync('not a zip');
      final container = buildContainer();

      await expectLater(
        actionOf(container).restore(RestoreOption.all, (_) async => bogus.path),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.invalidBackupFile,
          ),
        ),
      );

      final stored = await testDatabase.profilesDao.query().get();
      expect(stored.map((item) => item.label), ['Pre-existing']);
      expect(workDirs(), isEmpty);
    });

    test('removes the staging an earlier version left behind', () async {
      final legacyArchive = File(join(home.path, 'backup.zip'))
        ..writeAsStringSync('stale');
      final legacyStaging = Directory(join(home.path, 'restore'))..createSync();
      final container = buildContainer();

      await actionOf(container).restore(RestoreOption.all, (_) async => null);

      expect(legacyArchive.existsSync(), isFalse);
      expect(legacyStaging.existsSync(), isFalse);
    });
  });

  group('applyRestore writes the database', () {
    test('inserts the profiles the backup carries', () async {
      final container = buildContainer();

      await actionOf(container).applyRestore(
        MigrationData(profiles: [_profile(1, 'From backup')]),
        RestoreOption.onlyProfiles,
      );

      final stored = await testDatabase.profilesDao.query().get();
      expect(stored.map((item) => item.label), ['From backup']);
    });

    test('an override restore drops profiles the backup omits', () async {
      final container = buildContainer();
      await testDatabase.profilesDao.putAll([
        _profile(9, 'Pre-existing').copyWith(order: 0),
      ]);
      container.read(currentProfileIdProvider.notifier).value =
          await testDatabase.resumeSubscriptions(9, reset: true);
      container
          .read(appSettingProvider.notifier)
          .update(
            (state) =>
                state.copyWith(restoreStrategy: RestoreStrategy.override),
          );

      await actionOf(container).applyRestore(
        MigrationData(profiles: [_profile(1, 'From backup')]),
        RestoreOption.onlyProfiles,
      );

      expect(container.read(currentProfileIdProvider), 1);
      final stored = await testDatabase.profilesDao.query().get();
      expect(stored.map((item) => item.label), ['From backup']);
    });

    test('a compatible restore keeps profiles the backup omits', () async {
      final container = buildContainer();
      await testDatabase.profilesDao.putAll([
        _profile(9, 'Pre-existing').copyWith(order: 0),
      ]);
      container
          .read(appSettingProvider.notifier)
          .update(
            (state) =>
                state.copyWith(restoreStrategy: RestoreStrategy.compatible),
          );

      await actionOf(container).applyRestore(
        MigrationData(profiles: [_profile(1, 'From backup')]),
        RestoreOption.onlyProfiles,
      );

      final stored = await testDatabase.profilesDao.query().get();
      expect(stored.map((item) => item.label).toSet(), {
        'Pre-existing',
        'From backup',
      });
    });

    test('a restore drops the cache of a provider it replaced', () async {
      const dropped = ClashProvider(
        id: 5,
        label: 'Dropped',
        url: 'https://example.com/dropped.yaml',
      );
      const kept = ClashProvider(id: 6, label: 'Kept');
      await testDatabase.clashProvidersDao.putAll(
        [dropped, kept],
      );
      for (final path in [
        await dropped.path,
        await dropped.compiledPath,
        await kept.path,
        await kept.compiledPath,
      ]) {
        File(path).createSync(recursive: true);
      }
      final container = buildContainer();
      container
          .read(appSettingProvider.notifier)
          .update(
            (state) =>
                state.copyWith(restoreStrategy: RestoreStrategy.override),
          );

      await actionOf(container).applyRestore(
        const MigrationData(clashProviders: [kept]),
        RestoreOption.onlyProfiles,
      );

      expect(File(await dropped.path).existsSync(), isFalse);
      expect(File(await dropped.compiledPath).existsSync(), isFalse);
      expect(File(await kept.path).existsSync(), isTrue);
      expect(
        File(await kept.compiledPath).existsSync(),
        isFalse,
        reason: 'the restored source is compiled again on first use',
      );
    });

    test('failed restore keeps original rows and files after reopening', () async {
      final store = File(join(home.path, 'rollback.sqlite'));
      await testDatabase.close();
      testDatabase = Database(store.path);
      database = testDatabase;
      await testDatabase.profilesDao.putAll([
        _profile(41, 'Original').copyWith(order: 0),
      ]);
      final replaced = File(await appPath.getProfilePath('41'))
        ..createSync(recursive: true)
        ..writeAsStringSync('current');
      final added = File(await appPath.getProfilePath('42'));
      final staging = Directory.systemTemp.createTempSync('funclash-staging-');
      addTearDown(() => staging.deleteSync(recursive: true));
      for (final id in [41, 42]) {
        File(BackupEntries.resolve(staging.path, BackupEntries.profile(id)))
          ..createSync(recursive: true)
          ..writeAsStringSync('from backup');
      }
      await testDatabase.customStatement(
        'CREATE TRIGGER refuse_profiles BEFORE INSERT ON profiles '
        "BEGIN SELECT RAISE(ABORT, 'refused'); END",
      );

      await expectLater(
        actionOf(buildContainer()).applyRestore(
          MigrationData(profiles: [_profile(41, 'One'), _profile(42, 'Two')]),
          RestoreOption.onlyProfiles,
          stagingDirPath: staging.path,
        ),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.databaseWriteFailedTip,
          ),
        ),
      );

      await testDatabase.close();
      testDatabase = Database(store.path);
      database = testDatabase;
      final stored = await testDatabase.profilesDao.query().get();
      expect(stored.single.id, 41);
      expect(stored.single.label, 'Original');
      expect(replaced.readAsStringSync(), 'current');
      expect(added.existsSync(), isFalse);
    });

    test('a backup carrying only proxy groups still writes them', () async {
      await testDatabase.profilesDao.put(
        const Profile(id: 7, autoUpdateDuration: Duration.zero),
      );
      final container = buildContainer();

      await actionOf(container).applyRestore(
        const MigrationData(
          proxyGroups: [
            ProxyGroup(
              id: 1,
              profileId: 7,
              name: 'Selector',
              type: GroupType.Selector,
            ),
          ],
        ),
        RestoreOption.onlyProfiles,
      );

      final stored = await testDatabase.proxyGroupsDao.query(7).get();
      expect(
        stored.map((item) => item.name),
        ['Selector'],
        reason:
            'proxyGroups belongs in the guard that decides whether the batch '
            'runs, not only in the batch body',
      );
    });
  });

  group('applyRestore writes the settings providers', () {
    test('does not activate a missing subscription from a backup', () async {
      final target = buildContainer();
      await actionOf(target).applyRestore(
        MigrationData(configMap: const {'currentProfileId': 42}),
        RestoreOption.all,
      );
      expect(target.read(currentProfileIdProvider), isNull);
    });

    test('restores every settings provider the config carries', () async {
      await testDatabase.profilesDao.put(_profile(42, 'Restored'));
      final source = buildContainer();
      source
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(autoLaunch: true));
      source.read(currentProfileIdProvider.notifier).value = 42;
      source
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(mixedPort: 7899));
      final configMap = configMapOf(source);

      final target = buildContainer();
      await actionOf(
        target,
      ).applyRestore(MigrationData(configMap: configMap), RestoreOption.all);

      expect(target.read(currentProfileIdProvider), 42);
      expect(target.read(appSettingProvider).autoLaunch, isTrue);
      expect(target.read(patchClashConfigProvider).mixedPort, 7899);
      final saved = await testDatabase.loadSettings();
      expect(saved['currentProfileId'], 42);
      expect(saved['patchClashConfig']['mixed-port'], 7899);
    });

    test('keeps the bound WebDAV account when the backup has none', () async {
      final configMap = configMapOf(buildContainer());
      const dav = DAVProps(uri: 'https://dav.example', user: 'me');
      final target = buildContainer();
      target.read(davSettingProvider.notifier).value = dav;

      await actionOf(
        target,
      ).applyRestore(MigrationData(configMap: configMap), RestoreOption.all);

      expect(target.read(davSettingProvider), dav);
    });

    test('keeps the picked apps when the backup lists none', () async {
      final configMap = configMapOf(buildContainer());
      const picked = AccessControlProps(
        enable: true,
        mode: AccessControlMode.acceptSelected,
        acceptList: ['com.example.browser'],
      );
      final target = buildContainer();
      target
          .read(vpnSettingProvider.notifier)
          .update((state) => state.copyWith(accessControlProps: picked));

      await actionOf(
        target,
      ).applyRestore(MigrationData(configMap: configMap), RestoreOption.all);

      expect(target.read(vpnSettingProvider).accessControlProps, picked);
      final saved = await testDatabase.loadSettings();
      expect(
        saved['vpnProps']['accessControlProps']['acceptList'],
        picked.acceptList,
      );
    });

    test('takes the apps a backup lists from another phone', () async {
      const listed = AccessControlProps(
        enable: true,
        rejectList: ['com.example.bank'],
      );
      final source = buildContainer();
      source
          .read(vpnSettingProvider.notifier)
          .update((state) => state.copyWith(accessControlProps: listed));
      final configMap = configMapOf(source);
      final target = buildContainer();
      target
          .read(vpnSettingProvider.notifier)
          .update(
            (state) => state.copyWith(
              accessControlProps: const AccessControlProps(
                acceptList: ['com.example.browser'],
              ),
            ),
          );

      await actionOf(
        target,
      ).applyRestore(MigrationData(configMap: configMap), RestoreOption.all);

      expect(target.read(vpnSettingProvider).accessControlProps, listed);
    });

    test('leaves the settings untouched for an onlyProfiles restore', () async {
      final source = buildContainer();
      source.read(currentProfileIdProvider.notifier).value = 42;
      final configMap = configMapOf(source);

      final target = buildContainer();
      final before = target.read(currentProfileIdProvider);

      await actionOf(target).applyRestore(
        MigrationData(configMap: configMap, profiles: [_profile(1, 'P')]),
        RestoreOption.onlyProfiles,
      );

      expect(target.read(currentProfileIdProvider), before);
      expect(await testDatabase.profilesDao.query().get(), hasLength(1));
    });

    test('a backup without a config still restores the database', () async {
      final container = buildContainer();
      final before = container.read(currentProfileIdProvider);

      await actionOf(container).applyRestore(
        MigrationData(profiles: [_profile(1, 'P')]),
        RestoreOption.all,
      );

      expect(container.read(currentProfileIdProvider), before);
      expect(await testDatabase.profilesDao.query().get(), hasLength(1));
    });
  });

  group('a config with unreadable values', () {
    test('restores the rest without keeping a dropped profile', () async {
      final container = buildContainer();
      await testDatabase.profilesDao.putAll([
        _profile(9, 'Pre-existing').copyWith(order: 0),
      ]);
      container.read(currentProfileIdProvider.notifier).value = 9;
      container
          .read(appSettingProvider.notifier)
          .update(
            (state) =>
                state.copyWith(restoreStrategy: RestoreStrategy.override),
          );

      await actionOf(container).applyRestore(
        MigrationData(
          configMap: const {
            'currentProfileId': 'not an int',
            'appSettingProps': {'hideIp': true},
          },
          profiles: [_profile(1, 'From backup')],
        ),
        RestoreOption.all,
      );

      final stored = await testDatabase.profilesDao.query().get();
      expect(stored.map((item) => item.label), ['From backup']);
      expect(container.read(currentProfileIdProvider), isNull);
      expect(container.read(appSettingProvider).hideIp, true);
    });
  });
}
