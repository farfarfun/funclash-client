import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/remote/endpoint.dart';
import 'package:funclash/remote/protocol.dart';

void main() {
  test('management secrets stay in the fragment and out of the bridge URL', () {
    final pin = 'af' * 32;
    final target = Endpoint.parse(
      'https://192.168.1.2:8818/#token=s3cr3t&sha256=$pin',
    )!;
    expect(target.socket.toString(), 'wss://192.168.1.2:8818/bridge');
    expect(target.fingerprint, pin);
    final share = 'https://192.168.1.2:8818/#sha256=$pin';
    expect(Endpoint.parse(share), isNull);
    expect(
      Endpoint.sharingAddress(share)!.withToken('s3cr3t').link,
      target.link,
    );
    expect(Endpoint.sharingAddress(target.link), isNull);
    expect(Command.pair('phone').request('1')['arguments'], 'phone');
    expect(Endpoint.parse(target.link)?.token, 's3cr3t');
    expect(Endpoint.parse(target.link)?.fingerprint, pin);
    for (final raw in [
      'http://192.168.1.2/#token=x',
      'https://nas/?token=x',
      'https://a:b@nas/#token=x',
      'https://nas/#token=x&sha256=abcd',
      'https://nas/',
    ]) {
      expect(Endpoint.parse(raw), isNull);
    }
    expect(
      Endpoint.parse('http://127.0.0.1:4000/#token=x')?.socket.scheme,
      'ws',
    );
  });

  test(
    'independent hosts use separate selectors and synchronization state',
    () {
      final first = DeviceStatus({
        'profiles': [
          {'id': 'n1', 'label': 'Office'},
        ],
        'active': 'n1',
        'startedAt': 1,
        'webDav': {'configured': true, 'auto': true},
        'mode': 'global',
      });
      final second = DeviceStatus({
        'profiles': [],
        'mode': 'rule',
        'webDav': {'configured': false},
      });
      expect(first.group, 'GLOBAL');
      expect(first.running && first.automatic, isTrue);
      expect(second.running || second.configured, isFalse);
      expect(Command.choose(first.active!, first.group, 'East').request('8'), {
        'method': 'panel.selectProxy',
        'arguments': {'profileId': 'n1', 'group': 'GLOBAL', 'proxy': 'East'},
        'id': '8',
      });
      expect(
        Command.restore.request('9')['method'],
        'panel.restoreSubscriptions',
      );
    },
  );
}
