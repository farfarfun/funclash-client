import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/proxies/card.dart';
import 'package:funclash/views/proxies/list.dart';
import 'package:funclash/views/views.dart';
import 'package:funclash_controller/common/node_favorites.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  testWidgets(
    'a long group keeps its count and an empty filter can be cleared',
    (tester) async {
      const size = Size(320, 700);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const name = 'Long group 日本東京 International Premium selector';
      const selected = '日本東京プレミアム高速ノード / Asia-Pacific 001';
      const group = Group(
        name: name,
        type: GroupType.Selector,
        all: [
          Proxy(name: selected, type: 'ss'),
          Proxy(name: 'Other', type: 'ss'),
        ],
      );
      final profile = Profile.normal().copyWith(
        currentGroupName: name,
        unfoldSet: {name},
      );
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          currentGroupsStateProvider.overrideWithValue(
            const GroupsState(value: [group]),
          ),
          groupsProvider.overrideWithValue(const [group]),
          selectedProxyNameProvider(name).overrideWith((ref) => selected),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      container.read(viewSizeProvider.notifier).value = size;
      final favorites = nodeFavorites(container.read(favoriteScopeProvider));
      container.listen(favorites, (_, _) {});
      await container.read(favorites.notifier).toggle(selected);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ProxiesView()),
        ),
      );
      container
          .read(proxiesStyleSettingProvider.notifier)
          .update((state) => state.copyWith(type: ProxiesType.list));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              widget.message == '$name\nSelected · $selected',
        ),
        findsOneWidget,
      );
      expect(find.text('2'), findsOneWidget);
      expect(
        tester.getRect(find.text(name)).right,
        lessThan(tester.getRect(find.text('2')).left),
      );

      container.read(favorites.notifier).filter();
      await tester.pumpAndSettle();
      final clear = find.byTooltip('Show all nodes');
      expect(clear, findsOneWidget);
      expect(find.byType(ProxyCard), findsOneWidget);
      container.read(queryProvider(QueryTag.proxies).notifier).value = 'Other';
      await tester.pumpAndSettle();
      expect(find.byType(ProxyCard), findsNothing);
      expect(
        find.descendant(of: clear, matching: find.text('0')),
        findsOneWidget,
      );
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(
        tester.widget<ProxyCard>(find.byType(ProxyCard)).proxy.name,
        'Other',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the list scrolls its rows under the bar, pinning the header '
      'at its foot', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final profile = Profile.normal().copyWith(
      currentGroupName: 'Selector',
      selectedMap: {'Selector': 'Proxy 1'},
      unfoldSet: {'Selector'},
    );
    final group = Group(
      name: 'Selector',
      type: GroupType.Selector,
      hidden: false,
      now: 'Proxy 1',
      all: List.generate(
        160,
        (index) => Proxy(name: 'Proxy $index', type: 'Direct'),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        currentGroupsStateProvider.overrideWithValue(
          GroupsState(value: [group]),
        ),
        groupsProvider.overrideWithValue([group]),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1000));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ProxiesView()),
      ),
    );
    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(type: ProxiesType.list));
    await tester.pump();

    final mounted = find.byType(ProxyCard).evaluate().length;
    expect(mounted, greaterThan(0));
    expect(mounted, lessThan(group.all.length));
    final barBottom = tester.getRect(find.byType(AppBar)).bottom;
    expect(tester.getRect(find.byType(ListHeader)).top, barBottom + 8);

    await tester.drag(find.byType(ProxyCard).first, const Offset(0, -300));
    await tester.pump();

    expect(tester.getRect(find.byType(ListHeader)).top, barBottom + 8);
    expect(
      find
          .byType(ProxyCard)
          .evaluate()
          .map((element) => tester.getRect(find.byWidget(element.widget))),
      contains(
        predicate<Rect>(
          (rect) => rect.top < barBottom && rect.bottom > 0,
          'a card under the bar',
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
