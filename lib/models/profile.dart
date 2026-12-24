import 'dart:convert';
import 'dart:typed_data';

import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash_controller/common/subscription_quota.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import 'clash_config.dart';

part 'generated/profile.freezed.dart';
part 'generated/profile.g.dart';

typedef ValidateConfig =
    Future<String> Function(String path, String ageSecretKey);

typedef CommitProfile = Future<void> Function(Profile profile, String path);

@freezed
abstract class SubscriptionInfo with _$SubscriptionInfo {
  const factory SubscriptionInfo({
    @Default(0) int upload,
    @Default(0) int download,
    @Default(0) int total,
    @Default(0) int expire,
    @JsonKey(includeIfNull: false) Map<String, int>? sample,
  }) = _SubscriptionInfo;

  factory SubscriptionInfo.fromJson(Map<String, Object?> json) =>
      _$SubscriptionInfoFromJson(json);

  factory SubscriptionInfo.formHString(String? info) =>
      info == null || info.isEmpty
          ? const SubscriptionInfo()
          : SubscriptionInfo.fromJson(
              jsonDecode(profileDecision(request: jsonEncode({
                'op': 'quota',
                'header': info,
              }))) as Map<String, dynamic>,
            );
}

extension SubscriptionInfoExt on SubscriptionInfo {
  double? get usage =>
      total > 0 ? ((upload + download) / total).clamp(0.0, 1.0) : null;

  DateTime? get expireDate => subscriptionExpiry(expire);
}

@freezed
abstract class Profile with _$Profile {
  const factory Profile({
    required int id,
    @Default(ProfileType.file) ProfileType type,
    @Default('') String label,
    String? currentGroupName,
    @Default('') String url,
    @Default('') String airportUrl,
    @Default('') String ageSecretKey,
    DateTime? lastUpdateDate,
    required Duration autoUpdateDuration,
    SubscriptionInfo? subscriptionInfo,
    @Default(true) bool autoUpdate,
    @Default({}) Map<String, String> selectedMap,
    @Default({}) Set<String> unfoldSet,
    @Default(ExtendType.standard) ExtendType extendType,
    int? scriptId,
    String? matchTarget,
    int? order,
    @Default(ProfileOverrides())
    @JsonKey(fromJson: ProfileOverrides.safeFromJson)
    ProfileOverrides overrides,
  }) = _Profile;

  factory Profile.fromJson(Map<String, Object?> json) =>
      _$ProfileFromJson(json);

  factory Profile.normal({int? id, String? label, String url = ''}) {
    return Profile(
      type: url.isEmpty ? ProfileType.file : ProfileType.url,
      label: label ?? '',
      url: url,
      id: id ?? snowflake.id,
      autoUpdateDuration: defaultUpdateDuration,
    );
  }

  factory Profile.custom({int? id, String? label}) {
    return Profile(
      id: id ?? snowflake.id,
      type: ProfileType.custom,
      label: label ?? '',
      lastUpdateDate: DateTime.now(),
      autoUpdate: false,
      autoUpdateDuration: defaultUpdateDuration,
    );
  }
}

/// A profile leaving out one of the global rules its extension would add.
@freezed
abstract class DisabledRule with _$DisabledRule {
  const factory DisabledRule({required int profileId, required int ruleId}) =
      _DisabledRule;
}

extension ProfilesExt on List<Profile> {
  Profile? getProfile(int? profileId) {
    final index = indexWhere((profile) => profile.id == profileId);
    return index == -1 ? null : this[index];
  }

  Profile optimizeLabel(Profile profile) {
    return profile.copyWith(
      label: uniqueLabelFor(
        profile.label,
        fallback: profile.defaultLabel,
        taken: [for (final item in this) if (item.id != profile.id) item.label],
      ),
    );
  }
}

extension ProfileExtension on Profile {
  bool get realAutoUpdate => type == ProfileType.url && autoUpdate;

  String get realLabel => label.takeFirstValid([defaultLabel]);

  String get defaultLabel => url.webUri?.host ?? id.toString();

  String get fileName => '$id.yaml';

  String get updatingKey => 'profile_$id';

  Future<String> get path => appPath.getProfilePath(id.toString());

  Future<Profile> update({
    required Future<SubscriptionInfo> Function(String? header) parseQuota,
    required ValidateConfig validate,
    String? etag,
    void Function(String?)? onValidator,
    CommitProfile? commit,
  }) async {
    final response = await request.getFileResponseForUrl(url, etag: etag);
    if (response.statusCode == 304 && etag != null && commit != null) {
      final header = response.headers.value('subscription-userinfo');
      final updated = copyWith(
        lastUpdateDate: DateTime.now(),
        subscriptionInfo: header == null ? null : await parseQuota(header),
      );
      await commit(updated, '');
      return updated;
    }
    onValidator?.call(response.redirects.isEmpty ? response.headers.value('etag') : null);
    final bytes = decompressUnlabeled(response.data ?? Uint8List(0));
    if (bytes.isEmpty) {
      throw MessageException(currentAppLocalizations.contentNotEmpty);
    }
    final disposition = response.headers.value('content-disposition');
    final userinfo = response.headers.value('subscription-userinfo');
    return copyWith(
      label: label.takeFirstValid([
        getFileNameForDisposition(disposition),
        defaultLabel,
      ]),
      subscriptionInfo: await parseQuota(userinfo),
    ).saveFile(bytes, validate: validate, commit: commit);
  }

  Future<Profile> saveFile(
    Uint8List bytes, {
    required ValidateConfig validate,
    CommitProfile? commit,
  }) async {
    final tempPath = await appPath.tempFilePath;
    try {
      await safeWritePathAsBytes(tempPath, bytes);
      final message = await validate(tempPath, ageSecretKey);
      if (message.isNotEmpty) {
        throw MessageException(message);
      }
      final updated = copyWith(lastUpdateDate: DateTime.now());
      if (commit == null) {
        await safeCopyPath(tempPath, await path);
      } else {
        await commit(updated, tempPath);
      }
      return updated;
    } finally {
      await safeDeletePath(tempPath);
    }
  }
}
