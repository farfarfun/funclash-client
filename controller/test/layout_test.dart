import 'package:flutter/material.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/remote/endpoint.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/views/sharing.dart';

void main() {
  testWidgets('paired device actions fit mobile and desktop widths', (
    tester,
  ) async {
    final endpoint = Endpoint.parse('https://nas.example/#token=private')!;
    final device = Device(endpoint);
    addTearDown(device.dispose);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final locale in AppLocalizations.delegate.supportedLocales) {
      for (final width in [320.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 820);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            locale: locale,
            theme: width == 320 ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
              body: Pairing(device: device, address: endpoint),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(Pairing));
        final l = AppLocalizations.of(context);
        expect(l.hostPair, isNotEmpty);
        expect(find.text(l.hostPair), findsOneWidget);
        expect(find.text(l.hostControllers), findsOneWidget);
        expect(find.textContaining('private'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    }
  });
}
