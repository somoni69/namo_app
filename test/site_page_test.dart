import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/parsers.dart';
import 'package:namo_app/nav.dart';
import 'package:namo_app/page/site_page.dart';
import 'package:namo_app/screens/add_kind_screen.dart';
import 'package:namo_app/screens/my_profile_screen.dart';
import 'package:namo_app/ui/kit.dart';
import 'package:namo_app/ui/request_card.dart';

// Форма — как «Настройки» на сайте (dash_settings.html, данные выдуманы).
const _html = '''
<section class="dash-main">
<header class="dash-head"><div><h1>Настройки</h1></div></header>
<form class="panel form" method="post" action="/me/settings">
  <h2>Анкета</h2>
  <label class="agree"><input type="checkbox" name="visibility" value="hidden"><span>Скрыть анкету из каталога</span><small>Данные сохранятся.</small></label>
  <label class="agree"><input type="checkbox" name="notify_stats" value="1" checked><span>Статистика раз в неделю</span></label>
  <input type="hidden" name="push_shown" value="1">
  <div class="row-btns"><button class="btn btn-red" type="submit">Сохранить настройки</button></div>
</form>
<form method="post" action="/me/delete" class="line-form" data-confirm="Отправить запрос?" data-confirm-ok="Отправить">
  <input class="ctl" name="reason" maxlength="300" placeholder="Причина">
  <button class="btn" type="submit">Запросить удаление</button>
</form>
<script>alert(1)</script>
<p class="sr">не показывать</p>
</section>''';

void main() {
  testWidgets('форма сайта: флажки и отправка как в браузере', (tester) async {
    final root = Parse.doc(_html).querySelector('.dash-main')!;
    final sent = <SiteFormSubmit>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: root,
          base: Uri.parse('https://namo.tj/me/settings'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (s) async => sent.add(s),
        ),
      ),
    ));
    expect(find.text('Скрыть анкету из каталога'), findsOneWidget);
    expect(find.text('Данные сохранятся.'), findsOneWidget);
    expect(find.text('не показывать'), findsNothing);
    expect(find.textContaining('alert'), findsNothing);

    await tester.tap(find.text('Скрыть анкету из каталога'));
    await tester.pump();
    await tester.tap(find.text('Сохранить настройки'));
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
    final s = sent.single;
    expect(s.method, 'POST');
    expect(s.action, '/me/settings');
    expect(s.fields.map((e) => '${e.key}=${e.value}'), ['visibility=hidden', 'notify_stats=1', 'push_shown=1']);
  });

  testWidgets('форма с подтверждением: без «Отправить» ничего не уходит', (tester) async {
    final root = Parse.doc(_html).querySelector('.dash-main')!;
    final sent = <SiteFormSubmit>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: root,
          base: Uri.parse('https://namo.tj/me/settings'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (s) async => sent.add(s),
        ),
      ),
    ));
    await tester.enterText(find.byType(TextField), 'переезжаю');
    await tester.ensureVisible(find.text('Запросить удаление'));
    await tester.tap(find.text('Запросить удаление'));
    await tester.pumpAndSettle();
    expect(find.text('Отправить запрос?'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);

    await tester.tap(find.text('Запросить удаление'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отправить'));
    await tester.pumpAndSettle();
    expect(sent.single.action, '/me/delete');
    expect(sent.single.fields.map((e) => '${e.key}=${e.value}'), ['reason=переезжаю']);
  });

  testWidgets('отклик на объявление: две кнопки выбора пола отправляют gender=f/m с правильными стилями', (tester) async {
    const replyHtml = '''
<section class="ad-card">
  <p>В анкете не указан пол — выберите, и отклик уйдёт.</p>
  <form class="ad-card-act" method="post" action="/b/42/reply">
    <button class="btn btn-red btn-lg" type="submit" name="gender" value="f">Я девушка</button>
    <button class="btn btn-lg" type="submit" name="gender" value="m">Я парень</button>
  </form>
</section>''';
    final root = Parse.doc(replyHtml).querySelector('.ad-card')!;
    final sent = <SiteFormSubmit>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: root,
          base: Uri.parse('https://namo.tj/b/42/reply'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (s) async => sent.add(s),
        ),
      ),
    ));

    final btns = tester.widgetList<Btn>(find.byType(Btn)).toList();
    expect(btns, hasLength(2));
    expect(btns[0].kind, BtnKind.red);
    expect(btns[1].kind, BtnKind.outline);

    await tester.tap(find.text('Я девушка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Я парень'));
    await tester.pumpAndSettle();

    expect(sent, hasLength(2));
    expect(sent[0].action, '/b/42/reply');
    expect(sent[0].fields.map((e) => '${e.key}=${e.value}'), ['gender=f']);
    expect(sent[1].fields.map((e) => '${e.key}=${e.value}'), ['gender=m']);
  });

  testWidgets('отклик без нужной анкеты: видно, какая есть и какая нужна, номер объявления не теряется', (tester) async {
    Future<List<String>> tapAll(String foot, List<String> texts, List<String> buttons) async {
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SiteHtmlView(
            key: UniqueKey(),
            root: Parse.doc('<article class="ad-card"><footer class="ad-card-foot">$foot</footer></article>').querySelector('.ad-card')!,
            base: Uri.parse('https://namo.tj/b/42/reply'),
            cookie: '',
            onLink: (h) async => opened.add(h),
            onSubmit: (_) async {},
          ),
        ),
      ));
      for (final x in texts) {
        expect(find.textContaining(x, findRichText: true), findsWidgets);
      }
      for (final b in buttons) {
        await tester.tap(find.text(b));
        await tester.pumpAndSettle();
      }
      return opened;
    }

    expect(
      await tapAll(
        '<p>У вас анкета модели, а бренд ищет блогера. Заполните анкету блогера: отклик уйдёт сам, как только она выйдет.</p>'
        '<p class="ad-card-act"><a class="btn btn-red btn-lg" href="/add/blogger?reply=42">Заполнить анкету блогера</a></p>',
        ['У вас анкета модели, а бренд ищет блогера'],
        ['Заполнить анкету блогера'],
      ),
      ['/add/blogger?reply=42'],
    );
    expect(
      await tapAll(
        '<p>У вас анкета модели на проверке, а бренд ищет блогера. Анкету блогера можно заполнить после решения модератора.</p>'
        '<p class="ad-card-act"><a class="btn btn-red" href="/requests">Другие объявления</a><a class="btn" href="/me/creator">Мой кабинет</a></p>',
        ['после решения модератора'],
        ['Другие объявления', 'Мой кабинет'],
      ),
      ['/requests', '/me/creator'],
    );

    final pick = Nav.nativeFor(Uri.parse('https://namo.tj/add?reply=42'));
    expect((pick as AddKindScreen).reply, '42');
    final fix = Nav.nativeFor(Uri.parse('https://namo.tj/me/creator/profile?reply=42'));
    expect((fix as MyProfileScreen).query['reply'], '42');
  });

  testWidgets('объявление на проверке: «Отозвать» спрашивает и шлёт withdraw=1', (tester) async {
    const adsHtml = '''
<section class="dash-main"><div class="items"><article class="item" id="ad-42">
  <div class="item-body"><h2>Модель, девушка</h2><p><span class="st st-pending">На проверке</span></p></div>
  <div class="item-acts">
    <form method="post" action="/me/campaign/close" data-confirm="Точно отозвать объявление «Модель, девушка»? Модератор его больше не увидит, в канал оно не выйдет." data-confirm-ok="Да, отозвать"><input type="hidden" name="id" value="42"><input type="hidden" name="withdraw" value="1"><button class="btn btn-sm" type="submit">Отозвать</button></form>
  </div></article></div></section>''';
    final sent = <SiteFormSubmit>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: Parse.doc(adsHtml).querySelector('.dash-main')!,
          base: Uri.parse('https://namo.tj/me/brand/requests'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (s) async => sent.add(s),
        ),
      ),
    ));
    await tester.tap(find.text('Отозвать'));
    await tester.pumpAndSettle();
    expect(find.text('Точно отозвать объявление «Модель, девушка»?'), findsOneWidget);
    expect(find.text('Модератор его больше не увидит, в канал оно не выйдет.'), findsOneWidget);
    expect(sent, isEmpty);
    await tester.tap(find.text('Да, отозвать'));
    await tester.pumpAndSettle();
    expect(sent.single.action, '/me/campaign/close');
    expect(sent.single.fields.map((e) => '${e.key}=${e.value}'), ['id=42', 'withdraw=1']);
  });

  testWidgets('мои объявления: из закрытого набора можно открыть отклики, из прежней формы — нет', (tester) async {
    const adsHtml = '''
<section class="dash-main"><div class="items">
<article class="item" id="ad-230"><div class="item-body">
  <h2><a href="/b/230">Модели</a></h2><p class="meta">Объявление #230, 08.12.2026, Душанбе</p><p class="text">Съёмка каталога</p>
  <p><span class="st st-removed">Набор закрыт</span> <span class="meta">Откликов: 5</span></p></div><div class="item-acts"></div></article>
<article class="item" id="ad-231"><div class="item-body">
  <h2><a href="/b/231">Блогеры</a></h2><p class="meta">Объявление #231, 09.12.2026</p><p class="text">Обзор кафе</p>
  <p><span class="st st-published">Набор открыт</span> <span class="meta">Откликов: 3, новых: 2</span></p></div>
  <div class="item-acts"><a class="btn btn-sm btn-red" href="/me/brand/requests/231">Отклики: 3</a>
  <form method="post" action="/me/campaign/close"><input type="hidden" name="id" value="231"><button class="btn btn-sm" type="submit">Закрыть набор</button></form></div></article>
<article class="item" id="ad-7"><div class="item-body">
  <h2>Старое</h2><p class="meta">Объявление #7, 01.02.2026, Кафе</p>
  <p><span class="st st-removed">Набор закрыт</span> <span class="meta">Откликов: 4</span></p></div><div class="item-acts"></div></article>
</div></section>''';
    final links = <String>[];
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: Parse.doc(adsHtml).querySelector('.dash-main')!,
          base: Uri.parse('https://namo.tj/me/brand/requests'),
          cookie: '',
          onLink: (h) async => links.add(h),
          onSubmit: (_) async {},
        ),
      ),
    ));
    expect(find.text('Душанбе · 08.12.2026 · № 230'), findsOneWidget);
    await tester.tap(find.text('Смотреть отклики: 5'));
    await tester.tap(find.text('Смотреть отклики: 3, новых 2'));
    await tester.tap(find.text('Подробнее').first);
    expect(links, ['/me/brand/requests/230', '/me/brand/requests/231', '/b/230']);
    expect(find.text('Отклики: 3'), findsNothing); // кнопка сайта не дублируется
    expect(find.text('Закрыть набор'), findsOneWidget);
    expect(find.text('Откликов: 4'), findsOneWidget);
    expect(find.text('Смотреть отклики: 4'), findsNothing);
  });

  for (final open in [true, false]) {
    testWidgets('отклики, набор ${open ? 'открыт' : 'закрыт'}: карточка автора, действия и пояснение', (tester) async {
      String go(String what, String label) =>
          '<form method="post" action="/me/brand/replies/5/$what"><button class="btn btn-sm" type="submit">$label</button></form>';
      final html = '''
<section class="dash-main"><header class="dash-head"><div><p><a href="/me/brand/requests">Мои объявления</a></p><h1>Отклики</h1><p>Модели, Душанбе.</p></div></header>
<p class="msg">«Выбрать» — автор узнает, что вы его берёте. «Написать» — сначала обсудить. Новый разговор с автором — 1 контакт. <a href="/me/brand/plan">Подписка</a></p>
<div class="replies"><article class="reply is-fresh"><a class="reply-photo" href="/p/12"><span aria-hidden="true">ТА</span></a><div class="reply-body">
<p class="reply-top"><span class="st st-pending">Новый</span><time>08.12</time></p><h2><a href="/p/12">Тестовый Автор</a></h2>
<p class="meta">Модель, Душанбе</p><p class="reply-price">Съёмка — <b>400 сомони</b></p>
<div class="acts">${open ? go('pick', 'Выбрать') : ''}${go('chat', 'Написать')}
<form method="post" action="/me/brand/replies/5/skip"><button class="txt" type="submit">Не подходит</button></form></div></div></article></div></section>''';
      final links = <String>[];
      final sent = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SiteHtmlView(
            root: Parse.doc(html).querySelector('.dash-main')!,
            base: Uri.parse('https://namo.tj/me/brand/requests/230'),
            cookie: '',
            onLink: (h) async => links.add(h),
            onSubmit: (s) async => sent.add(s.action),
          ),
        ),
      ));
      expect(find.text('Мои объявления'), findsNothing);
      expect(find.textContaining('автор узнает', findRichText: true), open ? findsOneWidget : findsNothing);
      expect(find.textContaining('сначала обсудить', findRichText: true), findsOneWidget);
      expect(find.text('Выбрать'), open ? findsOneWidget : findsNothing);
      await tester.tap(find.text('Смотреть анкету'));
      expect(links, ['/p/12']);
      for (final b in [if (open) 'Выбрать', 'Написать', 'Не подходит']) {
        await tester.tap(find.text(b));
        await tester.pumpAndSettle();
      }
      expect(sent, [if (open) '/me/brand/replies/5/pick', '/me/brand/replies/5/chat', '/me/brand/replies/5/skip']);
    });
  }

  testWidgets('анкета ждёт оплаты: кнопка удаления запрашивает подтверждение и шлёт id', (tester) async {
    const unpaidHtml = '''
<section class="dash-main">
<section class="panel"><div class="block">
  <p><span class="st st-unpaid">Ждёт оплаты</span></p>
  <div class="row-btns">
    <a class="btn btn-red" href="/pay/tok_1234567890abcdefghij" data-pay-token="tok_1234567890abcdefghij" data-pay-title="Размещение анкеты" data-pay-sum="9">Оплатить 9 сомони</a>
    <form method="post" action="/me/creator/profile/drop" data-confirm="Удалить анкету?" data-confirm-ok="Да, удалить">
      <input type="hidden" name="id" value="42"><button class="btn" type="submit">Удалить</button>
    </form>
  </div>
</div></section></section>''';
    final root = Parse.doc(unpaidHtml).querySelector('.dash-main')!;
    final sent = <SiteFormSubmit>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: root,
          base: Uri.parse('https://namo.tj/me/creator/profile'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (s) async => sent.add(s),
        ),
      ),
    ));

    expect(find.text('Оплатить 9 сомони'), findsOneWidget);
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить анкету?'), findsOneWidget);
    await tester.tap(find.text('Да, удалить'));
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
    expect(sent.single.action, '/me/creator/profile/drop');
    expect(sent.single.fields.map((e) => '${e.key}=${e.value}'), ['id=42']);
  });

  testWidgets('карточки тарифов: цена, контакты, активный тариф и отправка', (tester) async {
    const planHtml = '''
<section class="dash-main">
<div class="plans">
  <article class="plan">
    <h3>Старт</h3>
    <p class="plan-n"><b>8</b> контактов</p>
    <p class="plan-price">90 сомони</p>
    <form method="post" action="/me/brand/plan/pay">
      <input type="hidden" name="item" value="p1">
      <button class="btn" type="submit">Выбрать</button>
    </form>
  </article>
  <article class="plan is-mine">
    <h3>Про</h3>
    <p class="plan-n"><b>20</b> контактов</p>
    <p class="plan-price">200 сомони</p>
    <p class="muted small">Статистика Instagram — скоро</p>
    <form method="post" action="/me/brand/plan/pay">
      <input type="hidden" name="item" value="p4">
      <button class="btn btn-red" type="submit">Продлить</button>
    </form>
  </article>
</div>
</section>''';
    final root = Parse.doc(planHtml).querySelector('.dash-main')!;
    final sent = <SiteFormSubmit>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: root,
          base: Uri.parse('https://namo.tj/me/brand/plan'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (s) async => sent.add(s),
        ),
      ),
    ));

    expect(find.text('Старт'), findsOneWidget);
    expect(find.text('8 контактов'), findsOneWidget);
    expect(find.text('90'), findsOneWidget);
    expect(find.text('сомони / 30 дн.'), findsNWidgets(2));
    expect(find.text('11,3 сом. за контакт'), findsOneWidget);
    expect(find.text('10 сом. за контакт'), findsOneWidget);
    expect(find.text('Ваш тариф'), findsOneWidget);
    expect(find.text('Статистика Instagram — скоро'), findsOneWidget);

    final btns = tester.widgetList<Btn>(find.byType(Btn)).toList();
    expect(btns, hasLength(2));
    expect(btns[0].kind, BtnKind.dark);
    expect(btns[0].expand, isTrue);
    expect(btns[1].kind, BtnKind.red);
    expect(btns[1].expand, isTrue);

    await tester.tap(find.text('Продлить'));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(sent.single.action, '/me/brand/plan/pay');
    expect(sent.single.fields.map((e) => '${e.key}=${e.value}'), ['item=p4']);
  });

  testWidgets('вкладки: единственная активная вкладка скрывается, две — показываются', (tester) async {
    const oneTab = '''
<section class="dash-main">
  <nav class="tabs" aria-label="Списки избранного">
    <a href="/me/brand/favorites?list=1" aria-current="page">Избранное <small>2</small></a>
  </nav>
</section>''';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: Parse.doc(oneTab).querySelector('.dash-main')!,
          base: Uri.parse('https://namo.tj/me/brand/favorites'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (_) async {},
        ),
      ),
    ));
    expect(find.text('Избранное 2'), findsNothing);

    const twoTabs = '''
<section class="dash-main">
  <nav class="tabs" aria-label="Списки избранного">
    <a href="/me/brand/favorites?list=1" aria-current="page">Избранное <small>2</small></a>
    <a href="/me/brand/favorites?list=2">Модели <small>1</small></a>
  </nav>
</section>''';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: Parse.doc(twoTabs).querySelector('.dash-main')!,
          base: Uri.parse('https://namo.tj/me/brand/favorites'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (_) async {},
        ),
      ),
    ));
    expect(find.text('Избранное 2'), findsOneWidget);
    expect(find.text('Модели 1'), findsOneWidget);
  });

  testWidgets('шаг формы: заголовок и пояснение отдельно; значения заявки подписаны', (tester) async {
    final root = Parse.doc('<main><form><fieldset><legend><h2>Последний шаг</h2><p>Портфолио по желанию.</p></legend>'
        '</fieldset></form></main>').querySelector('main')!;
    final r = Parse.requests(Parse.doc('<article class="call"><h2><a href="/b/7">Бренд</a></h2><p class="call-who">Модели</p>'
        '<p class="call-task">Съёмка</p><div class="call-foot"><dl><div><dt>Город</dt><dd>Душанбе</dd></div>'
        '<div><dt>Бюджет</dt><dd>500</dd></div><div><dt>Условия</dt><dd>Оплата</dd></div></dl></div></article>')).single;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          RequestCard(r: r, onReply: () {}),
          Expanded(
            child: SiteHtmlView(
              root: root, base: Uri.parse('https://namo.tj/add/model'), cookie: '', onLink: (_) async {}, onSubmit: (_) async {}),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Последний шаг'), findsOneWidget);
    expect(find.text('Портфолио по желанию.', findRichText: true), findsOneWidget);
    expect(find.text('Бюджет: 500', findRichText: true), findsOneWidget);
    expect(find.text('Условия: Оплата', findRichText: true), findsOneWidget);
    expect(find.text('Бренд · кого ищут: модели'), findsOneWidget);
  });

  testWidgets('поиск на странице: одно поле без отдельной кнопки, «Найти» и «Очистить» внутри', (tester) async {
    final root = Parse.doc('<main><form class="search-row" method="get" action="/companies" role="search">'
        '<label class="cat-find"><span class="sr">Поиск</span><input type="search" name="q" value="" '
        'placeholder="Название, товар или город" maxlength="80"></label>'
        '<button class="btn" type="submit">Найти</button></form></main>').querySelector('main')!;
    final sent = <SiteFormSubmit>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SiteHtmlView(
          root: root,
          base: Uri.parse('https://namo.tj/companies'),
          cookie: '',
          onLink: (_) async {},
          onSubmit: (s) async => sent.add(s),
        ),
      ),
    ));
    expect(find.text('Найти'), findsNothing);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);
    expect(find.byTooltip('Найти'), findsNothing);

    await tester.enterText(find.byType(TextField), 'WeBrand');
    await tester.pump();
    await tester.tap(find.byTooltip('Найти'));
    await tester.pumpAndSettle();
    expect(sent.single.method, 'GET');
    expect(sent.single.fields.map((e) => '${e.key}=${e.value}'), ['q=WeBrand']);

    await tester.tap(find.byTooltip('Очистить'));
    await tester.pumpAndSettle();
    expect(sent.last.fields.map((e) => '${e.key}=${e.value}'), ['q=']);
  });
}
