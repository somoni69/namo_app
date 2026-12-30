import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/cookie_store.dart';
import 'package:namo_app/api/namo_api.dart';
import 'package:namo_app/api/parsers.dart';
import 'package:namo_app/page/site_page.dart';
import 'package:namo_app/screens/login_screen.dart';

import 'fake_site.dart';

// Как account_code.html, account_forgot.html и account_new.html на сайте.
String codePage({String error = '', int wait = 60}) => '''
<main><section class="acc-page"><h1>Код из SMS</h1><p class="lead">Отправили на номер <b class="code-to">+992 93 123 45 67</b>. Код действует 10 минут.</p>
<form class="form" method="post" action="/account/code"><div class="add-field"><label for="c">Введите код</label>
<input class="code-in" id="c" type="text" name="code" maxlength="12" inputmode="numeric" data-code${error.isEmpty ? '' : ' aria-invalid="true"'}>${error.isEmpty ? '' : '<p class="err">$error</p>'}</div>
<div class="form-tail"><button class="btn btn-red btn-lg" type="submit">Подтвердить</button></div></form>
<form class="code-again" method="post" action="/account/code/again"><p>SMS не пришла?</p><button class="btn" type="submit" data-code-again data-wait="$wait">Отправить ещё раз</button></form>
<p class="muted small">Ошиблись в номере? <a href="/account/forgot?next=/me">Изменить номер</a></p></section></main>''';
const forgotPage = '''
<main><section class="acc-page"><h1>Забыли пароль?</h1><p class="lead">Введите номер, с которым входили на сайт.</p>
<form class="form" method="post" action="/account/forgot"><input type="hidden" name="next" value="/me">
<div class="add-field"><label for="p">Номер телефона</label><span class="tel-row"><b>+992</b><input id="p" type="tel" name="phone"></span></div>
<div class="form-tail"><button class="btn btn-lg btn-red" type="submit">Получить код</button></div></form>
<p class="acc-alt">Вспомнили пароль? <a href="/login?next=/me">Войти</a></p></section></main>''';
const newPage = '''
<main><section class="acc-page" data-here="/account/code"><h1>Новый пароль</h1><form class="form" method="post" action="/account/password">
<div class="add-field"><label for="n">Придумайте пароль</label><span class="pass-row"><input id="n" type="password" name="password"></span></div>
<div class="form-tail"><button class="btn btn-red btn-lg" type="submit">Сохранить и войти</button></div></form></section></main>''';
const cabinet = '<main><section class="dash-main"><header class="dash-head"><h1>Диловар</h1></header></section></main>';

Reply go(String to) => (status: 303, body: '', to: to);

void main() {
  useFakeSite();
  setUp(() async {
    Session.instance.me = null;
    await CookieStore.instance.clear();
  });

  bool? result;
  Future<void> openLogin(WidgetTester tester) async {
    result = null;
    await tester.binding.setSurfaceSize(const Size(390, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) => TextButton(onPressed: () async => result = await LoginScreen.show(c), child: const Text('войти'))),
    ));
    await tester.tap(find.text('войти'));
    await settle(tester);
  }

  /// Сайт впустил: дальше у приложения есть cookie входа.
  Future<void> signIn(WidgetTester tester) => tester.runAsync(() => CookieStore.instance.store([Cookie('tb', 'x')]));

  Future<void> newAccount(WidgetTester tester) async {
    await openLogin(tester);
    await tester.enterText(find.byType(TextField).first, '93 123 45 67');
    await tester.enterText(find.byType(TextField).last, 'secret77');
    await tester.tap(find.text('Продолжить'));
    await settle(tester);
  }

  testWidgets('новый аккаунт: код из SMS уходит сам, неверный объясняем, верный впускает', (tester) async {
    final codes = <String?>[];
    site = (method, url, form) {
      if (url.path == '/account/enter') return ok('{"ok":false,"code":true,"phone":"+992 93 123 45 67","wait":60}');
      if (url.path == '/account/code') {
        codes.add(form['code']);
        return ok(form['code'] == '123456' ? '{"ok":true,"created":true}' : '{"ok":false,"why":"Код не подошёл."}');
      }
      return ok(cabinet);
    };
    await newAccount(tester);
    expect(find.text('Код из SMS'), findsOneWidget);
    expect(find.textContaining('+992 93 123 45 67', findRichText: true), findsOneWidget);
    expect(find.textContaining('Отправить ещё раз через 0:'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '111111');
    await settle(tester);
    expect(find.text('Код не подошёл.'), findsOneWidget);

    await signIn(tester);
    await tester.enterText(find.byType(TextField), '123456');
    await settle(tester);
    expect(codes, ['111111', '123456']);
    expect(result, isTrue);
    expect(find.text('войти'), findsOneWidget);
  });

  testWidgets('новый аккаунт: «Отправить ещё раз» и запрос, который сайт уже забыл', (tester) async {
    site = (method, url, form) => switch (url.path) {
          '/account/enter' => ok('{"ok":false,"code":true,"phone":"+992 93 123 45 67","wait":0}'),
          '/account/code/again' => ok('{"ok":true,"wait":60}'),
          _ => ok('{"ok":false,"lost":true,"why":"Прошло много времени."}'),
        };
    await newAccount(tester);
    await tester.tap(find.text('Отправить ещё раз'));
    await settle(tester);
    expect(find.text('Отправили новый код.'), findsOneWidget);
    expect(find.textContaining('через 0:'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await settle(tester);
    expect(find.text('Вход в NAMO'), findsOneWidget);
    expect(find.text('Прошло много времени.'), findsOneWidget);
  });

  testWidgets('забыли пароль: номер, код, новый пароль — и человек вошёл туда, куда шёл', (tester) async {
    var step = 'code';
    site = (method, url, form) => switch ((method, url.path)) {
          ('GET', '/account/forgot') => ok(forgotPage),
          ('POST', '/account/forgot') => go('/account/code'),
          ('POST', '/account/code') => () {
              step = 'new';
              return go('/account/code');
            }(),
          ('GET', '/account/code') => ok(step == 'code' ? codePage() : newPage),
          ('POST', '/account/password') => go('/me'),
          _ => ok(cabinet),
        };
    await openLogin(tester);
    await tester.tap(find.text('Забыли пароль?'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '931234567');
    await tester.tap(find.text('Получить код'));
    await settle(tester);
    expect(find.textContaining('Отправить ещё раз через 0:'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await settle(tester);
    expect(find.text('Новый пароль'), findsOneWidget);
    await signIn(tester);
    await tester.enterText(find.byType(TextField), 'secret99');
    await tester.tap(find.text('Сохранить и войти'));
    await settle(tester);
    expect(result, isTrue);
    expect(find.text('войти'), findsOneWidget);
  });

  testWidgets('забыли пароль: «Изменить номер» остаётся на экране, «Войти» возвращает к входу', (tester) async {
    site = (method, url, form) => method == 'POST' ? go('/account/code') : ok(url.path == '/account/code' ? codePage() : forgotPage);
    await openLogin(tester);
    await tester.tap(find.text('Забыли пароль?'));
    await settle(tester);
    await tester.tap(find.text('Получить код'));
    await settle(tester);
    await tester.tapOnText(find.textRange.ofSubstring('Изменить номер'));
    await settle(tester);
    expect(find.byType(SitePageScreen), findsOneWidget);
    expect(find.text('Получить код'), findsOneWidget);
    await tester.tapOnText(find.textRange.ofSubstring('Войти'));
    await settle(tester);
    expect(find.text('Вход в NAMO'), findsOneWidget);
    expect(find.byType(SitePageScreen), findsNothing);
  });

  testWidgets('подтвердить номер: SMS отправляется один раз, обновление страницы новую не просит', (tester) async {
    site = (method, url, form) => url.path == '/me/phone' ? go('/account/code') : ok(codePage());
    await tester.pumpWidget(MaterialApp(home: SitePageScreen(url: Uri.parse('https://namo.tj/me/phone'), post: true)));
    await settle(tester);
    expect(asked, ['POST /me/phone', 'GET /account/code']);
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1500);
    await settle(tester);
    expect(asked.where((a) => a == 'POST /me/phone').length, 1);
    expect(asked.last, 'GET /account/code');
  });

  test('кабинет: «Подтвердите номер»', () {
    String ask(String html) => Parse.me(Uri.parse('https://namo.tj/me/creator'), Parse.doc(html)).phoneAsk;
    expect(
      ask('<section class="push-hint"><div><b>Подтвердите номер</b><p>Пришлём SMS с кодом.</p></div><form method="post" action="/me/phone"><button>Получить код</button></form></section>'),
      'Пришлём SMS с кодом.',
    );
    expect(ask('<section class="push-hint"><p>Другое</p></section>'), '');
  });
}
