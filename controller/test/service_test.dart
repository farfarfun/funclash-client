import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/remote/panel_address.dart';
import 'package:funclash/remote/panel_service.dart';

void main() {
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
          'picks': {'Proxy': 'Tokyo'},
          'quota': {'total': 100, 'download': 75},
        },
      ],
    });
    final profile = service.profiles.single;
    expect(profile.id, service.active);
    expect(profile.url, isEmpty);
    expect(profile.selectedMap['Proxy'], 'Tokyo');
    expect(profile.subscriptionInfo!.download, 75);
    expect(service.running, isTrue);
  });
}
