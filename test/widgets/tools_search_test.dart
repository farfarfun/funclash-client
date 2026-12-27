import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/providers/config.dart';
import 'package:funclash/providers/database.dart';
import 'package:funclash/remote/panel_host.dart' show panelSupported;
import 'package:funclash/state.dart';
import 'package:funclash/views/tools.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

Future<ProviderContainer> _pumpTools(
  WidgetTester tester, {
  required double width,
  Locale locale = const Locale('en'),
}) async {
  final size = Size(width, 2200);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(TestProfiles.new),
      viewSizeProvider.overrideWithBuild((_, _) => size),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(locale: locale, child: const ToolsView()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byGlyph(AppGlyphs.search));
  await tester.pumpAndSettle();
  return container;
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField), query);
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('tools search keeps groups and clears at width $width', (
      tester,
    ) async {
      final container = await _pumpTools(tester, width: width);
      await _search(tester, 'devices and data');
      expect(find.text('Remote panel'), findsOneWidget);
      expect(find.text('Devices'), findsOneWidget);
      expect(find.text('Backup and restore'), findsOneWidget);
      expect(find.text('Theme'), findsNothing);

      await _search(tester, '  DATA  remote  ');
      expect(find.text('Devices and data'), findsOneWidget);
      expect(find.text('Remote panel'), findsOneWidget);
      expect(find.text('Backup and restore'), findsNothing);

      await _search(tester, 'developer');
      expect(find.text('No matching results'), findsOneWidget);
      expect(find.text('Developer mode'), findsNothing);
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(developerMode: true));
      await tester.pumpAndSettle();
      expect(find.text('Developer mode'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Settings'), findsNothing);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('Remote panel'), findsOneWidget);
      expect(find.text('Theme'), findsOneWidget);
      final other = tester.getTopLeft(find.text('Other'));
      final settings = tester.getTopLeft(find.text('Settings'));
      expect(
        other.dx,
        width == 320 ? equals(settings.dx) : greaterThan(settings.dx),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'tools shows the latest mode and separates local panel settings',
    (tester) async {
      final container = await _pumpTools(tester, width: 1280);
      await _search(tester, 'settings theme');
      expect(find.text('Theme'), findsOneWidget);
      expect(find.text('General'), findsNothing);
      container
          .read(themeSettingProvider.notifier)
          .update((state) => state.copyWith(themeMode: ThemeMode.light));
      await tester.pumpAndSettle();
      expect(find.text('Theme mode · Light'), findsOneWidget);

      await _search(tester, 'local panel');
      expect(
        find.text('General'),
        panelSupported ? findsOneWidget : findsNothing,
      );
      expect(find.text('Remote panel'), findsNothing);
    },
  );

  for (final (locale, query, panel, backup) in const [
    (Locale('zh', 'CN'), '设备与数据 远程', '远程面板', '备份与恢复'),
    (Locale('ja'), '端末とデータ リモート', 'リモートパネル', 'バックアップと復元'),
    (
      Locale('ru'),
      'ДАННЫЕ панель',
      'Удалённая панель',
      'Резервное копирование и восстановление',
    ),
  ]) {
    testWidgets('tools searches localized groups and titles in $locale', (
      tester,
    ) async {
      await _pumpTools(tester, width: 320, locale: locale);
      await _search(tester, query);
      expect(find.text(panel), findsOneWidget);
      expect(find.text(backup), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
