import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/database.g.dart';

@Riverpod(keepAlive: true)
class Profiles extends _$Profiles {
  @override
  List<Profile> build() => const [];

  void sync(List<Profile> profiles) {
    final byId = {for (final profile in profiles) profile.id: profile};
    state = [
      for (final current in state)
        if (byId.remove(current.id) case final profile?)
          profile.copyWith(
            currentGroupName: current.currentGroupName,
            unfoldSet: current.unfoldSet,
          ),
      ...byId.values,
    ];
  }

  void reorder(List<Profile> profiles) => state = List.unmodifiable(profiles);

  void put(Profile profile) {
    state = [
      for (final current in state) current.id == profile.id ? profile : current,
    ];
  }

  @override
  bool updateShouldNotify(List<Profile> previous, List<Profile> next) {
    return !profileListEquality.equals(previous, next);
  }
}
