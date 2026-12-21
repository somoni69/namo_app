import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/ui/kit.dart';

void main() {
  Future<RenderParagraph> show(WidgetTester tester, String name, {double scale = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Center(
            child: SizedBox(
              width: 320,
              child: FitName(name, maxLines: 2, style: const TextStyle(fontSize: 44)),
            ),
          ),
        ),
      ),
    );
    return tester.renderObject<RenderParagraph>(find.text(name));
  }

  testWidgets('длинное имя уменьшается и не рвётся внутри слова', (tester) async {
    for (final scale in [1.0, 1.3]) {
      const name = 'Юнусов Мухаммадюнус';
      final p = await show(tester, name, scale: scale);
      expect(p.didExceedMaxLines, isFalse);
      // Каждое слово целиком на одной строке.
      for (final (a, b) in [(0, 6), (7, name.length)]) {
        final boxes = p.getBoxesForSelection(TextSelection(baseOffset: a, extentOffset: b));
        expect(boxes.map((x) => x.top.round()).toSet().length, 1);
      }
    }
  });

  testWidgets('короткое имя остаётся крупным', (tester) async {
    final p = await show(tester, 'Дина');
    expect(p.text.style!.fontSize, 44);
  });
}
