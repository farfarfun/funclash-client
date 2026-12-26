import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/core.dart';
import 'package:funclash_controller/models/profile.dart';

typedef RemoteProfile = Profile;

final class PanelWebDav {
  PanelWebDav.fromJson(Map<String, dynamic> data)
    : configured = data['configured'] == true,
      auto = data['auto'] == true,
      failed = data['failed'] == true,
      lastSync = switch (data['lastSync']) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => null,
      };

  final bool configured;
  final bool auto;
  final bool failed;
  final DateTime? lastSync;
}

final class PanelService {
  PanelService.fromJson(Map<String, dynamic> data)
    : version = switch (data['serviceVersion']) {
        final String value when RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$').hasMatch(value) => value,
        _ => null,
      },
      profiles = [
        for (final profile in data['profiles'] as List)
          Profile(
            id: int.parse(profile['id'] as String),
            label: profile['label'] as String,
            type: switch (profile['kind']) {
              'custom' => ProfileType.custom,
              'file' => ProfileType.file,
              _ => ProfileType.url,
            },
            airportUrl: profile['settings']?['airportUrl'] as String? ?? '',
            autoUpdate: profile['settings']?['autoUpdate'] as bool? ?? true,
            autoUpdateDuration: Duration(
              minutes: profile['settings']?['intervalMinutes'] as int? ?? 1440,
            ),
            selectedMap: Map<String, String>.from(
              profile['picks'] as Map? ?? {},
            ),
            lastUpdateDate: profile['updated'] == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    profile['updated'] as int,
                  ),
            subscriptionInfo: profile['quota'] is Map<String, dynamic>
                ? SubscriptionInfo.fromJson(
                    profile['quota'] as Map<String, dynamic>,
                  )
                : null,
          ),
      ],
      active = int.tryParse(data['active'] as String? ?? ''),
      webDav = switch (data['webDav']) {
        final Map<String, dynamic> dav => PanelWebDav.fromJson(dav),
        _ => null,
      },
      supportsTrafficHistory = data['supportsTrafficHistory'] == true,
      supportsTunRetry = data['supportsTunRetry'] == true,
      tunEnabled = data['tunEnabled'] as bool?,
      tunAuthorization = data['tunAuthorization'] as String?,
      supportsLiveSearch = data['supportsLiveSearch'] == true,
      supportsActivityPages = data['supportsActivityPages'] == true,
      supportsDelayDetails = data['supportsDelayDetails'] == true,
      supportsProviders = data['supportsProviders'] == true,
      rollbackProfiles = {
        for (final profile in data['profiles'] as List)
          if (profile['canRollback'] == true && profile['updated'] is int)
            int.parse(profile['id'] as String): profile['updated'] as int,
      },
      providerProfiles = {
        if (data['supportsProviders'] == true)
          for (final profile in data['profiles'] as List)
            if (profile['hasProviders'] == true)
              int.parse(profile['id'] as String),
      },
      supportsDnsOverrides = data['supportsDnsOverrides'] == true,
      supportsSubscriptionRevision = data['supportsSubscriptionRevision'] == true,
      supportsAddedRules = data['supportsAddedRules'] == true,
      mode = Mode.values.byName(data['mode'] as String),
      startedAt = data['startedAt'] as int?;

  final String? version;
  final List<RemoteProfile> profiles;
  final int? active;
  final PanelWebDav? webDav;
  final Mode mode;
  final bool supportsAddedRules;
  final bool supportsSubscriptionRevision;
  final bool supportsActivityPages;
  final bool supportsTrafficHistory;
  final bool supportsTunRetry;
  final bool? tunEnabled;
  bool get canRetryTun => supportsTunRetry && running && tunAuthorization == 'denied';
  final String? tunAuthorization;
  final bool supportsLiveSearch;
  final bool supportsDelayDetails;
  final bool supportsProviders;
  final Map<int, int> rollbackProfiles;
  final Set<int> providerProfiles;
  final bool supportsDnsOverrides;
  final int? startedAt;
  bool get running => startedAt != null;

  List<String> groups(ProxiesData data) {
    if (mode == Mode.direct) return const [];
    return [
      for (final name in data.all)
        if (data.proxies[name] case {'all': List _, 'now': String _}
            when (name == 'GLOBAL') == (mode == Mode.global) &&
                data.proxies[name]['hidden'] != true)
          name,
    ];
  }
}
