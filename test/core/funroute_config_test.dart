import 'dart:convert';
import 'dart:io';

import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:test/test.dart';

void main() {
  final file = File('core/tests/profile.json');
  final profile = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

  Set<String> paths(String section, {String? nested}) {
    final fields = profile[section] as Map<String, dynamic>;
    return {
      for (final key in fields.keys)
        if (key != nested)
          key
        else
          for (final child in (fields[key] as Map).keys) '$key.$child',
    };
  }

  test('the FunRoute fixture exercises every profile override', () {
    expect(
      paths('dns', nested: 'fallback-filter'),
      DnsOverrideKey.values.map((key) => key.path).toSet(),
    );
    expect(
      paths('sniffer', nested: 'sniff'),
      SnifferOverrideKey.values.map((key) => key.path).toSet(),
    );
    expect(paths('ntp'), NtpOverrideKey.values.map((key) => key.path).toSet());
    expect(paths('tun'), {
      ...defaultTun.toJson().keys,
      for (final key in TunOverrideKey.values) key.path,
    });
  });

  test('the profile uses the client DNS baseline and NTP defaults', () {
    expect(profile['ntp'], defaultNtp.toJson());
    final dns = profile['dns'] as Map<String, dynamic>;
    expect(dns, containsPair('enable', baselineDns.enable));
    expect(dns['nameserver'], baselineDns.nameserver);
    expect(dns['enhanced-mode'], 'fake-ip');
  });
}
