part of '../action.dart';

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  @override
  void build() {}

  Future<void> activateProfile(int id) async {
    await panelCoreClient.activateProfile(id);
  }

  Future<void> deleteProfile(int id) async {
    await panelCoreClient.deleteSubscription(id);
  }

  Future<void> updateProfile(
    Profile profile, {
    bool showLoading = false,
  }) async {
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    try {
      await panelCoreClient.updateSubscription(profile.id);
    } finally {
      if (operation != null && ref.mounted) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(profile.updatingKey, operation);
      }
    }
  }
}
