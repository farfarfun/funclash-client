import 'dart:convert';

typedef GroupPlanner = Future<String> Function(String request);

Future<List<G>> orderedGroups<G, P>({
  required GroupPlanner plan,
  required Map<String, dynamic> proxies,
  required List<String> all,
  required String sort,
  required Map<String, Map<String, int?>> delays,
  required Map<String, String> selected,
  required String defaultUrl,
  required P Function(Map<String, dynamic>) proxy,
  required G Function(Map<String, dynamic>, List<P>) group,
}) async {
  if (proxies.isEmpty) return [];
  final request = jsonEncode({
    'all': all,
    'proxies': proxies,
    'sort': sort,
    if (sort == 'delay') ...{
      'delays': delays,
      'selected': selected,
      'defaultUrl': defaultUrl,
    },
  });
  final order = jsonDecode(await plan(request)) as List;
  final members = <String, P>{};
  return [
    for (final row in order.cast<List>())
      group(
        Map<String, dynamic>.from(proxies[row.first] as Map)..remove('all'),
        [
          for (final name in (row.last as List).cast<String>())
            members.putIfAbsent(
              name,
              () => proxy(proxies[name] as Map<String, dynamic>),
            ),
        ],
      ),
  ];
}
