import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash/providers/route_state.dart';
import 'package:funclash/providers/action.dart';
import 'package:funclash/providers/app.dart';

import 'package:funclash/common/network.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAddress implements InterfaceAddress {
  _FakeAddress(this.address, this.type);

  @override
  final String address;

  @override
  final InternetAddressType type;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeInterface implements NetworkInterface {
  _FakeInterface(this.name, this.addresses);

  @override
  final String name;

  @override
  final List<InterfaceAddress> addresses;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

InterfaceAddress _v4(String address) =>
    _FakeAddress(address, InternetAddressType.IPv4);

InterfaceAddress _v6(String address) =>
    _FakeAddress(address, InternetAddressType.IPv6);

void main() {
  tearDown(() {
    listNetworkInterfaces = ({bool includeLoopback = false}) =>
        NetworkInterface.list(includeLoopback: includeLoopback);
  });

  void listing(List<NetworkInterface> interfaces) {
    listNetworkInterfaces = ({bool includeLoopback = false}) async =>
        interfaces;
  }

  group('isWifi', () {
    test('recognises the usual wireless interface names', () {
      for (final name in ['wlan0', 'Wi-Fi', 'WLAN1', 'en0', 'eth0', 'ETH0']) {
        expect(_FakeInterface(name, const []).isWifi, isTrue, reason: name);
      }
    });

    test('does not match an unrelated or suffixed interface', () {
      for (final name in ['en1', 'eth1', 'utun3', 'lo0', '']) {
        expect(_FakeInterface(name, const []).isWifi, isFalse, reason: name);
      }
    });
  });

  test('includesIPv4 only counts IPv4 addresses', () {
    expect(_FakeInterface('en1', [_v4('10.0.0.2')]).includesIPv4, isTrue);
    expect(_FakeInterface('en1', [_v6('fe80::1')]).includesIPv4, isFalse);
    expect(_FakeInterface('en1', const []).includesIPv4, isFalse);
  });

  test('isIPv4 reads the address type', () {
    expect(_v4('10.0.0.2').isIPv4, isTrue);
    expect(_v6('fe80::1').isIPv4, isFalse);
  });

  test('late address lookup cannot overwrite the new network', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final started = Completer<void>();
    final old = Completer<List<NetworkInterface>>();
    listNetworkInterfaces = ({bool includeLoopback = false}) {
      started.complete();
      return old.future;
    };
    final action = container.read(systemActionProvider.notifier);
    final pending = action.updateLocalIp();
    await started.future;
    listing([_FakeInterface('en0', [_v4('10.0.0.2')])]);
    await action.updateLocalIp();
    old.complete([_FakeInterface('en0', [_v4('10.0.0.1')])]);
    await pending;
    expect(container.read(localIpProvider), '10.0.0.2');
  });

  test('extra adapters preserve probes while an address or transport change refreshes them', () async {
    final container = ProviderContainer(overrides: [
      routeTrackerProvider.overrideWithBuild((_, _) => const RouteState(proxied: false)),
    ]);
    addTearDown(container.dispose);
    final action = container.read(systemActionProvider.notifier);
    int epoch() => container.read(routeTrackerProvider).hostEpoch;
    final wifi = _FakeInterface('en0', [_v4('10.0.0.1')]);
    listing([wifi]);
    await action.updateLocalIp([ConnectivityResult.wifi]);
    final initial = epoch();
    listing([_FakeInterface('bridge0', [_v4('10.5.0.1')]), wifi]);
    await action.updateLocalIp([ConnectivityResult.other, ConnectivityResult.wifi]);
    expect(epoch(), initial);
    await action.updateLocalIp([ConnectivityResult.mobile]);
    expect(epoch(), initial + 1);
    listing([_FakeInterface('mobile', [_v4('10.0.0.2')])]);
    await action.updateLocalIp();
    expect(epoch(), initial + 2);
  });

  group('getLocalIpAddress', () {
    test('Teredo tunneling addresses cannot displace a LAN address', () async {
      listing([
        _FakeInterface('Teredo Tunneling Pseudo-Interface', [_v6('fe80::12')]),
        _FakeInterface('adapter', [_v6('2001:0:1::2')]),
        _FakeInterface('lan', [_v6('fd00::2')]),
      ]);
      expect(await getLocalIpAddress(), 'fd00::2');
    });

    test('prefers a wireless interface over a wired one', () async {
      listing([
        _FakeInterface('utun0', [_v4('10.9.0.1')]),
        _FakeInterface('wlan0', [_v4('192.168.1.20')]),
      ]);

      expect(await getLocalIpAddress(), '192.168.1.20');
    });

    test(
      'prefers an IPv4-carrying interface when neither is wireless',
      () async {
        listing([
          _FakeInterface('utun0', [_v6('fe80::1')]),
          _FakeInterface('utun1', [_v4('10.9.0.1')]),
        ]);

        expect(await getLocalIpAddress(), '10.9.0.1');
      },
    );

    test('prefers the IPv4 address inside the chosen interface', () async {
      listing([
        _FakeInterface('wlan0', [_v6('fe80::1'), _v4('192.168.1.20')]),
      ]);

      expect(await getLocalIpAddress(), '192.168.1.20');
    });

    test('skips an interface that carries no address at all', () async {
      listing([
        _FakeInterface('wlan0', const []),
        _FakeInterface('utun0', [_v4('10.9.0.1')]),
      ]);

      expect(await getLocalIpAddress(), '10.9.0.1');
    });

    test('returns an empty string when nothing is listed', () async {
      listing([]);

      expect(await getLocalIpAddress(), '');
    });

    test('never asks for the loopback interface', () async {
      bool? asked;
      listNetworkInterfaces = ({bool includeLoopback = false}) async {
        asked = includeLoopback;
        return [];
      };

      await getLocalIpAddress();

      expect(asked, isFalse);
    });
  });
}
