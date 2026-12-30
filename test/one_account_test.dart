import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/parsers.dart';
import 'package:namo_app/page/settings_trim.dart';
import 'package:namo_app/page/site_page.dart';
import 'package:namo_app/screens/login_screen.dart';

import 'fake_site.dart';

String settings(String text, String buttons) => '''
<main><section class="dash-main"><header class="dash-head"><h1>Настройки</h1></header>
<section class="panel" id="notify"><h2>Куда присылать уведомления</h2><div class="note-rows">
<form class="note-row" method="post" action="/me/notes/telegram"><div><b>В Telegram</b><p>$text</p></div><div class="push-btns">$buttons</div></form>
</div></section></section></main>''';
const off = '<button class="btn btn-sm" type="submit" name="off" value="1">Отключить</button>';
const onText = 'Подключён. Бот и сайт — один аккаунт: анкету и чаты можно вести и там, уведомления приходят от бота NAMO.';

void main() {
  useFakeSite();

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.binding.setSurfaceSize(const Size(390, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('вход: номер есть в боте — сначала Telegram, новый аккаунт только по кнопке', (tester) async {
    final forms = <Map<String, String>>[];
    site = (method, url, form) {
      forms.add(form);
      return ok(forms.length == 1
          ? '{"ok":false,"field":"phone","why":"Похоже, вы уже есть в боте","twin":true}'
          : '{"ok":false,"field":"password","why":"Слишком простой пароль."}');
    };
    await pump(tester, const LoginScreen());
    await tester.enterText(find.byType(TextField).first, '93 123 45 67');
    await tester.enterText(find.byType(TextField).last, 'secret77');
    await tester.tap(find.text('Продолжить'));
    await settle(tester);
    expect(forms.single.containsKey('new'), isFalse);
    expect(find.text('Похоже, вы уже есть в боте NAMO'), findsOneWidget);
    expect(find.text('Войти через Telegram'), findsOneWidget);
    expect(find.text('Продолжить'), findsNothing);

    await tester.tap(find.text('Создать новый аккаунт'));
    await settle(tester);
    expect(forms.last['new'], '931234567');
    expect(forms.last['password'], 'secret77');
    expect(find.text('Слишком простой пароль.'), findsOneWidget);

    // Другой номер — вопрос снят.
    await tester.enterText(find.byType(TextField).first, '93 123 45 68');
    await settle(tester);
    expect(find.text('Похоже, вы уже есть в боте NAMO'), findsNothing);
    expect(find.text('Продолжить'), findsOneWidget);
  });

  testWidgets('подключить Telegram: вернулись из бота — видим, что получилось', (tester) async {
    var linked = false;
    site = (method, url, form) => switch (url.path) {
          '/me/telegram' when linked => (status: 303, body: '', to: '/me/settings'),
          '/me/telegram' => ok('<main><section><h1>Один аккаунт на сайте и в боте</h1><ol class="path">'
              '<li><h3>Откройте бота</h3><p>Нажмите кнопку ниже, а в Telegram — «Старт».</p></li></ol>'
              '<div class="row-btns"><a class="btn btn-red btn-lg" href="tg://resolve?domain=namo_bot&start=note_1">Открыть бота</a></div></section></main>'),
          _ => ok(settings(onText, off)),
        };
    await pump(tester, SitePageScreen(url: Uri.parse('https://namo.tj/me/telegram')));
    await settle(tester);

    Future<void> back() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
    }

    await back(); // в бот не ходили — сайт не спрашиваем
    expect(asked, ['GET /me/telegram']);
    await tester.tap(find.text('Открыть бота'));
    await settle(tester);
    await back(); // вернулись, не подключив: страница на месте
    expect(find.text('Открыть бота'), findsOneWidget);
    linked = true;
    await back();
    expect(find.textContaining('один аккаунт с ботом', findRichText: true), findsOneWidget);
    expect(find.text('Отключить'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('анкета гостя: «вы уже есть в боте», обновление ведёт на обычный адрес', (tester) async {
    site = (method, url, form) => ok('<main><h1>Анкета модели</h1>${form['phone'] == null ? '' : '<section class="msg twin-ask"><h2>Похоже, вы уже есть в боте NAMO</h2><a class="btn btn-red" href="/login?via=telegram&next=/me/creator/profile">Войти через Telegram</a></section>'}'
        '<form data-here="/add/model" method="post" action="/add/model/start"><input type="hidden" name="phone" value="931234567">'
        '<input type="hidden" name="new" value="931234567"><button class="btn btn-lg" type="submit">Создать новый аккаунт</button></form></main>');
    await pump(tester, SitePageScreen(url: Uri.parse('https://namo.tj/add/model')));
    await settle(tester);
    await tester.tap(find.text('Создать новый аккаунт'));
    await settle(tester);
    expect(find.text('Войти через Telegram'), findsOneWidget);
    asked.clear();
    await tester.fling(find.byType(ListView), const Offset(0, 500), 1500);
    await settle(tester);
    expect(asked, ['GET /add/model']);
  });

  test('настройки: состояние Telegram коротко и без ошибок', () {
    String short(String text) {
      final root = Parse.doc(settings(text, off)).querySelector('.dash-main')!;
      trimSettings(root);
      return root.querySelector('.note-row p')!.text;
    }

    expect(short(onText), contains('уведомления приходят'));
    expect(short('Подключён. Бот и сайт — один аккаунт, а уведомления в Telegram вы выключили.'), contains('выключены'));
    expect(short('Подключён, но вы закрыли бота, и уведомления не доходят. Откройте бота и нажмите «Старт».'), contains('не доходят'));
    expect(short('Бот и сайт станут одним аккаунтом: анкета и чаты общие.'), contains('«Подключить»'));
  });

  test('кабинет: подсказка про анкету в боте', () {
    bool twin(String html) => Parse.me(Uri.parse('https://namo.tj/me/creator'), Parse.doc(html)).botTwin;
    expect(twin('<section class="push-hint"><a class="btn" href="/me/telegram">Подключить Telegram</a></section>'), isTrue);
    expect(twin('<section class="dash-main"></section>'), isFalse);
  });
}
