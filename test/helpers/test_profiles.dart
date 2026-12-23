import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';

class TestProfiles extends Profiles {
  final List<Profile> initial;

  TestProfiles([this.initial = const []]);

  @override
  List<Profile> build() => initial;

  @override
  void put(Profile profile) {
    final next = List<Profile>.from(state);
    final index = next.indexWhere((item) => item.id == profile.id);
    if (index == -1) {
      next.add(profile);
    } else {
      next[index] = profile;
    }
    state = next;
  }

  @override
  Future<void> confirmSelection(
    int id, String group, String proxy, bool Function() current,
  ) async {
    if (!current()) throw StateError('Stale selection');
    updateProfile(id, (profile) => profile.copyWith(
      selectedMap: {...profile.selectedMap, group: proxy}
        ..removeWhere((key, value) => key == group && value.isEmpty),
    ));
  }

  @override
  Future<({int? active, bool stop})> transition(
    int id, int? active, {required bool remove, bool Function()? authorized}
  ) async {
    if (authorized?.call() == false) throw StateError('Session revoked');
    if (!remove) return (active: id, stop: false);
    state = state.where((profile) => profile.id != id).toList();
    return (
      active: active == id ? state.firstOrNull?.id : active,
      stop: active == id && state.isEmpty,
    );
  }

  @override
  void reorder(List<Profile> profiles) {
    state = List.of(profiles);
  }

  @override
  void updateProfile(int profileId, Profile Function(Profile profile) builder) {
    final index = state.indexWhere((item) => item.id == profileId);
    if (index == -1) return;
    final next = List<Profile>.from(state);
    next[index] = builder(state[index]);
    state = next;
  }

  void replace(List<Profile> profiles) {
    state = profiles;
  }
}
