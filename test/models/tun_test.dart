import 'package:funclash/models/models.dart';
import 'package:test/test.dart';

void main() {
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
