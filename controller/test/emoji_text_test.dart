import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/widgets/emoji_text.dart';

void main() {
  testWidgets('two-line node names keep their suffix and full-name action', (
    tester,
  ) async {
    const name = '日本東京プレミアム高速ノード / Asia-Pacific 001';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 90,
            height: 44,
            child: NameText(name, maxLines: 2),
          ),
        ),
      ),
    );
    final prefix = find.byType(EmojiText).first;
    expect(
      tester.getTopLeft(find.text('001')).dy,
      greaterThan(tester.getTopLeft(prefix).dy),
    );
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      name,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('node labels keep their text, scale and emoji font', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 2.0]) {
        for (final label in ['Tokyo', '東京', '东京', 'Токио']) {
          await tester.pumpWidget(
            Theme(
              data: ThemeData(brightness: brightness),
              child: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(
                    children: [
                      EmojiText(label),
                      EmojiText('🇯🇵 $label', maxLines: 1),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(find.text(label), findsOneWidget);
          final rich = tester.widgetList<RichText>(find.byType(RichText)).last;
          expect(rich.text.toPlainText(), '🇯🇵 $label');
          expect(rich.textScaler.scale(12), 12 * scale);
          final text = tester.widgetList<Text>(find.byType(Text)).last;
          final spans = (text.textSpan! as TextSpan).children!;
          expect(spans.first.style?.fontFamily, 'Twemoji');
          expect(rich.maxLines, 1);
        }
      }
    }
  });
}
