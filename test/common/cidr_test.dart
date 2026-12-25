import 'package:funclash/common/cidr.dart';
import 'package:funclash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  setUpAll(initEditorNative);
  test('invalid prefix formats cannot expand or subtract routes', () async {
    expect(await subtractCidrsTask(['10.0.0.0/8'], ['10.0.0.0/0x8', '10.0.0.0/+8']), ['10.0.0.0/8']);
  });

  test('cuts a block out of a range as the fewest covering blocks', () async {
    expect(await subtractCidrsTask(['0.0.0.0/0'], ['10.0.0.0/8']), [
      '0.0.0.0/5',
      '8.0.0.0/7',
      '11.0.0.0/8',
      '12.0.0.0/6',
      '16.0.0.0/4',
      '32.0.0.0/3',
      '64.0.0.0/2',
      '128.0.0.0/1',
    ]);
  });

  test('a family without an included block counts as whole on request', () async {
    expect(
      await subtractCidrsTask(['10.0.0.0/8'], ['10.1.0.0/16']),
      isNot(contains('::/0')),
    );
    expect(await subtractCidrsTask(['10.0.0.0/8'], const [], wholeWhenEmpty: true), [
      '10.0.0.0/8',
      '::/0',
    ]);
  });

  test('a CIDR is read as strictly as the core reads a prefix', () {
    for (final value in [
      '192.168.1.5/24',
      '0.0.0.0/0',
      'fd00::/8',
      '::ffff:1.2.3.4/96',
    ]) {
      expect(isCidr(value), isTrue, reason: value);
    }
    for (final value in [
      '192.168.1.5',
      '192.168.1.0/33',
      '192.168.01.0/24',
      '192.168.1.0/024',
      ' 10.0.0.0/8',
      '10.0.0.0/8 ',
      '10.0.0/8',
      'fe80::1%eth0/64',
      'fd00::/129',
    ]) {
      expect(isCidr(value), isFalse, reason: value);
    }
  });

  test('merges overlapping blocks and ignores what does not parse', () async {
    expect(await subtractCidrsTask(['10.0.0.0/8', 'bad', '10.1.0.0/16'], const []), [
      '10.0.0.0/8',
    ]);
  });

  test('bypassing private ranges covers exactly the rest of both families', () async {
    final privateRouteAddress = const Tun().getRealTun(bypassPrivateRoute: true).routeExcludeAddress;
    final routes = await subtractCidrsTask(
      const [],
      privateRouteAddress,
      wholeWhenEmpty: true,
    );

    expect(routes, hasLength(87));
    expect(await subtractCidrsTask(privateRouteAddress, routes), privateRouteAddress);
    expect(
      await subtractCidrsTask(
        const ['0.0.0.0/0', '::/0'],
        [...routes, ...privateRouteAddress],
      ),
      isEmpty,
    );
  });

  test('an include list wholly excluded leaves that family unrouted', () async {
    final routes = await const Tun(
      routeAddress: ['192.168.1.0/24'],
    ).vpnRouteAddress(bypassPrivateRoute: true);

    expect(routes, isNotEmpty);
    expect(routes.where((route) => !route.contains(':')), isEmpty);
    expect(
      await const Tun().vpnRouteAddress(bypassPrivateRoute: false),
      ['0.0.0.0/0', '::/0'],
    );
    expect(
      await const Tun(
        routeAddress: ['10.0.0.0/8', 'fd00::/8'],
      ).vpnRouteAddress(bypassPrivateRoute: true),
      isEmpty,
    );
  });

  test('subtracts both families through the native API', () async {
    expect(
      await subtractCidrsTask(
        ['10.0.0.0/8', '2001:db8::/32'],
        ['10.0.0.0/9', '2001:db8:8000::/33'],
      ),
      ['10.128.0.0/9', '2001:db8::/33'],
    );
  });
}
