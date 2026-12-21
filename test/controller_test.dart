import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:funclash/views/controller.dart';
import 'package:funclash_controller/controller.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/views/remote_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  testWidgets(
    'reopening the controller keeps one directory and no second local host',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        DynamicColorPlugin.channel,
        (_) async => null,
      );
      final unlocked = Completer<String?>();
      const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        storage,
        (_) => unlocked.future,
      );
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      PackageInfo.setMockInitialValues(
        appName: 'FunClash',
        packageName: 'com.farfarfun.funclash',
        version: '3.0.14',
        buildNumber: '2026122111',
        buildSignature: '',
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          theme: ThemeData.dark(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.2),
            ),
            child: child!,
          ),
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ControllerView()),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      addTearDown(controllerSession.dispose);
      DeviceDirectory? firstDirectory;
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(find.byType(RemotePanelView), findsOneWidget);
        if (i == 0) {
          unlocked.complete(null);
          await tester.pump();
        }
        expect(devices.supportsLocal, isFalse);
        expect(devices.embedded, isTrue);
        firstDirectory ??= devices;
        expect(devices, same(firstDirectory));
        final panel = tester.element(find.byType(RemotePanelView));
        expect(Localizations.localeOf(panel), const Locale('zh', 'CN'));
        expect(Theme.of(panel).brightness, Brightness.dark);
        expect(MediaQuery.textScalerOf(panel).scale(10), closeTo(12, 0.01));
        expect(find.text(AppLocalizations.of(panel).hostAdd), findsWidgets);
        final inner = Navigator.of(panel);
        final outer = Navigator.of(panel, rootNavigator: true);
        expect(inner, isNot(same(outer)));
        unawaited(
          inner.push<void>(
            MaterialPageRoute<void>(builder: (_) => const Text('Detail')),
          ),
        );
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Detail'), findsNothing);
        expect(find.byType(RemotePanelView), findsOneWidget);
        await tester.tap(find.byTooltip(AppLocalizations.of(panel).close).first);
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsOneWidget);
      }
    },
  );
}
