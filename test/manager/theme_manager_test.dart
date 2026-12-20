import 'package:funclash/enum/enum.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/manager/theme_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the same app follows the viewport and keeps system insets', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 24)
      ..viewInsets = const FakeViewPadding(bottom: 100);
    addTearDown(tester.view.reset);
    final container = ProviderContainer.test();
    late MediaQueryData media;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ThemeManager(
            child: Builder(
              builder: (context) {
                media = MediaQuery.of(context);
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    for (final (width, mode) in [
      (390.0, ViewMode.mobile),
      (768.0, ViewMode.laptop),
      (1440.0, ViewMode.desktop),
      (412.0, ViewMode.mobile),
    ]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pump();
      expect(container.read(viewModeProvider), mode);
      expect(media.size.width, width);
      expect(media.padding.top, 24);
      expect(media.viewInsets.bottom, 100);
    }
  });

  testWidgets('following the system picks up a font scale changed while the '
      'app runs', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    double? scaled;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: ThemeManager(
            child: Builder(
              builder: (context) {
                scaled = MediaQuery.textScalerOf(context).scale(10);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );

    expect(scaled, 10);

    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    await tester.pump();

    expect(scaled, closeTo(13, 1e-9));
  });
}
