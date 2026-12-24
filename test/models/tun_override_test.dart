import 'dart:convert';

import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;
import 'package:test/test.dart';

ProfileOverrides _decode(Map<String, Object?> json) {
  return ProfileOverrides.fromJson(
    jsonDecode(jsonEncode(json)) as Map<String, Object?>,
  );
}

void main() {
  setUpAll(initEditorNative);
  test('no TunOverrideKey is one the network settings write', () {
    final networkKeys = defaultTun.toJson().keys.toSet();

    for (final key in TunOverrideKey.values) {
      expect(networkKeys, isNot(contains(key.path)));
    }
  });

  group('ProfileTun.overrideJson', () {
    test('emits only the selected keys', () {
      const tun = ProfileTun(
        disableIcmpForwarding: true,
        excludeInterface: ['docker0'],
      );

      expect(tun.overrideJson({TunOverrideKey.excludeInterface}), {
        'exclude-interface': ['docker0'],
      });
      expect(tun.overrideJson({}), isEmpty);
    });

    test('redirect and device exclusions round trip as separate keys', () {
      const tun = ProfileTun(autoRedirect: true, excludeMacAddress: ['02:00:00:00:00:01']);
      final json = tun.overrideJson({TunOverrideKey.autoRedirect, TunOverrideKey.excludeMacAddress});
      expect(json['auto-redirect'], isTrue);
      expect(json['exclude-mac-address'], tun.excludeMacAddress);
      expect(ProfileTun.fromJson(json), tun);
    });

    test('a list key without items writes nothing', () {
      expect(
        const ProfileTun().overrideJson({
          TunOverrideKey.disableIcmpForwarding,
          TunOverrideKey.excludeInterface,
        }),
        {'disable-icmp-forwarding': false},
      );
    });
  });

  group('ProfileOverrides.tunOverrideKeys', () {
    test('round-trips as key paths', () {
      const config = ProfileOverrides(
        tun: ProfileTun(excludeInterface: ['docker0']),
        tunOverrideKeys: {TunOverrideKey.excludeInterface},
      );
      final json = config.toJson();

      expect(json['tun-override-keys'], ['exclude-interface']);
      expect(_decode(json), config);
    });

    test('a config saved before the section overrides nothing', () {
      final json = const ProfileOverrides().toJson()
        ..remove('tun')
        ..remove('tun-override-keys');
      final config = _decode(json);

      expect(config.tunOverrideKeys, isEmpty);
      expect(config.tun, defaultProfileTun);
    });

    test('a key this build does not know is dropped, not the config', () {
      final json = const ProfileOverrides(
        tun: ProfileTun(disableIcmpForwarding: true),
      ).toJson();
      json['tun-override-keys'] = [
        'disable-icmp-forwarding',
        'key-from-a-newer-build',
      ];
      final config = _decode(json);

      expect(config.tunOverrideKeys, {TunOverrideKey.disableIcmpForwarding});
      expect(config.tun.disableIcmpForwarding, isTrue);
    });
  });
}
