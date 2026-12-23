part of 'database.dart';

typedef _Row = Map<String, dynamic>;

int? _seconds(DateTime? value) =>
    value == null ? null : value.millisecondsSinceEpoch ~/ 1000;

DateTime? _date(Object? value) =>
    value is int ? DateTime.fromMillisecondsSinceEpoch(value * 1000) : null;

_Row _encode(Object? value) => switch (value) {
  Profile p => {
    ...p.toJson(),
    'autoUpdateDurationMillis': p.autoUpdateDuration.inMilliseconds,
    'lastUpdateDate': _seconds(p.lastUpdateDate),
    'overrides': p.overrides == const ProfileOverrides() ? null : p.overrides,
  },
  Script s => {...s.toJson(), 'lastUpdateTime': _seconds(s.lastUpdateTime)},
  Rule r => {...r.toJson(), 'profileId': r.profileId},
  ProxyGroup g => g.toJson(),
  CustomProxy p => p.toJson(),
  DisabledRule d => {'profileId': d.profileId, 'ruleId': d.ruleId},
  ProxyDialer d => {
    'profileId': d.profileId,
    'proxyId': d.proxyId,
    'target': d.target,
  },
  ClashProvider p => {
    'id': p.id,
    'label': p.label,
    'url': p.url,
    'behavior': p.behavior.name,
    'format': p.format.name,
    'order': p.order,
  },
  IconSet s => {
    'id': s.id,
    'name': s.name,
    'url': s.url,
    'icons': s.icons,
    'lastUpdateTime': _seconds(s.lastUpdateTime),
    'order': s.order,
  },
  _ => (value as dynamic).toJson() as _Row,
};

Profile _profile(_Row row) => Profile.fromJson({
  ...row,
  'lastUpdateDate': _date(row['lastUpdateDate'])?.toIso8601String(),
  'autoUpdateDuration': (row['autoUpdateDurationMillis'] as int) * 1000,
});

ProxyGroup _group(_Row row) {
  const keys = {'id', 'name', 'type', 'proxies', 'use', 'order', 'profileId'};
  final options = {...row}..removeWhere((key, _) => keys.contains(key));
  return decodeSalvaging(
    'proxy group options',
    options,
    (fields) => ProxyGroup.fromJson({
      ...fields,
      for (final key in keys) key: row[key],
    }),
  );
}

Object _decode(String table, _Row row) => switch (table) {
  'profiles' => _profile(row),
  'scripts' => Script(
    id: row['id'],
    label: row['label'],
    lastUpdateTime: _date(row['lastUpdateTime'])!,
    url: row['url'],
    order: row['order'],
  ),
  'rules' => Rule.fromJson(row).copyWith(profileId: row['profileId']),
  'proxy_groups' => _group(row),
  'disabled_rules' => DisabledRule(
    profileId: row['profileId'],
    ruleId: row['ruleId'],
  ),
  'proxy_dialers' => ProxyDialer(
    profileId: row['profileId'],
    proxyId: row['proxyId'],
    target: row['target'],
  ),
  'clash_providers' => ClashProvider(
    id: row['id'],
    label: row['label'],
    url: row['url'],
    behavior: RuleProviderBehavior.values.byName(row['behavior'] ?? 'classical'),
    format: RuleProviderFormat.values.byName(row['format'] ?? 'yaml'),
    order: row['order'],
  ),
  'custom_proxies' => CustomProxy(
    id: row['id'],
    definition: row['definition'] as _Row,
    order: row['order'],
    emptyOptions: {
      for (final field in row['emptyOptions'] ?? const [])
        ?_proxyFields[field],
    },
  ),
  'icon_sets' => IconSet(
    id: row['id'],
    name: row['name'],
    url: row['url'],
    icons: [for (final icon in row['icons']) IconSetIcon.fromJson(icon)],
    order: row['order'],
    lastUpdateTime: _date(row['lastUpdateTime']),
  ),
  'icon_records' => (url: row['url'] as String, lastAccessed: row['lastAccessed'] as int),
  _ => throw ArgumentError('Unsupported table'),
};

final _proxyFields = ProxyField.values.asNameMap();

List<Object> _readRows((String, String) input) {
  final (table, source) = input;
  final out = <Object>[];
  for (final row in jsonDecode(source) as List) {
    try {
      out.add(_decode(table, row));
    } catch (_) {
      if (table == 'rules' || table == 'proxy_groups') rethrow;
      commonPrint.log('Skipped unreadable $table row', logLevel: LogLevel.warning);
    }
  }
  return out;
}

String _encodeRequest(_Row request) => jsonEncode(request, toEncodable: _encode);
