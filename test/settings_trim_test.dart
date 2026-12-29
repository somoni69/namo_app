import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/parsers.dart';
import 'package:namo_app/page/settings_trim.dart';
import 'package:namo_app/page/site_page.dart';

// Как dash_settings.html у бренда со входом через Telegram, данные выдуманы.
const settingsHtml = '''
<section class="dash-main"><header class="dash-head"><div><h1>Настройки</h1></div></header>
<form class="panel form" method="post" action="/me/settings">
  <h2>Уведомления в Telegram</h2>
  <label class="agree"><input type="checkbox" name="notify_stats" value="1" checked><span>Статистика раз в неделю и напоминания</span></label>
  <p class="muted small">Решения модератора и ответы на запросы приходят всегда.</p>
  <h2>Уведомления в приложении</h2><input type="hidden" name="push_shown" value="1">
  <label class="agree"><input type="checkbox" name="push" value="1" checked><span>Присылать уведомления в приложение NAMO</span><small>Отклики авторов. Ещё нужно разрешить уведомления.</small></label>
  <div class="row-btns"><button class="btn btn-red" type="submit">Сохранить настройки</button></div>
</form>
<section class="panel" id="notify"><h2>Куда присылать уведомления</h2><div class="note-rows"><div class="note-row" data-sound hidden><b>Звук на сайте</b></div></div></section>
<section class="panel"><h2>Где вы вошли</h2><ul class="sess">
  <li><div><b>Android · браузер</b> <span class="muted">Это устройство</span><small>Вход 28.12, последняя активность 28.12, 06:26</small></div></li>
  <li><div><b>Windows · Chrome</b><small>Вход 16.12, последняя активность 20.12, 10:00</small></div><form method="post" action="/me/sessions/revoke"><input type="hidden" name="sid" value="9"><button class="btn btn-sm" type="submit">Выйти на нём</button></form></li></ul>
  <div class="row-btns"><form method="post" action="/logout"><button class="btn" type="submit">Выйти</button></form><form method="post" action="/logout/all"><button class="btn" type="submit">Выйти на всех устройствах</button></form></div></section>
<section class="panel"><h2>Удаление аккаунта</h2>
  <p>Модератор удалит ваши анкеты, объявления, посты в канале и личные данные в течение 30 дней. Восстановить их будет нельзя. Резервные копии базы хранятся до 14 дней. <a href="/delete-account">Что удаляется и что остаётся</a></p>
  <form method="post" action="/me/delete" class="line-form"><input class="ctl" name="reason" placeholder="Причина, если хотите рассказать"><button class="btn" type="submit">Запросить удаление</button></form></section>
</section>''';

void main() {
  testWidgets('настройки: коротко, но те же поля уходят на сайт и действия на месте', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final root = Parse.doc(settingsHtml).querySelector('.dash-main')!;
    trimSettings(root);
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
    expect(find.text('Уведомления'), findsOneWidget);
    expect(find.text('Куда присылать уведомления'), findsNothing); // пустой раздел
    expect(find.textContaining('приходят всегда', findRichText: true), findsNothing);
    expect(find.textContaining('Это устройство', findRichText: true), findsNothing);
    expect(find.textContaining('за 30 дней. Восстановить нельзя.', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Уведомления в приложении'));
    await tester.pump();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(sent.single.fields.map((e) => '${e.key}=${e.value}'), ['notify_stats=1', 'push_shown=1']);

    await tester.tap(find.text('Другие устройства: 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Активность 20.12', findRichText: true), findsOneWidget);
    // Список устройств — по левому краю, вровень с заголовком.
    expect(
      tester.getTopLeft(find.textContaining('Активность 20.12', findRichText: true)).dx,
      tester.getTopLeft(find.text('Другие устройства: 1')).dx,
    );
    // «Выйти» — в одной строке с устройством, справа.
    final device = tester.getRect(find.textContaining('Активность 20.12', findRichText: true));
    final exit = tester.getRect(find.text('Выйти').first);
    expect(exit.left, greaterThan(device.right));
    expect(exit.center.dy, closeTo(device.center.dy, 4));
    await tester.tap(find.text('Выйти').first);
    await tester.pumpAndSettle();
    expect(sent.last.action, '/me/sessions/revoke');
    expect(find.text('Выйти везде'), findsOneWidget);
    expect(find.text('Запросить удаление'), findsOneWidget);
  });
}
