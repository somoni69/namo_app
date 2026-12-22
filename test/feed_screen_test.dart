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

  testWidgets('лента: после последней карточки — сколько анкет открывает подписка; крупный шрифт не ломает шапку', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final card = AuthorCard(
      id: '1', name: 'Анна', line: 'Модель, Душанбе', extra: const [], terms: '', photo: '/img/1/0.jpg?w=560', badges: const []);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: FeedScreen(loader: (f, page) async => CatalogPage([card], 1, false, locked: 116)))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Анна'), findsOneWidget);
    await tester.fling(find.text('Анна'), const Offset(0, -500), 2000);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Ещё анкет в каталоге: 116'), findsOneWidget);
    expect(find.text('Подписка'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
