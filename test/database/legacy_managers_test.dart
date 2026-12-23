import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import '../helpers/legacy/database.dart';
import 'package:funclash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  setUpAll(initEditorNative);
  late Database database;

  setUp(() {
    database = Database(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  test(
    'generated table managers create, filter, order, and update rows',
    () async {
      final date = DateTime.utc(2026, 7, 26);
      await database.managers.profiles.create(
        (row) => row(
          type: ProfileType.custom,
          label: 'Managed profile',
          url: 'https://example.com/profile.yaml',
          extendType: ExtendType.standard,
          autoUpdateDurationMillis: 60000,
          autoUpdate: true,
          selectedMap: const {'Proxy': 'DIRECT'},
          unfoldSet: const {'Proxy'},
        ),
      );
      await database.managers.scripts.create(
        (row) => row(label: 'Managed script', lastUpdateTime: date),
      );
      await database.managers.rules.create(
        (row) => row(
          profileId: const Value(1),
          ruleAction: RuleAction.DOMAIN,
          content: const Value('example.com'),
          ruleTarget: const Value('DIRECT'),
        ),
      );
      await database.managers.disabledRules.create(
        (row) => row(profileId: 1, ruleId: 1),
      );
      await database.managers.proxyGroups.create(
        (row) => row(
          profileId: 1,
          name: 'Managed group',
          type: GroupType.Selector.name,
          proxies: const Value(['DIRECT']),
        ),
      );
      await database.managers.iconRecords.create(
        (row) => row(url: 'https://example.com/icon.png', lastAccessed: 1),
      );

      final profiles = await database.managers.profiles
          .filter((row) => row.label.contains('Managed'))
          .orderBy((row) => row.label.asc())
          .get();
      expect(profiles.single.label, 'Managed profile');

      await database.managers.profiles
          .filter((row) => row.id.equals(profiles.single.id))
          .update((row) => row(label: const Value('Updated profile')));
      expect(
        (await database.managers.profiles
                .filter((row) => row.currentGroupName.isNull())
                .getSingle())
            .label,
        'Updated profile',
      );

      expect(
        await database.managers.scripts
            .filter((row) => row.lastUpdateTime.equals(date))
            .getSingle(),
        isA<RawScript>(),
      );
      expect(
        await database.managers.rules
            .filter((row) => row.content.equals('example.com'))
            .getSingle(),
        isA<RawRule>(),
      );
      expect(
        await database.managers.disabledRules
            .filter((row) => row.ruleId.id.equals(1))
            .getSingle(),
        isA<RawDisabledRule>(),
      );
      expect(
        await database.managers.proxyGroups
            .filter((row) => row.proxies.isNotNull())
            .getSingle(),
        isA<RawProxyGroup>(),
      );
      expect(
        await database.managers.iconRecords
            .filter((row) => row.lastAccessed.equals(1))
            .getSingle(),
        isA<IconRecord>(),
      );

      final profileWithReferences = await database.managers.profiles
          .withReferences(
            (prefetch) => prefetch(
              rulesRefs: true,
              disabledRulesRefs: true,
              proxyGroupsRefs: true,
            ),
          )
          .getSingle();
      expect(await profileWithReferences.$2.rulesRefs.get(), hasLength(1));
      expect(
        await profileWithReferences.$2.disabledRulesRefs.get(),
        hasLength(1),
      );
      expect(
        await profileWithReferences.$2.proxyGroupsRefs.get(),
        hasLength(1),
      );

      final ruleWithReferences = await database.managers.rules
          .withReferences(
            (prefetch) => prefetch(profileId: true, disabledRulesRefs: true),
          )
          .getSingle();
      expect((await ruleWithReferences.$2.profileId?.getSingle())?.id, 1);
      expect(await ruleWithReferences.$2.disabledRulesRefs.get(), hasLength(1));

      final groupWithReferences = await database.managers.proxyGroups
          .withReferences((prefetch) => prefetch(profileId: true))
          .getSingle();
      expect((await groupWithReferences.$2.profileId.getSingle()).id, 1);
    },
  );

}
