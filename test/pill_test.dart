import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/ui/kit.dart';

void main() {
  const long = 'Ведущие, фотографы, визажисты, дизайнеры и другие специалисты';

  testWidgets('длинное название помещается в кнопку, выбранную и нет', (tester) async {
    for (final on in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 320, child: Wrap(children: [Pill(long, selected: on, onTap: () {})])),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final pill = tester.getRect(find.byType(Pill));
      final text = tester.getRect(find.text(long));
      expect(pill.width, lessThanOrEqualTo(320));
      expect(text.right, lessThan(pill.right));
      expect(text.bottom, lessThan(pill.bottom));
    }
  });

  testWidgets('в горизонтальной ленте кнопка остаётся в одну строку', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 60,
          child: ListView(scrollDirection: Axis.horizontal, children: const [Pill('Все'), Pill(long)]),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text(long)).height, tester.getSize(find.text('Все')).height);
  });
}
