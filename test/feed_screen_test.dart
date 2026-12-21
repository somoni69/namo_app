import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/screens/feed_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('лента: вкладки листаются свайпом и нажатием, каждая грузится один раз', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final asked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeedScreen(
            loader: (f, page) async {
              asked.add('${f.sort}|${f.city}');
              return CatalogPage(const [], 0, false);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool on(String label) => tester
        .widgetList<Semantics>(find.ancestor(of: find.text(label), matching: find.byType(Semantics)))
        .any((s) => s.properties.selected == true);
    expect(on('Новые'), isTrue);
    expect(asked, ['new|']);

    await tester.fling(find.byType(FeedScreen), const Offset(-400, 0), 1500);
    await tester.pumpAndSettle();
    expect(on('Для вас'), isTrue);
    await tester.fling(find.byType(FeedScreen), const Offset(-400, 0), 1500);
    await tester.pumpAndSettle();
    expect(on('Душанбе'), isTrue);
    expect(asked, ['new|', '|', '|Душанбе']);

    await tester.tap(find.text('Новые'));
    await tester.pumpAndSettle();
    expect(on('Новые'), isTrue);
    expect(on('Для вас'), isFalse);
    expect(asked.length, 3);
  });
}
