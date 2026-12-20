import 'package:flutter/material.dart';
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
    for (final width in [320.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 820);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate],
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: Pairing(device: device, address: endpoint),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create link'), findsOneWidget);
      expect(find.text('Authorized devices'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
}
