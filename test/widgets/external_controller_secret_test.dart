import 'package:flutter/services.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/providers/config.dart';
import 'package:funclash/providers/database.dart';
import 'package:funclash/providers/panel.dart';
import 'package:funclash/remote/panel_address.dart';
import 'package:funclash/remote/panel_settings.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/config/general.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _secretLabel = 'External controller secret';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  Future<void> pumpGeneralView(
    WidgetTester tester, {
    PanelSettings? panel,
  }) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        if (panel != null)
          panelSettingProvider.overrideWithBuild((_, _) => panel),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1000, 3000));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: panel == null
            ? const TestApp(child: GeneralView())
            : const TestApp(
                withStatusManager: true,
                child: Scaffold(body: PanelLinkItem()),
              ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapControllerSwitch(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'External controller'),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectMasked(String secret) {
    expect(secret, isNotEmpty);
    expect(find.textContaining(secret), findsNothing);
    expect(find.bySemanticsLabel(RegExp(RegExp.escape(secret))), findsNothing);
  }

  Future<void> checkSecretEditor(
    WidgetTester tester,
    String label,
    String secret,
  ) async {
    expectMasked(secret);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    final field = find.byType(EditableText);
    expect(tester.widget<EditableText>(field).obscureText, isTrue);
    expect(tester.widget<EditableText>(field).enableSuggestions, isFalse);
    expect(tester.widget<EditableText>(field).autocorrect, isFalse);
    expect(tester.getSemantics(field).value, isNot(contains(secret)));
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field).obscureText, isFalse);
    expect(tester.widget<EditableText>(field).controller.text, secret);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field).obscureText, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expectMasked(secret);
  }

  testWidgets('the generated controller secret is hidden until revealed', (
    tester,
  ) async {
    await pumpGeneralView(tester);
    expect(find.text(_secretLabel), findsNothing);

    await tapControllerSwitch(tester);

    final config = container.read(patchClashConfigProvider);
    expect(config.externalController, ExternalControllerStatus.open);
    expect(config.secret, hasLength(32));
    expect(find.text(_secretLabel), findsOneWidget);
    await checkSecretEditor(tester, _secretLabel, config.secret);
  });

  testWidgets('authentication keeps the account visible and password hidden', (
    tester,
  ) async {
    await pumpGeneralView(tester);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Authentication'),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    final auth = container.read(networkSettingProvider).authentication;
    expect(find.text(auth.username), findsOneWidget);
    await checkSecretEditor(tester, 'Password', auth.password);
  });

  for (final denied in [false, true]) {
    final description = denied
        ? 'clipboard errors do not expose the panel token'
        : 'only an explicit copy includes the panel token';
    testWidgets(description, (tester) async {
      const panel = PanelSettings(
        enabled: true,
        port: 9797,
        token: 'private-token',
      );
      final link = panelLink(port: panel.port, token: panel.token);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (denied) {
            throw PlatformException(code: 'denied', message: panel.token);
          }
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await pumpGeneralView(tester, panel: panel);
      expect(find.textContaining(link.origin), findsOneWidget);
      expectMasked(panel.token);
      expect(copied, isNull);
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(copied, denied ? isNull : equals(link.toString()));
      expect(
        find.text('Copied successfully'),
        denied ? findsNothing : findsOneWidget,
      );
      if (denied) {
        expect(
          find.textContaining("Couldn't copy to the clipboard"),
          findsOneWidget,
        );
      }
      expectMasked(panel.token);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a secret typed into the row replaces the generated one', (
    tester,
  ) async {
    await pumpGeneralView(tester);
    await tapControllerSwitch(tester);

    await tester.tap(find.text(_secretLabel));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '  my-own-secret ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).secret, 'my-own-secret');
    expectMasked('my-own-secret');
  });

  testWidgets('the row refuses an empty secret', (tester) async {
    await pumpGeneralView(tester);
    await tapControllerSwitch(tester);
    final generated = container.read(patchClashConfigProvider).secret;

    await tester.tap(find.text(_secretLabel));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '   ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).secret, generated);
  });

  testWidgets('closing the controller drops the secret and its row', (
    tester,
  ) async {
    await pumpGeneralView(tester);
    await tapControllerSwitch(tester);

    await tapControllerSwitch(tester);

    expect(
      container.read(patchClashConfigProvider).externalController,
      ExternalControllerStatus.close,
    );
    expect(container.read(patchClashConfigProvider).secret, isEmpty);
    expect(find.text(_secretLabel), findsNothing);
  });
}
