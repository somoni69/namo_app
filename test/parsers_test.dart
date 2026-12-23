import 'package:flutter_test/flutter_test.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/api/parsers.dart';

// Разметка — по шаблонам talent-board-v2/site/templates (данные выдуманы).
const _card = '''
<div class="board"><article class="print" data-card>
  <a class="print-link" href="/p/12" data-card-link="12">
    <span class="print-photo"><span class="print-crop shield"><span class="ph">АБ</span>
      <img src="/img/12/0.jpg?v=abc&w=560&sq=1" alt=""><img class="second" src="/img/12/1.jpg?v=abc&w=560&sq=1" alt=""></span>
      <span class="tag tag-video">видео</span></span>
    <span class="print-name"><span>Анна Б.</span></span>
    <span class="print-line">Модель, Худжанд</span>
    <span class="print-line">рост 161 см</span>
    <span class="print-price">Оплата или бартер</span>
    <span class="print-badges"><span class="badge badge-top">ТОП</span><span class="badge">Проверено</span></span>
  </a>
  <button class="mark" type="button" data-fav="12"></button>
</article></div>''';

const _profile = '''
<a class="crumb" href="/catalog?kind=model">Модели</a>
<article class="wrap profile">
  <div class="reel">
    <button class="g-slide"><img src="/img/12/0.jpg?w=1000" data-full="/img/12/0.jpg?w=1200"></button>
    <div class="g-slide"><video poster="/img/12/1.jpg?w=1000" src="/vid/12/1.mp4"></video></div>
  </div>
  <header class="who"><h1>Анна Б.</h1><p class="who-sub">Модель, Худжанд</p>
    <p class="who-badges"><span class="badge">Проверено</span></p></header>
  <dl class="spec">
    <div><dt>Возраст</dt><dd>18 лет</dd></div>
    <div><dt>Параметры</dt><dd>Рост 161, размер одежды S-M обувь 37</dd></div>
    <div><dt>Условия</dt><dd>Оплата или бартер</dd></div>
  </dl>
  <aside class="slip contact">
    <a class="btn btn-red btn-lg" href="/chat/new/12" data-go="/chat/new/12" data-pay="/chat/new/12/pay"
       data-pay-title="Разговор с автором" data-pay-done="Теперь напишите автору." data-pay-sum="2">Связаться с автором</a>
    <p class="slip-note">Разговор с автором — 2 сомони.</p>
    <p class="slip-report"><a href="tg://resolve?domain=namotj_bot&amp;start=report_12">Пожаловаться</a></p>
  </aside>
</article>
<section class="wrap bio">
  <div class="bio-col"><p class="bio-text">Снимаюсь для каталогов.</p></div>
  <div class="bio-col"><ul class="trust"><li><div><b>Анкету проверил модератор</b><span>Фото показывают работы автора</span></div></li></ul></div>
  <div class="bio-col"><div><h2 class="facts-h">Подписчики по площадкам</h2>
    <ul class="nums-list"><li><span>Instagram</span><b>12 тыс.</b></li></ul></div>
    <p class="note-line">Анкету посмотрели 31 раз.</p></div>
</section>
<section class="wrap section"><div class="section-head"><h2>Похожие авторы</h2></div>
  <div class="board board-4">$_card</div></section>''';

void main() {
  test('шапка чата: скрытое «печатает…» не попадает в роль', () {
    final h = Parse.chatHead(Parse.doc('''
<header class="chat-head"><div class="chat-head-who"><h1><a href="/p/12">Дина</a></h1>
<p data-who>Автор, разговор завершён</p>
<p class="chat-typing" data-typing hidden>печатает<i></i><i></i><i></i></p></div></header>'''));
    expect(h.name, 'Дина');
    expect(h.role, 'Автор, разговор завершён');
    expect(h.profileUrl, '/p/12');
  });

  test('карточка каталога', () {
    final c = Parse.cards(Parse.doc(_card)).single;
    expect(c.id, '12');
    expect(c.name, 'Анна Б.');
    expect(c.kindWord, 'Модель');
    expect(c.city, 'Худжанд');
    expect(c.summary, 'Рост 161 см. Оплата или бартер');
    expect(c.isTop, isTrue);
    expect(c.isVerified, isTrue);
    expect(c.hasVideo, isTrue);
    expect(c.tallPhoto, '/img/12/0.jpg?v=abc&w=1000');
  });

  test('уведомления: текст без даты, дата и время отдельно, новые', () {
    const html = '<ul class="list"><li class="is-new"><a class="list-link" href="/p/5"><svg></svg>'
        '<span><span class="sr">Новое:</span> Анкета опубликована. Изменения уже на сайте.</span>'
        '<time class="list-when" datetime="2026-12-15T14:30:00+05:00">15.12.2026 14:30</time></a></li>'
        '<li><a class="list-link" href="/me"><span>Запрос #3: в работе</span>'
        '<time>14.12.2026, 9:05</time></a></li>'
        '<li><a class="list-link" href="/me/chats/1"><span>Новое сообщение</span>'
        '<time datetime="2026-12-16 18:40:00">16.12.2026</time></a></li>'
        '<li><a class="list-link" href="/me/chats/2"><span>Ответ бренда</span>'
        '<time title="17.12.2026 10:15">17.12.2026</time></a></li>'
        '<li><a class="list-link" href="/me/old"><span>Старое событие</span>'
        '<time>10.12.2026</time></a></li></ul>';
    final n = Parse.notifications(Parse.doc(html));
    final expectedLocal = DateTime.parse('2026-12-15T14:30:00+05:00').toLocal();
    final expDate =
        '${expectedLocal.day.toString().padLeft(2, '0')}.${expectedLocal.month.toString().padLeft(2, '0')}.${expectedLocal.year}';
    final expTime = '${expectedLocal.hour.toString().padLeft(2, '0')}:${expectedLocal.minute.toString().padLeft(2, '0')}';

    expect(n.length, 5);
    expect(n[0].text, 'Анкета опубликована. Изменения уже на сайте.');
    expect(n[0].date, expDate);
    expect(n[0].time, expTime);
    expect(n[0].isNew, isTrue);

    expect(n[1].date, '14.12.2026');
    expect(n[1].time, '09:05');
    expect(n[1].href, '/me');
    expect(n[1].isNew, isFalse);

    expect(n[2].date, '16.12.2026');
    expect(n[2].time, '18:40');

    expect(n[3].date, '17.12.2026');
    expect(n[3].time, '10:15');

    expect(n[4].date, '10.12.2026');
    expect(n[4].time, isEmpty);
  });

  test('имя без значка «Статистика подтверждена»', () {
    const html = '<article class="print"><a class="print-link" href="/p/7"></a>'
        '<span class="print-name"><span>Руё</span><span title="Статистика подтверждена">'
        '<svg class="i ic"></svg><span class="sr">Статистика подтверждена</span></span></span></article>';
    expect(Parse.cards(Parse.doc(html)).single.name, 'Руё');
  });

  test('анкета модели: цифры, оплата разговора, похожие', () {
    final p = Parse.profile('12', Parse.doc(_profile));
    expect(p.name, 'Анна Б.');
    expect(p.isVerified, isTrue);
    expect(p.media.length, 2);
    expect(p.media[1].isVideo, isTrue);
    expect(p.keyStats.map((s) => '${s.label}=${s.value}'), ['Возраст=18', 'Рост=161', 'Одежда=S–M', 'Обувь=37']);
    expect(p.otherSpec, isEmpty);
    expect(p.about, 'Снимаюсь для каталогов.');
    expect(p.trust.single.title, 'Анкету проверил модератор');
    expect(p.facts.single.rows.single.value, '12 тыс.');
    expect(p.note, 'Анкету посмотрели 31 раз.');
    expect(p.similar.single.id, '12');
    final c = p.contact!;
    expect(c.payUrl, '/chat/new/12/pay');
    expect(c.href, '/chat/new/12');
    expect(c.amount, 2);
    expect(p.reportUrl, startsWith('tg://'));
  });

  test('объявления брендов', () {
    final r = Parse.requests(
      Parse.doc('''
<article class="call"><header class="call-top"><span class="firm-logo"><span>ТК</span><img src="/blogo/x.jpg"></span>
  <div><h2><a href="/b/325">Тест компания</a></h2><p class="call-what">1 отзыв</p></div></header>
  <p class="call-badges"><span class="badge">Проверенный бренд</span></p>
  <p class="call-who">Модели, девушки</p><p class="call-task">Съёмка платьев</p>
  <div class="call-foot"><dl><div><dt>Город</dt><dd>Душанбе</dd></div></dl><a class="btn" href="/b/325/reply">Откликнуться</a></div>
</article>'''),
    ).single;
    expect(r.id, '325');
    expect(r.brand, 'Тест компания');
    expect(r.logo, '/blogo/x.jpg');
    expect(r.task, 'Съёмка платьев');
    expect(r.facts.single.value, 'Душанбе');
    expect(r.replyUrl, '/b/325/reply');
    expect(r.badges, ['Проверенный бренд']);
    expect(r.isUrgent, isFalse);
  });

  test('срочное объявление бренда', () {
    final r = Parse.requests(
      Parse.doc('''
<article class="call"><header class="call-top"><div><h2><a href="/b/99">Бренд X</a></h2></div></header>
  <p class="call-who"><span class="badge badge-red">Срочно</span> Модели, девушки</p>
  <p class="call-task">Срочная съёмка</p>
  <div class="call-foot"><a class="btn" href="/b/99/reply">Откликнуться</a></div>
</article>'''),
    ).single;
    expect(r.isUrgent, isTrue);
    expect(r.who, 'Модели, девушки');
  });

  test('список чатов', () {
    final rows = Parse.chatRows(
      Parse.doc('''
<ul class="list chat-list"><li class="is-new"><a class="chat-row" href="/me/chats/7">
  <span class="face is-sm">З<img src="/img/5/0.jpg?w=200"></span>
  <span class="chat-row-text"><span class="chat-row-name"><b>Зулхича</b> <small>автор</small></span>
  <span class="chat-row-last">Вы: Здравствуйте!</span><span class="chat-row-typing">печатает…</span></span>
  <span class="chat-row-side"><time>14:05</time><b class="chat-count"><span class="sr">Новых сообщений:</span> 2</b></span>
</a></li></ul>'''),
    );
    final r = rows.single;
    expect(r.id, 7);
    expect(r.name, 'Зулхича');
    expect(r.role, 'автор');
    expect(r.last, 'Вы: Здравствуйте!');
    expect(r.when, '14:05');
    expect(r.unread, 2);
  });

  test('кабинет автора: статус, цифры, ТОП с полем sub', () {
    final me = Parse.me(
      Uri.parse('https://namo.tj/me/creator'),
      Parse.doc('''
<header class="dash-head"><div class="dash-head-who"><span class="face">ДИ<img src="/img/9/0.jpg?w=200"></span>
  <div><h1>Диловар</h1><p><span class="st st-published">Анкета опубликована</span></p></div></div>
  <a class="btn" href="/p/9">Открыть анкету</a></header>
<div class="todo todo-top"><div><b>Поднимите анкету в ТОП</b><small>30 сомони за 7 дней.</small></div>
  <form method="post" action="/me/creator/top" data-pay="/me/creator/top" data-pay-next="/me/creator" data-pay-title="ТОП анкеты" data-pay-sum="30">
  <input type="hidden" name="sub" value="9"><button class="btn" type="submit">Поднять в ТОП за 30 сомони</button></form></div>
<dl class="kpis"><div class="kpi"><dt><span>Просмотры за 7 дней</span></dt><dd><b>128</b></dd></div></dl>
<section class="block"><h2>Что добавить в анкету</h2><ul class="list"><li><a class="list-link" href="/me/creator/profile"><span>Добавьте ещё два фото<small>Брендам проще выбрать</small></span></a></li></ul></section>
'''),
    );
    expect(me.role, 'creator');
    expect(me.name, 'Диловар');
    expect(me.statusCode, 'published');
    expect(me.profileUrl, '/p/9');
    expect(me.kpis.single.value, '128');
    expect(me.tips.single.title, 'Добавьте ещё два фото');
    expect(me.tips.single.hint, 'Брендам проще выбрать');
    expect(me.payTop!.amount, 30);
    expect(me.payTop!.form, {'sub': '9'});
  });

  test('кабинет автора: статус unpaid и баннер оплаты размещения', () {
    final me = Parse.me(
      Uri.parse('https://namo.tj/me/creator'),
      Parse.doc('''
<header class="dash-head"><div class="dash-head-who"><span class="face">МА</span>
  <div><h1>Мадина</h1><p><span class="st st-unpaid">Ждёт оплаты</span></p></div></div></header>
<div class="todos">
  <div class="todo"><div><b>Анкета одобрена: осталось оплатить размещение</b>
    <small>После оплаты анкета сразу появится в каталоге и в Telegram-канале.</small></div>
    <a class="btn btn-sm btn-red" href="/me/creator/profile">Оплатить</a></div>
</div>
'''),
    );
    expect(me.role, 'creator');
    expect(me.statusCode, 'unpaid');
    expect(me.status, 'Ждёт оплаты');
    expect(me.hasProfile, isTrue);
    expect(me.payProfile, isNotNull);
    expect(me.payProfile!.title, 'Анкета одобрена: осталось оплатить размещение');
    expect(me.payProfile!.hint, contains('сразу появится в каталоге'));
    expect(me.payProfile!.href, '/me/creator/profile');
    expect(me.payProfile!.actionLabel, 'Оплатить');
  });

  test('кабинет автора: ТОП места 1–5 и 6–10 со свободными местами', () {
    final me = Parse.me(
      Uri.parse('https://namo.tj/me/creator'),
      Parse.doc('''
<header class="dash-head"><div class="dash-head-who"><div><h1>Амина</h1><p><span class="st st-published">Опубликована</span></p></div></div></header>
<div class="todo todo-top">
  <div><b>Поднимите анкету в ТОП</b>
    <small>10 мест на 7 дней.</small>
    <small>Свободно мест: 1–5 — 2 · 6–10 — 5.</small></div>
  <div class="row-btns">
    <form method="post" action="/me/creator/top" data-pay="/me/creator/top" data-pay-next="/me/creator" data-pay-title="ТОП анкеты, места 1–5" data-pay-sum="30">
      <input type="hidden" name="sub" value="7"><input type="hidden" name="grp" value="1">
      <button class="btn btn-sm btn-red" type="submit">Места 1–5 — 30 сомони</button></form>
    <form method="post" action="/me/creator/top" data-pay="/me/creator/top" data-pay-next="/me/creator" data-pay-title="ТОП анкеты, места 6–10" data-pay-sum="20">
      <input type="hidden" name="sub" value="7"><input type="hidden" name="grp" value="2">
      <button class="btn btn-sm" type="submit">Места 6–10 — 20 сомони</button></form>
  </div>
</div>
'''),
    );
    expect(me.topOffer, isNotNull);
    expect(me.topOffer!.notes, ['10 мест на 7 дней.', 'Свободно мест: 1–5 — 2 · 6–10 — 5.']);
    expect(me.topOffer!.actions, hasLength(2));
    expect(me.topOffer!.actions[0].form, {'sub': '7', 'grp': '1'});
    expect(me.topOffer!.actions[0].amount, 30);
    expect(me.topOffer!.actions[1].form, {'sub': '7', 'grp': '2'});
    expect(me.topOffer!.actions[1].amount, 20);
    expect(me.payTop!.amount, 30);
  });

  test('кабинет бренда: остаток контактов', () {
    final me = Parse.me(
      Uri.parse('https://namo.tj/me/brand'),
      Parse.doc('''
<header class="dash-head"><div class="dash-head-who"><div><h1>Brand A</h1></div></div></header>
<div class="todos"><div class="todo"><div><b>Контактов на счёте: 8</b><small>За следующие запросы платить не нужно.</small></div></div></div>
'''),
    );
    expect(me.role, 'brand');
    expect(me.contactsLeft, 8);
  });

  test('сравнение авторов: имена без инициалов, цены по строкам, проверки, кнопки «Связаться»', () {
    const html = '''
<table class="cmp">
  <thead><tr><td></td>
    <th scope="col"><a class="cmp-face" href="/p/12"><span class="shield"><span class="ph">Д</span><img src="/img/12/0.jpg?w=360"></span><b>Дина</b></a></th>
    <th scope="col"><a class="cmp-face" href="/p/15"><span class="shield"><span class="ph">К</span><img src="/img/15/0.jpg?w=360"></span><b>Кимиё</b></a></th>
  </tr></thead>
  <tbody>
    <tr><th scope="row">Кто</th><td>Модель</td><td>Модель</td></tr>
    <tr><th scope="row">Город</th><td>Душанбе</td><td>Душанбе</td></tr>
    <tr><th scope="row">Цены</th>
      <td class="best"><div>Сторис-: <b>300</b></div><div>Reels-: <b>700</b></div><div><b>Съёмка-1200</b></div><small>Дешевле всех</small></td>
      <td>—</td>
    </tr>
    <tr><th scope="row">Что проверено</th>
      <td><div class="yes"><svg></svg>Анкета</div><div class="no"><svg></svg>Ответы не подтверждены</div></td>
      <td><div class="yes"><svg></svg>Анкета</div><div class="yes"><svg></svg>Отвечает брендам</div></td>
    </tr>
    <tr><th scope="row"><span class="sr">Связаться</span></th>
      <td><a class="btn btn-red btn-sm" href="/chat/new/12" data-pay="/chat/new/12/pay" data-pay-title="Разговор с автором" data-pay-sum="25">Связаться</a></td>
      <td><a class="btn btn-red btn-sm" href="/chat/new/15">Связаться</a></td>
    </tr>
  </tbody>
</table>''';
    final d = Parse.compare(Parse.doc(html), ids: '12,15');
    expect(d.authors, hasLength(2));
    expect(d.authors[0].name, 'Дина');
    expect(d.authors[0].initials, 'Д');
    expect(d.authors[0].photo, '/img/12/0.jpg?w=360');
    expect(d.authors[0].contact!.payUrl, '/chat/new/12/pay');
    expect(d.authors[0].contact!.amount, 25);
    expect(d.authors[1].name, 'Кимиё');
    expect(d.authors[1].contact!.href, '/chat/new/15');

    expect(d.rows.map((r) => r.label), ['Кто', 'Город', 'Цены', 'Что проверено']);
    final prices = d.rows[2].cells[0];
    expect(prices.bestLabel, 'Дешевле всех');
    expect(prices.pairs.map((p) => '${p.label}=${p.value}'), ['Сторис=300', 'Reels=700', 'Съёмка=1200']);
    expect(d.rows[2].cells[1].isEmpty, isTrue);

    final checks0 = d.rows[3].cells[0].checks;
    expect(checks0.map((c) => '${c.ok}:${c.text}'), ['true:Анкета', 'false:Ответы не подтверждены']);
  });

  test('фильтр каталога → адрес', () {
    const f = CatalogFilter(kind: 'model', city: 'Худжанд', fmt: 'barter', hMin: '165', verified: true);
    expect(f.toQuery(), {'kind': 'model', 'city': 'Худжанд', 'fmt': 'barter', 'h_min': '165', 'verified': '1'});
    expect(f.extraCount, 2);
  });

  test('параметры модели: рост, вес, одежда и обувь в любой записи', () {
    String show(String raw) {
      final p = ModelParams.parse(raw);
      return [p.age, p.height, p.weight, p.clothes, p.shoes].join('|') + (p.complete ? '' : ' +');
    }

    expect(show('170 рост 52вес'), '|170|52||');
    expect(show('Рост 178 Вес 71 Размер S-M Обувь 41'), '|178|71|S–M|41');
    expect(show('1.87 Вес 67 Xl Обувь 43'), '|187|67||43 +');
    expect(show('20 лет Рост-168 Вес-55'), '20|168|55||');
    expect(show('20года, рост 1,65, размер одежды S, M, обувь 36'), '20|165||S–M|36');
    expect(show('1.77 размер одежды l обувь 43'), '|177||L|43');
    expect(show('182 , размер L, обувь 43'), '|182||L|43');
    expect(show('Рост 1.70 Размер одежды М.Л Обувь 37'), '|170||M–L|37');
    expect(show('рост 170 см, вес 48 кг'), '|170|48||');
    expect(show('185.см 88 кг'), '|185|88||');
    // Объёмы в цифры не разбираем — исходная строка остаётся на экране.
    expect(show('173,92-64-94, размер одежды S, обувь 39'), '|173||S|39 +');
    expect(show(''), '|||| +');
  });

  test('анкета: цена контакта берётся не из подсказки календаря', () {
    final p = Parse.profile('5', Parse.doc(
      '<aside class="slip contact"><div class="free"><p class="slip-note">Нажмите на свободный день.</p></div>'
      '<a class="btn btn-red" href="/chat/new/5" data-pay="/chat/new/5/pay">Связаться с автором</a>'
      '<p class="slip-note">Статистика видна после входа. Новый разговор с автором — 1 контакт: подписка от 90 сомони '
      'в месяц или 15 сомони за контакт. Переписка на сайте и в боте NAMO — один разговор.</p></aside>',
    ));
    expect(p.contact!.note, startsWith('Статистика видна после входа'));
    expect(p.contact!.cost, '1 контакт: подписка от 90 сомони в месяц или 15 сомони за контакт');
  });

  test('анкета: пояснений под кнопкой нет — цена контакта из нижней полосы', () {
    AuthorProfile page(String bar) => Parse.profile('5', Parse.doc(
      '<aside class="slip contact"><a class="btn btn-red" href="/chat/new/5" data-pay="/chat/new/5/pay">Связаться с автором</a>'
      '<p class="slip-note">Цены и статистика видны после входа.</p></aside>'
      '<div class="stick" data-sticky-cta><p><b>Анна Б.</b>$bar</p><a class="btn btn-red" href="/chat/new/5">Связаться</a></div>',
    ));
    expect(page('Разговор — 1 контакт').contact!.cost, '1 контакт');
    expect(page('Разговор — 1 контакт').contact!.note, contains('после входа'));
    expect(page('Написать — бесплатно').contact!.cost, '');
  });

  test('дата объявления — со страницы бренда, у нужного объявления', () {
    final d = Parse.doc(
      '<article class="call"><p class="call-what">01.12.2026</p><a class="btn" href="/b/7/reply">Откликнуться</a></article>'
      '<article class="call"><p class="call-what">18.12.2026</p><a class="btn" href="/b/8/reply">Откликнуться</a></article>',
    );
    expect(Parse.requestDate(d, '8'), '18.12.2026');
    expect(Parse.requestDate(d, '9'), isEmpty);
  });

  test('кабинет автора: почему анкету нельзя изменить — вместо советов', () {
    Me parse(String note) => Parse.me(
      Uri.parse('https://namo.tj/me/creator'),
      Parse.doc('<header class="dash-head"><div class="dash-head-who"><div><h1>Амина</h1>'
          '<p><span class="st st-pending">На проверке</span></p></div></div></header>'
          '<section class="block"><h2>Что добавить в анкету</h2><p class="muted">$note</p></section>'),
    );
    expect(parse('Анкета на проверке. Изменить её можно будет после решения модератора.').tipsNote, startsWith('Анкета на проверке.'));
    expect(parse('Анкета заполнена. Обновляйте статистику раз в месяц.').tipsNote, isEmpty);
  });

  test('кабинет автора без анкеты: цена размещения — с сайта', () {
    final me = Parse.me(
      Uri.parse('https://namo.tj/me/creator'),
      Parse.doc('<header class="dash-head"><div class="dash-head-who"><div><h1>Амина</h1></div></div></header>'
          '<div class="empty"><h2>Создайте анкету</h2><p>По ней бренды найдут вас в каталоге. Размещение — от 15 сомони в месяц.</p>'
          '<div class="row-btns"><a class="btn btn-red" href="/add">Создать анкету</a></div></div>'),
    );
    expect(me.hasProfile, isFalse);
    expect(me.createHint, 'По ней бренды найдут вас в каталоге. Размещение — от 15 сомони в месяц.');
  });
}
