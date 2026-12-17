import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/main.dart';

void main() {
  testWidgets(
    'compact and desktop navigation keep tools and devices reachable',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [390.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 820);
        await tester.pumpWidget(const FunClash());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tools').last);
        await tester.pumpAndSettle();
        expect(find.text('Theme'), findsOneWidget);
        await tester.tap(find.text('Devices').last);
        await tester.pumpAndSettle();
        expect(find.text('Connect device'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
