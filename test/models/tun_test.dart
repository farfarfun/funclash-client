import 'package:funclash/models/models.dart';
import 'package:test/test.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

const privateRouteAddress = [
  '0.0.0.0/8',
  '10.0.0.0/8',
  '100.64.0.0/10',
  '127.0.0.0/8',
  '169.254.0.0/16',
  '172.16.0.0/12',
  '192.168.0.0/16',
  '224.0.0.0/4',
  '255.255.255.255/32',
  'fc00::/7',
  'fe80::/10',
  'ff00::/8',
];

void main() {
  setUpAll(initEditorNative);
  test('a saved zero MTU or empty congestion control reads as the default', () {
    final tun = Tun.fromJson({'mtu': 0, 'congestion-controller': ''});

    expect(tun.mtu, defaultTunMtu);
    expect(tun.congestionController, defaultCongestionController);
  });

  test('a saved MTU outside what a TUN interface accepts is clamped', () {
    expect(Tun.fromJson({'mtu': 70000}).mtu, maxTunMtu);
    expect(Tun.fromJson({'mtu': 576}).mtu, minTunMtu);
    expect(Tun.fromJson({'mtu': 1500}).mtu, 1500);
  });

  test('the core keeps the route list and gets private ranges excluded', () {
    final tun = const Tun(
      routeAddress: ['1.0.0.0/8'],
      routeExcludeAddress: ['1.1.1.0/24'],
    ).getRealTun(bypassPrivateRoute: true);

    expect(tun.autoRoute, isTrue);
    expect(tun.routeAddress, ['1.0.0.0/8']);
    expect(tun.routeExcludeAddress, ['1.1.1.0/24', ...privateRouteAddress]);
  });
}
