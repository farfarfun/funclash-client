part of '../state.dart';

Map<String, Object> customImportCapabilities() => {
  'reserved': reservedCustomProxyNames.toList(),
  'actions': [for (final action in RuleAction.values) action.value],
  'overrides': {
    'dns': [for (final key in DnsOverrideKey.values) key.path],
    'ntp': [for (final key in NtpOverrideKey.values) key.path],
    'sniffer': [for (final key in SnifferOverrideKey.values) key.path],
    'tun': [for (final key in TunOverrideKey.values) key.path],
  },
};
