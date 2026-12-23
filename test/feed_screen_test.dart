import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/api/site_http.dart';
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

  testWidgets('лента: связь пропала посреди списка — «Повторить» догружает; крупный шрифт не ломает шапку', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    AuthorCard card(String id, String name, {String photo = '/img/1/0.jpg?w=560'}) => AuthorCard(
      id: id, name: name, line: 'Модель, Душанбе', extra: const [], terms: '', photo: photo, badges: const []);
    var online = false;
    final pages = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeedScreen(
            loader: (f, page) async {
              pages.add(page);
              if (page == 1) return CatalogPage([card('1', 'Анна')], 3, true);
              if (!online) throw SiteException('Нет связи.');
              // На второй странице карточка без фото: лента сразу берёт третью.
              if (page == 2) return CatalogPage([card('2', 'Без фото', photo: '')], 3, true);
              return CatalogPage([card('3', 'Мадина')], 3, false);
            },
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(find.text('Анна'), findsOneWidget);
    await tester.fling(find.text('Анна'), const Offset(0, -500), 2000);
    await settle();
    expect(find.text('Нет связи.'), findsOneWidget);
    expect(find.text('Подписка'), findsNothing);

    online = true;
    await tester.tap(find.text('Повторить'));
    await settle();
    expect(find.text('Мадина'), findsOneWidget);
    expect(pages, [1, 2, 2, 3]);
    expect(tester.takeException(), isNull);
  });
}
