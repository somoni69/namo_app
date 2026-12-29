import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/ui/splash_intro.dart';

void main() {
  const tag = 'Блогеры и модели Таджикистана';
  var taps = 0;

  Widget app({Future<Uri?>? link, bool still = false}) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: SplashIntro(initialLink: link, child: child!),
        ),
        home: Scaffold(
          body: Center(child: TextButton(onPressed: () => taps++, child: const Text('Лента'))),
        ),
      );

  setUp(() => taps = 0);

  testWidgets('заставка доигрывает, уходит и отдаёт касания приложению', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    expect(find.text(tag), findsOneWidget);
    expect(find.text('Лента'), findsOneWidget); // приложение под заставкой уже построено

    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text(tag), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text(tag), findsNothing);
    await tester.tap(find.text('Лента'));
    expect(taps, 1);
  });

  testWidgets('касание пропускает заставку и не нажимает кнопку под ней', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(tester.getCenter(find.text('Лента')));
    await tester.pump();
    await tester.pump(SplashIntro.fade + const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text(tag), findsNothing);
    expect(taps, 0);
  });

  testWidgets('запуск по ссылке убирает заставку сразу, обычный запуск — нет', (tester) async {
    final link = Completer<Uri?>();
    await tester.pumpWidget(app(link: link.future));
    await tester.pump(const Duration(milliseconds: 100));
    link.complete(Uri.parse('https://namo.tj/me/chats/12'));
    await tester.pump();
    await tester.pump();
    await tester.pump(SplashIntro.fade + const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text(tag), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(link: Future.value()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(tag), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('«уменьшить движение»: логотип показан коротко', (tester) async {
    await tester.pumpWidget(app(still: true));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(tag), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    await tester.pump(SplashIntro.fade + const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text(tag), findsNothing);
  });
}
