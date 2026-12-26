import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/core/controller.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/action.dart';
import 'package:funclash/providers/config.dart';
import 'package:funclash/providers/core.dart';
import 'package:funclash/providers/database.dart';
import 'package:funclash/state.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:riverpod/riverpod.dart';

import 'package:funclash/database/database.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;

class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getTemporaryPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getApplicationCachePath() async => root;
}

class _Core extends Mock implements CoreHandlerInterface {}

class _Setup extends SetupAction {
  int applies = 0;

  @override
  void build() {}

  @override
  void applyProfileDebounce({bool silence = false, bool force = false}) {
    applies++;
  }

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async =>
      true;
}

void main() {
  setUpAll(initEditorNative);
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late HttpOverrides? previousOverrides;
  late PathProviderPlatform previousPaths;
  late HttpServer server;
  late StreamIterator<HttpRequest> requests;
  late Profile profile;
  late _Core core;
  late ProviderContainer container;

  setUpAll(() async {
    await AppLocalizations.load(const Locale('en'));
    directory = Directory.systemTemp.createTempSync('profile-update-');
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    globalState.packageInfo = PackageInfo(
      appName: 'test',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
    );
  });

  tearDownAll(() async {
    HttpOverrides.global = previousOverrides;
    PathProviderPlatform.instance = previousPaths;
    await directory.delete(recursive: true);
  });

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = StreamIterator(server);
    profile = Profile.normal(
      label: 'Original',
      url: 'http://127.0.0.1:${server.port}/profile',
    );
    core = _Core();
    when(() => core.invokeMethod<Map<String, dynamic>>(
      method: CoreMethod.parseSubscriptionQuota,
      arguments: 'total=1024',
    )).thenAnswer((_) async => {'total': 1024, 'upload': 7});
    when(() => core.validateConfig(any())).thenAnswer((_) async => '');
    when(() => core.invokeMethod<String>(
      method: CoreMethod.validateConfig,
      arguments: any(named: 'arguments'),
    )).thenAnswer((_) async => '');
    when(() => core.getConfig(any())).thenAnswer((_) async => {
      'rules': ['MATCH,DIRECT'],
    });
    when(() => core.clearEffect(any())).thenAnswer((_) async => '');
    database = Database();
    await database.profilesDao.put(profile);
    container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        setupActionProvider.overrideWith(_Setup.new),
      ],
    );
    globalState.container = container;
    container.listen(currentProfileIdProvider, (_, _) {});
    container.listen(profilesProvider, (_, _) {});
    await container.read(profilesStreamProvider.future);
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    await File(await appPath.databasePath).delete();
    await requests.cancel();
    await server.close(force: true);
  });

  ProfilesAction action() => container.read(profilesActionProvider.notifier);

  Future<HttpRequest> nextRequest() async {
    expect(await requests.moveNext(), isTrue);
    return requests.current;
  }

  Future<void> answer(HttpRequest request, String body) async {
    request.response.headers.set('subscription-userinfo', 'total=1024');
    request.response.write(body);
    await request.response.close();
  }

  test('cancelling a reviewed update keeps the on-disk subscription and quota', () async {
    final original = File(await profile.path);
    await original.parent.create(recursive: true);
    await original.writeAsString('rules: ["MATCH,DIRECT"]');
    var reviewed = false;
    final pending = action().updateProfile(profile, confirmChanges: (summary) async {
      expect(summary['rules'], [0, 0, 1]);
      reviewed = true;
      return false;
    });
    await answer(await nextRequest(), 'rules: ["MATCH,REJECT"]');
    await pending;
    expect(reviewed, isTrue);
    expect(await original.readAsString(), 'rules: ["MATCH,DIRECT"]');
    expect(container.read(profilesProvider).single.subscriptionInfo, isNull);
  });

  test('a missing final rule target keeps the old file, quota and running core', () async {
    final original = File(await profile.path);
    await original.parent.create(recursive: true);
    await original.writeAsString('rules: ["MATCH,DIRECT"]');
    when(() => core.getConfig(any())).thenAnswer((_) async => {
      'rules': ['MATCH,removed'],
    });
    final pending = expectLater(action().updateProfile(profile), throwsA(anything));
    await answer(await nextRequest(), 'rules: ["MATCH,removed"]');
    await pending;
    expect(await original.readAsString(), 'rules: ["MATCH,DIRECT"]');
    expect(container.read(profilesProvider).single.subscriptionInfo, isNull);
    expect((container.read(setupActionProvider.notifier) as _Setup).applies, 0);
  });

  test('a stale URL never replaces the current subscription', () async {
    final latest = profile.copyWith(url: '${profile.url}/changed');
    container.read(profilesProvider.notifier).put(latest);
    await expectLater(action().updateProfile(profile), throwsStateError);
    await container.read(profilesProvider.notifier).pendingWrites;
    expect((await database.profilesDao.get(profile.id))?.url, latest.url);
  });

  test('an unchanged refresh updates quota without reloading the core', () async {
    final original = File(await profile.path);
    await original.parent.create(recursive: true);
    await original.writeAsString('rules: ["MATCH,DIRECT"]');
    final pending = action().updateProfile(profile);
    await answer(await nextRequest(), 'rules: ["MATCH,DIRECT"]');
    expect(await pending, isTrue);
    expect(container.read(profilesProvider).single.subscriptionInfo?.total, 1024);
    expect((container.read(setupActionProvider.notifier) as _Setup).applies, 0);
  });

  test('conditional refresh keeps cached bytes and never reuses a missing file', () async {
    const body = 'rules: ["MATCH,DIRECT"]';
    final file = File(await profile.path);
    await file.parent.create(recursive: true);
    await file.writeAsString(body);
    Future<bool> refresh() => action().updateProfile(container.read(profilesProvider).single);
    final first = refresh();
    final download = await nextRequest();
    download.response.headers.set('etag', '"rev1"');
    await answer(download, body);
    expect(await first, isTrue);
    expect(download.headers.value('if-none-match'), isNull);
    final stamp = await file.lastModified();
    final second = refresh();
    final cached = await nextRequest();
    cached.response.statusCode = HttpStatus.notModified;
    await cached.response.close();
    expect(await second, isTrue);
    expect(cached.headers.value('if-none-match'), '"rev1"');
    expect(await file.readAsString(), body);
    expect(await file.lastModified(), stamp);
    expect(container.read(profilesProvider).single.subscriptionInfo?.total, 1024);
    expect((container.read(setupActionProvider.notifier) as _Setup).applies, 0);

    await file.delete();
    final third = refresh();
    final missing = await nextRequest();
    await answer(missing, body);
    expect(await third, isTrue);
    expect(missing.headers.value('if-none-match'), isNull);
    expect(await file.readAsString(), body);
  });

  test('runtime validation failure leaves the previous file and quota intact', () async {
    await safeWritePathAsString(await profile.path, 'rules: ["MATCH,DIRECT"]');
    when(() => core.invokeMethod<String>(
      method: CoreMethod.validateConfig,
      arguments: any(named: 'arguments'),
    )).thenAnswer((_) async => 'bad endpoint');
    final pending = expectLater(action().updateProfile(profile), throwsA(isA<Exception>()));
    await answer(await nextRequest(), 'proxies: []');
    await pending;
    expect(await readPathAsStringOrEmpty(await profile.path), 'rules: ["MATCH,DIRECT"]');
    expect(container.read(profilesProvider).single.subscriptionInfo, isNull);
  });

  test('an external file edit invalidates the original draft even without metadata changes', () async {
    await safeWritePathAsString(await profile.path, 'rules: ["MATCH,DIRECT"]');
    final draft = await database.draftFile(profile.id, text: true);
    await safeWritePathAsString(await profile.path, 'rules: ["MATCH,REJECT"]');
    expect(
      await action().saveDraft(profile, profile.copyWith(label: 'stale'), null, fileRevision: draft.revision),
      isFalse,
    );
    expect(await readPathAsStringOrEmpty(await profile.path), 'rules: ["MATCH,REJECT"]');
  });

  test('a stale editor cannot replace a newer subscription', () async {
    final pending = action().updateProfile(profile);
    await answer(await nextRequest(), 'rules: ["MATCH,DIRECT"]');
    await pending;
    expect(await action().saveDraft(profile, profile.copyWith(label: 'stale'), null), isFalse);
    expect((await database.profilesDao.get(profile.id))?.label, profile.label);
  });

  test('older cores fall back to local quota parsing', () async {
    when(() => core.invokeMethod<Map<String, dynamic>>(
      method: CoreMethod.parseSubscriptionQuota,
      arguments: 'Upload=2.4e3',
    )).thenThrow(const CoreMethodException(code: 'unknown_method', message: ''));
    final controller = CoreController.scoped(core);
    final info = await controller.parseSubscriptionQuota('Upload=2.4e3');
    expect(info.upload, 2400);
    expect(await controller.parseSubscriptionQuota(null), const SubscriptionInfo());
  });

  test('rollback validates the previous file and preserves user edits', () async {
    final history = <bool>[];
    final listener = container.listen(profilesProvider, (_, rows) {
      history.add(action().canRollback(rows.single));
    });
    addTearDown(listener.close);
    final original = File(await profile.path);
    await original.parent.create(recursive: true);
    await original.writeAsString('rules: ["MATCH,DIRECT"]');
    final pending = action().updateProfile(profile);
    await answer(await nextRequest(), 'proxies: []');
    await pending;
    final saved = container.read(profilesProvider).single;
    expect(action().canRollback(saved), isTrue);
    expect(history.last, isTrue);
    expect(action().canRollback(saved.copyWith(url: 'https://other')), isFalse);
    container.read(profilesProvider.notifier).updateProfile(
      saved.id, (p) => p.copyWith(label: 'Renamed'),
    );
    await action().rollback(saved);
    expect(await original.readAsString(), 'rules: ["MATCH,DIRECT"]');
    expect(container.read(profilesProvider).single.label, 'Renamed');
    await expectLater(action().rollback(saved), throwsStateError);
  });

  test('restore cancels the pending download even when the profile id survives', () async {
    final pending = action().updateProfile(profile);
    final request = await nextRequest();
    action().clearRollbackHistory();
    await safeWritePathAsString(await profile.path, 'restored');
    await answer(request, 'stale');
    await pending;
    expect(await readPathAsStringOrEmpty(await profile.path), 'restored');
    expect(container.read(profilesProvider).single, profile);
    expect(action().canRollback(profile), isFalse);
  });

  test('rollback refuses to overwrite a file edited outside the app', () async {
    final path = await profile.path;
    await safeWritePathAsString(path, 'original');
    final pending = action().updateProfile(profile);
    await answer(await nextRequest(), 'current');
    await pending;
    final saved = container.read(profilesProvider).single;
    await safeWritePathAsString(path, 'different content');
    await expectLater(action().rollback(saved), throwsStateError);
    expect(await readPathAsStringOrEmpty(path), 'different content');
    expect(container.read(profilesProvider).single, saved);
  });

  for (final failure in ['empty', 'invalid', 'timeout']) {
    test('$failure response keeps the last usable subscription', () async {
      final original = File(await profile.path);
      await original.parent.create(recursive: true);
      await original.writeAsString('rules: ["MATCH,DIRECT"]');
      if (failure == 'invalid') {
        when(() => core.convertProxies(any())).thenAnswer((_) async => []);
        when(() => core.validateConfig(any())).thenAnswer((_) async => 'invalid');
      }
      final pending = expectLater(
        action().updateProfile(profile),
        throwsA(isA<Exception>()),
      );
      final request = await nextRequest();
      if (failure != 'timeout') {
        await answer(request, failure == 'empty' ? '' : 'proxies: [');
      }
      await pending;
      expect(await original.readAsString(), 'rules: ["MATCH,DIRECT"]');
      expect(container.read(profilesProvider).single, profile);
      expect((container.read(setupActionProvider.notifier) as _Setup).applies, 0);
    }, timeout: const Timeout(Duration(seconds: 45)));
  }

  test(
    'merges downloaded metadata into edits made while downloading',
    () async {
      final pending = action().updateProfile(profile);
      final request = await nextRequest();
      container
          .read(profilesProvider.notifier)
          .updateProfile(
            profile.id,
            (p) => p.copyWith(
              label: 'Edited',
              selectedMap: {'Group': 'New node'},
              autoUpdate: false,
            ),
          );
      await answer(request, 'proxies: []');
      await pending;

      final saved = container.read(profilesProvider).single;
      expect(saved.label, 'Edited');
      expect(saved.selectedMap, {'Group': 'New node'});
      expect(saved.autoUpdate, isFalse);
      expect(saved.subscriptionInfo?.total, 1024);
      expect(saved.subscriptionInfo?.upload, 7);
      expect(saved.lastUpdateDate, isNotNull);
      expect(await readPathAsStringOrEmpty(await profile.path), 'proxies: []');
      expect(
        (container.read(setupActionProvider.notifier) as _Setup).applies,
        1,
      );
    },
  );

  test(
    'a newer refresh wins even when the older response arrives last',
    () async {
      final older = action().updateProfile(profile);
      final first = await nextRequest();
      final newer = action().updateProfile(profile);
      final second = await nextRequest();
      await answer(second, 'new content');
      await newer;
      final saved = container.read(profilesProvider).single;
      await answer(first, 'old content');
      await older;

      expect(await readPathAsStringOrEmpty(await profile.path), 'new content');
      expect(container.read(profilesProvider).single, saved);
      expect(
        (container.read(setupActionProvider.notifier) as _Setup).applies,
        1,
      );
    },
  );

  test(
    'deleting during validation prevents the row and file returning',
    () async {
      final validating = Completer<void>();
      final validation = Completer<String>();
      when(() => core.validateConfig(any())).thenAnswer((_) {
        validating.complete();
        return validation.future;
      });
      final pending = action().updateProfile(profile);
      await answer(await nextRequest(), 'proxies: []');
      await validating.future;
      await action().deleteProfile(profile.id);
      validation.complete('');
      await pending;

      expect(container.read(profilesProvider), isEmpty);
      expect(await pathExists(await profile.path), isFalse);
    },
  );

  test('a changed subscription URL rejects the old download', () async {
    await safeWritePathAsString(await profile.path, 'saved content');
    final pending = action().updateProfile(profile);
    final request = await nextRequest();
    container
        .read(profilesProvider.notifier)
        .updateProfile(profile.id, (p) => p.copyWith(url: '${p.url}/edited'));
    await answer(request, 'old subscription');
    await pending;

    expect(await readPathAsStringOrEmpty(await profile.path), 'saved content');
    expect(container.read(profilesProvider).single.subscriptionInfo, isNull);
  });

  test('a file edited during a download stays saved', () async {
    final pending = action().updateProfile(profile);
    final request = await nextRequest();
    await safeWritePathAsString(await profile.path, 'manual edit');
    container
        .read(profilesProvider.notifier)
        .updateProfile(
          profile.id,
          (p) => p.copyWith(lastUpdateDate: DateTime.now()),
        );
    await answer(request, 'download');
    await pending;

    expect(await readPathAsStringOrEmpty(await profile.path), 'manual edit');
  });

  test(
    'setup can refresh without scheduling another profile application',
    () async {
      final pending = action().updateProfile(profile, apply: false);
      await answer(await nextRequest(), 'proxies: []');
      await pending;

      expect(container.read(profilesProvider).single.lastUpdateDate, isNotNull);
      expect(
        (container.read(setupActionProvider.notifier) as _Setup).applies,
        0,
      );
    },
  );
}
