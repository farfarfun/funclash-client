import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/manager/app_manager.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/remote/panel_core_bridge.dart';
import 'package:funclash/remote/panel_core_client.dart';
import 'package:funclash/remote/panel_linker.dart';
import 'package:funclash/remote/panel_server.dart';
import 'package:funclash/remote/panel_session.dart';
import 'package:funclash/remote/panel_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;
import '../helpers/test_profiles.dart';
import '../helpers/store_fixture.dart';

class _Setup extends SetupAction {
  final listenerCalls = <bool>[];
  bool failStart = false;
  int applies = 0;

  @override
  Future<bool> setCoreRunning(bool running) async {
    listenerCalls.add(running);
    if (running && failStart) throw StateError('listener failed');
    return true;
  }

  @override
  void applyProfileDebounce({bool silence = false, bool force = false}) {}

  @override
  void resetCoreTraffic() {}

  @override
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    applies++;
    return true;
  }
}

class _Common extends CommonAction {
  @override
  Future<void> updateTraffic() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initEditorNative);
  late ProviderContainer container;
  late _Setup setup;
  late PanelCoreClient client;
  late PanelLinked linked;
  late PanelCoreBridge bridge;
  late PanelServer server;

  setUp(() async {
    setup = _Setup();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        setupActionProvider.overrideWith(() => setup),
        commonActionProvider.overrideWith(_Common.new),
      ],
    );
    addTearDown(container.dispose);
    container.read(initProvider.notifier).value = true;
    bridge = PanelCoreBridge(
      hostAction: (method, arguments, authorized) =>
          handlePanelHostAction(container.read, method, arguments, authorized: authorized),
    );
    container.listen(isStartProvider, (_, _) {
      bridge.pushStartTime(setup.startTime?.millisecondsSinceEpoch);
    });
    server = PanelServer(
      config: () => {'service': panelServiceSnapshot(container.read)},
    );
    addTearDown(server.dispose);
    server.sessions.listen(bridge.attach);
    await server.start(
      const PanelSettings(enabled: true, port: 0, token: 'host-actions'),
    );
    client = PanelCoreClient();
    addTearDown(client.close);
    linked =
        await PanelLinker(
              client,
              page: server.address!.replace(fragment: 'token=host-actions'),
            ).link()
            as PanelLinked;
    addTearDown(linked.session.close);
  });

  test(
    'activation accepts an existing 64-bit ID and rejects stale selections',
    () async {
      const id = 369053277628665857;
      container.listen(currentProfileIdProvider, (_, _) {});
      container
          .read(profilesProvider.notifier)
          .put(const Profile(id: id, autoUpdateDuration: Duration.zero));
      await client.activateProfile(id);
      expect(container.read(currentProfileIdProvider), id);
      await expectLater(
        client.activateProfile(id + 1),
        throwsA(isA<CoreMethodException>()),
      );
      await expectLater(
        client.selectProxy(id + 1, 'g', 'p'),
        throwsA(isA<CoreMethodException>()),
      );
      expect(container.read(currentProfileIdProvider), id);
    },
  );

  test('an editor cannot overwrite a newer policy or commit after revocation', () async {
    database = storeFixture();
    await database.profilesDao.put(Profile.normal(id: 12, url: 'https://example.org'));
    Future<Object?> policy(String method, Object data, {bool Function()? authorized}) =>
        handlePanelHostAction(container.read, method, data, authorized: authorized);
    final before = await policy('panel.getAddedRules', '12') as Map;
    final edit = {
      'profileId': '12',
      'revision': before['revision'],
      'rules': ['DOMAIN,example.org,DIRECT'],
    };
    final ready = Completer<void>();
    var linked = true;
    final gate = database.holdWrites(ready.future);
    final pending = policy('panel.setAddedRules', edit, authorized: () => linked);
    linked = false;
    ready.complete();
    await gate;
    await expectLater(pending, throwsStateError);
    expect(await policy('panel.getAddedRules', '12'), before);
    await policy('panel.setAddedRules', edit);
    await expectLater(policy('panel.setAddedRules', edit), throwsException);
    final after = await policy('panel.getAddedRules', '12') as Map;
    expect(after['rules'], edit['rules']);
    expect(after['revision'], isNot(before['revision']));
  });

  test('WebDAV changes require an active session and never expose credentials', () async {
    database = storeFixture();
    final backup = container.read(backupActionProvider.notifier);
    await backup.loadSubscriptionSync();
    expect(backup.subscriptionSync?['configured'], false);
    const credentials = {
      'uri': 'http://example.org', 'user': 'test', 'password': 'private',
      'passphrase': 'do not expose this',
    };
    await expectLater(
      handlePanelHostAction(container.read, 'panel.setWebDav', credentials),
      throwsException,
    );
    final ready = Completer<void>();
    var authorized = true;
    final gate = database.holdWrites(ready.future);
    final pending = expectLater(
      handlePanelHostAction(
        container.read, 'panel.setWebDav', null, authorized: () => authorized,
      ),
      throwsStateError,
    );
    await expectLater(
      handlePanelHostAction(container.read, 'panel.setWebDavAuto', true),
      throwsStateError,
    );
    authorized = false;
    ready.complete();
    await gate;
    await pending;
    await backup.loadSubscriptionSync();
    final snapshot = panelServiceSnapshot(container.read);
    expect((snapshot['webDav'] as Map)['configured'], false);
    expect(snapshot.toString(), isNot(contains('private')));
    expect(snapshot.toString(), isNot(contains('passphrase')));
  });

  test('two panels share samples and release demand on disconnect', () async {
    final second = PanelCoreClient();
    final other =
        await PanelLinker(
              second,
              page: server.address!.replace(fragment: 'token=host-actions'),
            ).link()
            as PanelLinked;
    addTearDown(other.session.close);
    final demand = <bool>[];
    bridge.onTrafficDemand = () => demand.add(bridge.needsTraffic);
    for (final tab in [client, second]) {
      tab.watchTraffic(true);
      await tab.getStartTime();
    }
    final samples = Future.wait([client.traffic.first, second.traffic.first]);
    const sample = (rate: Traffic(up: 1), total: Traffic(down: 42));
    bridge.pushTraffic(sample);
    expect(await samples, [sample, sample]);
    client.watchTraffic(false);
    await client.getStartTime();
    expect(demand, [true]);
    final detached = Completer<void>();
    bridge.onTrafficDemand = detached.complete;
    await other.session.close();
    await detached.future;
    expect(bridge.needsTraffic, isFalse);
  });

  test('a panel cannot initiate a new TUN request or retry after revocation', () async {
    for (final allowed in [false, true]) {
      await expectLater(
        handlePanelHostAction(container.read, 'panel.retryTunAuthorization', null,
            authorized: () => allowed),
        throwsA(allowed ? isArgumentError : isStateError),
      );
    }
  });

  test('the service snapshot omits subscription and host credentials', () {
    const id = 369053277628665857;
    container.read(profilesProvider.notifier).put(
      Profile.normal(id: id, label: 'Office', url: 'https://example.org/private')
          .copyWith(ageSecretKey: 'secret'),
    );
    final data = panelServiceSnapshot(container.read, version: '3.0.22');
    expect(data.keys, unorderedEquals([
      'serviceVersion', 'supportsTunRetry', 'supportsLiveSearch', 'supportsActivityPages',
      'supportsAddedRules', 'supportsSubscriptionRevision', 'supportsDnsOverrides', 'webDav',
      'mode', 'active', 'startedAt', 'profiles', 'tunEnabled', 'tunAuthorization',
    ]));
    expect(data['serviceVersion'], '3.0.22');
    expect(data['tunEnabled'], isFalse);
    expect(data['tunAuthorization'], 'none');
    expect((data['profiles'] as List).single['id'], id.toString());
    expect(data.toString(), isNot(contains('private')));
    expect(data.toString(), isNot(contains('secret')));
    expect(linked.config.keys, ['service']);
  });

  test('a panel starts and stops through the host running state', () async {
    expect(await client.getStartTime(), isNull);

    final started = client.startTimes.first;
    expect(await client.setRunning(true), isTrue);
    expect(await started, setup.startTime!.millisecondsSinceEpoch);
    expect(container.read(isStartProvider), isTrue);
    expect(container.read(proxyStateProvider).isStart, isTrue);
    expect(
      await client.getStartTime(),
      setup.startTime!.millisecondsSinceEpoch,
    );

    final stopped = client.startTimes.first;
    expect(await client.setRunning(false), isTrue);
    expect(await stopped, isNull);
    expect(container.read(proxyStateProvider).isStart, isFalse);
    expect(setup.listenerCalls, [true, false]);
  });

  test(
    'a failed host start rolls back and reaches the panel as an error',
    () async {
      setup.failStart = true;

      await expectLater(
        client.setRunning(true),
        throwsA(isA<CoreMethodException>()),
      );

      expect(container.read(isStartProvider), isFalse);
      expect(await client.getStartTime(), isNull);
    },
  );

  test(
    'profile application runs on the host and malformed actions are refused',
    () async {
      expect(await client.applyProfile(), isTrue);
      expect(setup.applies, 1);
      await expectLater(
        handlePanelHostAction(container.read, 'panel.setRunning', 'true'),
        throwsArgumentError,
      );
      expect(setup.listenerCalls, isEmpty);
    },
  );
}
