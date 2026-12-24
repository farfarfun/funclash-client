import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/models/core.dart';
import 'package:funclash_controller/remote/panel_address.dart';
import 'package:funclash_controller/remote/panel_service.dart';

void main() {
  test('TUN retries require an explicit denial on a capable running host', () {
    PanelService host({bool supports = true, bool running = true, String? state}) =>
        PanelService.fromJson({
          'mode': 'rule', 'profiles': [],
          if (running) 'startedAt': 123,
          if (supports) 'supportsTunRetry': true,
          'tunAuthorization': state,
        });
    expect(host().tunEnabled, isNull);
    expect(host().canRetryTun, isFalse);
    expect(host(state: 'denied').canRetryTun, isTrue);
    expect(host(state: 'denied', supports: false).canRetryTun, isFalse);
    expect(host(state: 'denied', running: false).canRetryTun, isFalse);
  });

  test('only display explicit numeric service versions', () {
    PanelService host([Object? version]) => PanelService.fromJson({
      'mode': 'rule',
      'profiles': [],
      if (version != null) 'serviceVersion': version,
    });
    expect(host().version, isNull);
    expect(host().supportsActivityPages, isFalse);
    expect(PanelService.fromJson({
      'mode': 'rule', 'profiles': [], 'supportsActivityPages': true,
    }).supportsActivityPages, isTrue);
    expect(host('3.0.13').version, '3.0.13');
    expect(host('https://invalid/#token').version, isNull);
    expect(host(2).version, isNull);
  });

  test(
    'remote controls preserve group order and skip non-selectable entries',
    () {
      const group = {
        'all': ['node'],
        'now': 'node',
      };
      const data = ProxiesData(
        all: ['GLOBAL', 'Work', 'node', 'Hidden', 'Balance', 'Auto'],
        proxies: {
          'GLOBAL': group,
          'Work': group,
          'node': {'type': 'Direct'},
          'Hidden': {...group, 'hidden': true},
          'Balance': {
            'all': ['node'],
          },
          'Auto': group,
        },
      );
      List<String> groups(String mode) =>
          PanelService.fromJson({'mode': mode, 'profiles': []}).groups(data);
      expect(groups('rule'), ['Work', 'Auto']);
      expect(groups('global'), ['GLOBAL']);
      expect(groups('direct'), isEmpty);
    },
  );

  test('only profiles with remote providers on a capable host have a menu', () {
    PanelService service(bool supported) => PanelService.fromJson({
      'mode': 'rule',
      if (supported) 'supportsProviders': true,
      'profiles': [
        {'id': '1', 'label': 'Work', 'hasProviders': true},
        {'id': '2', 'label': 'Home'},
      ],
    });
    expect(service(false).providerProfiles, isEmpty);
    expect(service(true).providerProfiles, {1});
  });

  test('controller links keep tokens off HTTP outside loopback', () {
    expect(serviceAddress('http://nas/#token=test'), isNull);
    expect(serviceAddress('https://nas/#token=test&sha256=invalid'), isNull);
    final page = serviceAddress('http://127.0.0.1:9000/#token=test')!;
    expect(bridgeBeside(page).toString(), 'ws://127.0.0.1:9000/bridge');
  });

  test('v2 snapshots keep profile identity, picks and quota without a URL', () {
    final service = PanelService.fromJson({
      'mode': 'rule',
      'startedAt': 1777777777000,
      'active': '1777777777001',
      'profiles': [
        {
          'id': '1777777777001',
          'label': 'Office',
          'settings': {
            'airportUrl': 'https://example.org',
            'autoUpdate': false,
            'intervalMinutes': 90,
          },
          'picks': {'Proxy': 'Tokyo'},
          'quota': {'total': 100, 'download': 75},
        },
      ],
    });
    final profile = service.profiles.single;
    expect(profile.id, service.active);
    expect(profile.url, isEmpty);
    expect(profile.airportUrl, 'https://example.org');
    expect(profile.autoUpdate, isFalse);
    expect(profile.autoUpdateDuration.inMinutes, 90);
    expect(profile.selectedMap['Proxy'], 'Tokyo');
    expect(profile.subscriptionInfo!.download, 75);
    expect(service.running, isTrue);
  });
}
