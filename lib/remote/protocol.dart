import 'dart:convert';

typedef Json = Map<String, dynamic>;
typedef Subscription = ({String id, String label, int? updated, Json? quota});
typedef Usage = ({int up, int down, int sent, int received});
typedef Selector = ({
  List<String> names,
  String? current,
  Map<String, String> types,
});

enum Routing { rule, global, direct }

final class DeviceStatus {
  DeviceStatus(Json value)
    : active = value['active'] as String?,
      mode = Routing.values.byName(value['mode'] as String),
      started = value['startedAt'] as int?,
      profiles = List.unmodifiable([
        for (final item in value['profiles'] as List)
          (
            id: item['id'] as String,
            label: item['label'] as String,
            updated: item['updated'] as int?,
            quota: item['quota'] as Json?,
          ),
      ]),
      davAvailable = value['webDav'] != null,
      configured = value['webDav']?['configured'] == true,
      automatic = value['webDav']?['auto'] == true,
      syncFailed = value['webDav']?['failed'] == true,
      synced = switch (value['webDav']?['lastSync']) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => null,
      };

  final String? active;
  final Routing mode;
  final int? started;
  bool get running => started != null;
  final List<Subscription> profiles;
  final bool davAvailable;
  final bool configured;
  final bool automatic;
  final bool syncFailed;
  final DateTime? synced;

  String get group => mode == Routing.global ? 'GLOBAL' : 'Proxy';
}

Selector readSelector((Json, String) input) {
  final (response, group) = input;
  final data = response['proxies'][group] as Json;
  return (
    names: List<String>.from(data['all'] as List),
    current: data['now'] as String?,
    types: {
      for (final name in data['all'] as List)
        name as String: response['proxies'][name]?['type'] as String? ?? '',
    },
  );
}

Usage readUsage(Json stats) => (
  up: stats['rate']['up'] as int,
  down: stats['rate']['down'] as int,
  sent: stats['total']['up'] as int,
  received: stats['total']['down'] as int,
);

Json decodeFrame(String text) => jsonDecode(text) as Json;

final class Command {
  const Command(this.name, [this.input]);

  final String name;
  final Object? input;

  static Command running(bool enabled) => Command('panel.setRunning', enabled);
  static Command mode(Routing mode) => Command('panel.setMode', mode.name);
  static Command subscribe(String url, String label) =>
      Command('panel.importSubscription', {'url': url, 'label': label});
  static Command activate(String id) => Command('panel.activateProfile', id);
  static Command refresh(String id) => Command('panel.updateSubscription', id);
  static Command remove(String id) => Command('panel.deleteSubscription', id);
  static Command choose(String profile, String group, String member) => Command(
    'panel.selectProxy',
    {'profileId': profile, 'group': group, 'proxy': member},
  );
  static Command activity(String page) => Command('panel.activity', page);
  static Command delays(String profile, List<String> names) =>
      Command('panel.delays', {'profileId': profile, 'nodes': names});
  static const devices = Command('panel.devices');
  static Command pair(String label) => Command('panel.pair', label);
  static Command revoke(String id) => Command('panel.revoke', id);
  static Command webDav(
    String uri,
    String user,
    String password,
    String passphrase,
  ) => Command('panel.setWebDav', {
    'uri': uri,
    'user': user,
    'password': password,
    'passphrase': passphrase,
  });
  static Command automatic(bool enable) =>
      Command('panel.setWebDavAuto', enable);
  static const forget = Command('panel.setWebDav');
  static const backup = Command('panel.backupSubscriptions');
  static const restore = Command('panel.restoreSubscriptions');
  static const restart = Command('panel.restartCore');
  static const proxies = Command('getProxies');

  Json request(String id) => {'id': id, 'method': name, 'arguments': input};
}
