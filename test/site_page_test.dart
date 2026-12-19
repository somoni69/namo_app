import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/parsers.dart';
import 'package:namo_app/page/site_page.dart';
import 'package:namo_app/ui/kit.dart';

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

  testWidgets('отклик на заявку: две кнопки выбора пола отправляют gender=f/m с правильными стилями', (tester) async {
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
}
