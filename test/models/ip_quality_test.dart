import 'dart:convert';

import 'package:funclash/common/rust_runtime.dart' show invokeApi;
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

Future<IpQualityLevel> _level(
  String type, {
  bool proxy = false,
  bool vpn = false,
  bool tor = false,
  bool abuser = false,
}) async {
  Object? state;
  Future<Map<String, dynamic>> next(Map<String, dynamic> event) async {
    final result = jsonDecode(await invokeApi(jsonEncode({
      'op': 'quality',
      'ip': '203.0.113.9',
      if (state != null) 'state': state,
      'event': event,
    }))) as Map<String, dynamic>;
    state = result['state'];
    return result;
  }

  await next({});
  await next({'hedge': 1});
  await next({'hedge': 2});
  final response = await next({
    'source': 'ipApiIs',
    'status': 200,
    'body': jsonEncode({
      'company': {'type': type},
      'is_mobile': type == 'mobile',
      'is_proxy': proxy,
      'is_vpn': vpn,
      'is_tor': tor,
      'is_abuser': abuser,
    }),
  });
  return IpQuality.fromJson(response['quality'] as Map<String, dynamic>).level;
}

void main() {
  setUpAll(initEditorNative);
  test('residential, mobile and business addresses are good', () async {
    for (final type in ['isp', 'mobile', 'business']) {
      expect(await _level(type), IpQualityLevel.good);
    }
  });

  test('hosting stays normal even with proxy and VPN flags', () async {
    expect(await _level('hosting'), IpQualityLevel.normal);
    expect(
      await _level('hosting', proxy: true, vpn: true),
      IpQualityLevel.normal,
    );
  });

  test('Tor exits and abusers are risky whatever their type', () async {
    expect(await _level('isp', tor: true), IpQualityLevel.risky);
    expect(await _level('business', abuser: true), IpQualityLevel.risky);
  });
}
