import 'package:flutter_test/flutter_test.dart';
import 'package:namo_app/api/parsers.dart';
import 'package:namo_app/api/site_form.dart';

// Разметка — по шаблону talent-board-v2/site/templates/add.html (правка анкеты модели, данные выдуманы).
const _page = '''
<section class="wrap form-page">
<h1>Изменить: Модель</h1>
<p class="msg msg-fix" role="alert"><b>Модератор просит исправить:</b> добавьте фото в полный рост.</p>
<form class="form wz" method="post" action="/add/model" enctype="multipart/form-data" data-add-form data-validate novalidate>
  <div class="err-summary" role="alert"><p>Исправьте отмеченные поля: 1. Остальное мы сохранили.</p></div>
  <div class="err-summary" data-err-summary role="alert" hidden></div>
  <input type="text" name="website" class="hp" tabindex="-1">
  <input type="hidden" name="stage" value="stg123">
  <input type="hidden" name="edit" value="12">
  <fieldset class="form-sec wz-step" id="step-you"><legend class="wz-legend"><h2 class="wz-q">О вас</h2></legend>
    <div class="add-field"><label for="f-name">Имя</label>
      <input id="f-name" type="text" name="name" value="Диловар" maxlength="60" data-req></div>
    <div class="add-field"><label for="f-city">Город</label>
      <select id="f-city" name="city" data-custom data-req><option value="">Выберите</option>
        <option value="Душанбе">Душанбе</option><option value="Худжанд">Худжанд</option>
        <option value="__other" selected>Другой город</option></select>
      <input type="text" name="city_other" maxlength="40" value="Исфара" data-other></div>
    <div class="add-field has-err"><label for="f-age">Возраст</label>
      <input id="f-age" type="text" name="age" value="20" inputmode="numeric" data-req><p class="err">Проверьте возраст.</p></div>
    <div class="add-field"><label for="f-phone">Номер телефона</label>
      <span class="tel-row"><b>+992</b><input id="f-phone" type="tel" name="phone" value="931234567" data-req></span>
      <p class="hint">Нужен модератору. Брендам не показываем.</p></div>
  </fieldset>
  <fieldset class="form-sec wz-step" id="step-do"><legend class="wz-legend"><h2 class="wz-q">Как вы работаете</h2></legend>
    <fieldset class="add-field pick-field"><legend>Как работаете</legend>
      <div class="opts"><label class="opt"><input type="radio" name="fmt" value="paid" checked data-req><span>Оплата</span></label>
      <label class="opt"><input type="radio" name="fmt" value="barter"><span>Бартер</span></label></div></fieldset>
    <div class="add-params"><div class="param-grid"><div class="add-field param"><label for="f-m_h">Рост, см</label>
      <input id="f-m_h" type="text" name="m_h" value="183" inputmode="numeric" data-req></div></div></div>
  </fieldset>
  <fieldset class="form-sec wz-step" id="step-photos"><legend class="wz-legend"><h2 class="wz-q">Фото и о себе</h2></legend>
    <div class="add-field"><label for="f-media">Фото и видео</label>
      <p class="hint">Сейчас в анкете файлов: 2. Новые файлы заменят все старые. Если ничего не загружать, останутся прежние.</p>
      <div class="drop" data-drop><input id="f-media" type="file" name="media" multiple data-max="10" data-stage="stg123"></div>
      <div data-staged-box><input type="hidden" name="staged" value="ab12.jpg"></div></div>
    <div class="add-field"><label for="f-about">О себе</label>
      <textarea id="f-about" name="about" rows="5" maxlength="1000">Хорошо разбираюсь в моде.</textarea></div>
  </fieldset>
  <fieldset class="form-sec wz-step" id="step-more"><legend class="wz-legend"><h2 class="wz-q">Последний шаг</h2></legend>
    <div class="more-list"><details class="form-more"><summary><b>Аудитория</b> <span>Охват</span></summary>
      <div class="more-body"><div class="add-field"><label for="f-lang">Язык</label><input id="f-lang" type="text" name="lang" value=""></div></div>
    </details></div>
  </fieldset>
  <div class="form-tail"><label class="agree add-field"><input id="f-agree" type="checkbox" name="agree" value="1" data-req>
    <span>Соглашаюсь с правилами размещения.</span></label></div>
</form></section>''';

void main() {
  test('форма правки анкеты: поля, группы, ошибки, фото', () {
    final f = SiteForm.parse(Parse.doc(_page))!;
    expect(f.action, '/add/model');
    expect(f.kindWord, 'Модель');
    expect(f.stage, 'stg123');
    expect(f.hidden['edit'], '12');
    expect(f.hidden['website'], '');
    expect(f.staged, ['ab12.jpg']);
    expect(f.maxMedia, 10);
    expect(f.mediaNote, startsWith('Сейчас в анкете файлов: 2'));
    expect(f.notice, contains('полный рост'));
    expect(f.summary, contains('Исправьте отмеченные поля'));

    expect(f['name']!.value, 'Диловар');
    expect(f['name']!.group, 'О вас');
    final city = f['city']!;
    expect(city.kind, FieldKind.select);
    expect(city.custom, isTrue);
    expect(city.display, 'Исфара');
    expect(f['age']!.error, 'Проверьте возраст.');
    expect(f['age']!.numeric, isTrue);
    expect(f['phone']!.kind, FieldKind.tel);
    expect(f['fmt']!.kind, FieldKind.radio);
    expect(f['fmt']!.display, 'Оплата');
    expect(f['m_h']!.value, '183');
    expect(f['about']!.value, 'Хорошо разбираюсь в моде.');
    expect(f['lang']!.group, 'Аудитория');
    expect(f['agree']!.checked, isFalse);
    expect(f.fields.containsKey('media'), isFalse);
    expect(f.fields.containsKey('website'), isFalse);
  });

  test('отправка: как браузер, с повторяющимися staged', () {
    final f = SiteForm.parse(Parse.doc(_page))!;
    f['agree']!.checked = true;
    f['city']!.value = 'Худжанд';
    final body = f.body(['n1.jpg', 'n2.mp4']);
    String? one(String k) => body.where((e) => e.key == k).map((e) => e.value).firstOrNull;
    expect(one('stage'), 'stg123');
    expect(one('edit'), '12');
    expect(one('agree'), '1');
    expect(one('city'), 'Худжанд');
    expect(one('city_other'), '');
    expect(one('fmt'), 'paid');
    expect(body.where((e) => e.key == 'staged').map((e) => e.value), ['n1.jpg', 'n2.mp4']);
  });

  test('страница «Моя анкета»: статус и ссылка на правку', () {
    final st = MyProfileState.parse(Parse.doc('''
<header class="dash-head"><div><h1>Моя анкета</h1></div><a class="btn" href="/add/model?edit=12">Изменить анкету</a></header>
<section class="panel"><div class="block">
  <p><span class="st st-published">Опубликована</span></p><p class="meta">Анкета #12, 01.12.2026</p>
  <p>Анкета есть в каталоге и в Telegram-канале. <a href="/p/12">Посмотреть её глазами бренда</a></p>
</div></section>'''));
    expect(st.code, 'published');
    expect(st.editUrl, '/add/model?edit=12');
    expect(st.publicUrl, '/p/12');
    expect(st.pay, isNull);
    expect(st.drop, isNull);
  });

  test('страница «Моя анкета»: unpaid с оплатой и удалением', () {
    final st = MyProfileState.parse(Parse.doc('''
<section class="dash-main">
<header class="dash-head"><div><h1>Моя анкета</h1></div></header>
<section class="panel"><div class="block">
  <p><span class="st st-unpaid">Ждёт оплаты</span></p>
  <p class="meta">Анкета #42, 18.12.2026</p>
  <p>Модератор одобрил анкету. Осталось оплатить размещение — <b>9 сомони</b>, один раз и без срока. Оплатить нужно до 21.12.2026 12:00, иначе анкета снимется.</p>
  <div class="row-btns">
    <a class="btn btn-red" href="/pay/tok_1234567890abcdefghij" data-pay-token="tok_1234567890abcdefghij" data-pay-next="/me/creator/profile" data-pay-title="Размещение анкеты" data-pay-sum="9" data-pay-done="Анкета выходит." data-pay-now>Оплатить 9 сомони</a>
    <form method="post" action="/me/creator/profile/drop" data-confirm="Удалить анкету? Оплачивать её не придётся." data-confirm-ok="Да, удалить">
      <input type="hidden" name="id" value="42"><button class="btn" type="submit">Удалить</button>
    </form>
  </div>
</div></section></section>'''));
    expect(st.code, 'unpaid');
    expect(st.status, 'Ждёт оплаты');
    expect(st.editUrl, isNull);
    expect(st.text, contains('9 сомони'));
    expect(st.pay, isNotNull);
    expect(st.pay!.payToken, 'tok_1234567890abcdefghij');
    expect(st.pay!.payTitle, 'Размещение анкеты');
    expect(st.pay!.amount, 9);
    expect(st.pay!.payDone, 'Анкета выходит.');
    expect(st.pay!.label, 'Оплатить 9 сомони');
    expect(st.pay!.href, '/me/creator/profile');
    expect(st.drop, isNotNull);
    expect(st.drop!.id, '42');
    expect(st.drop!.action, '/me/creator/profile/drop');
    expect(st.drop!.label, 'Удалить');
    expect(st.drop!.confirm, 'Удалить анкету? Оплачивать её не придётся.');
    expect(st.drop!.confirmOk, 'Да, удалить');
  });

  test('страница «Моя анкета»: после нажатия «Удалить» (?dropping=1)', () {
    final st = MyProfileState.parse(Parse.doc('''
<section class="dash-main">
<header class="dash-head"><div><h1>Моя анкета</h1></div></header>
<p class="msg" data-toast>Удаляем анкету: оплачивать её не нужно.</p>
<section class="panel"><div class="block">
  <p><span class="st st-unpaid">Ждёт оплаты</span></p>
  <p>Анкета ждёт оплаты. Обновите страницу через минуту.</p>
</div></section></section>'''));
    expect(st.code, 'unpaid');
    expect(st.notice, 'Удаляем анкету: оплачивать её не нужно.');
    expect(st.text, 'Анкета ждёт оплаты. Обновите страницу через минуту.');
    expect(st.pay, isNull);
    expect(st.drop, isNull);
  });

  test('страница «Моя анкета»: выбор срока (1/3/12 месяцев) при unpaid', () {
    final st = MyProfileState.parse(Parse.doc('''
<section class="dash-main">
<section class="panel"><div class="block">
  <p><span class="st st-unpaid">Ждёт оплаты</span></p>
  <p>Модератор одобрил анкету. Чтобы её увидели бренды, выберите срок.</p>
  <div class="row-btns">
    <form method="post" action="/me/creator/profile/term" data-pay="/me/creator/profile/term" data-pay-next="/me/creator/profile" data-pay-title="Анкета на 1 месяц" data-pay-sum="15" data-pay-done="Анкета выходит.">
      <input type="hidden" name="id" value="42"><input type="hidden" name="months" value="1">
      <button class="btn btn-red" type="submit">1 месяц — 15 сомони</button></form>
    <form method="post" action="/me/creator/profile/term" data-pay="/me/creator/profile/term" data-pay-next="/me/creator/profile" data-pay-title="Анкета на 3 месяца" data-pay-sum="40" data-pay-done="Анкета выходит.">
      <input type="hidden" name="id" value="42"><input type="hidden" name="months" value="3">
      <button class="btn" type="submit">3 месяца — 40 сомони</button></form>
  </div>
  <div class="row-btns">
    <form method="post" action="/me/creator/profile/drop" data-confirm="Удалить анкету?" data-confirm-ok="Да, удалить">
      <input type="hidden" name="id" value="42"><button class="btn" type="submit">Удалить</button></form>
  </div>
</div></section></section>'''));
    expect(st.code, 'unpaid');
    expect(st.termActions, hasLength(2));
    expect(st.termActions[0].amount, 15);
    expect(st.termActions[0].form, {'id': '42', 'months': '1'});
    expect(st.termActions[0].label, '1 месяц — 15 сомони');
    expect(st.termActions[1].amount, 40);
    expect(st.termActions[1].form, {'id': '42', 'months': '3'});
    expect(st.drop, isNotNull);
  });

  test('страница «Моя анкета»: срок публикации и продление (published / expired)', () {
    final st = MyProfileState.parse(Parse.doc('''
<section class="dash-main">
<section class="panel"><div class="block">
  <p><span class="st st-published">Опубликована</span></p>
  <p>В каталоге до <b>20 января</b>. Продлите заранее — новый срок прибавится к текущему.</p>
  <div class="row-btns">
    <form method="post" action="/me/creator/profile/term" data-pay="/me/creator/profile/term" data-pay-next="/me/creator/profile" data-pay-title="Анкета на 1 месяц" data-pay-sum="15">
      <input type="hidden" name="kind" value="model"><input type="hidden" name="months" value="1">
      <button class="btn" type="submit">1 месяц — 15 сомони</button></form>
  </div>
</div></section></section>'''));
    expect(st.code, 'published');
    expect(st.listingText, contains('В каталоге до 20 января'));
    expect(st.termActions.single.form, {'kind': 'model', 'months': '1'});
  });

  test('страница «Моя анкета»: на проверке нет ни правки, ни «Создать анкету» из меню сайта', () {
    final st = MyProfileState.parse(Parse.doc('''
<header><a class="btn" href="/add">Разместить анкету</a></header>
<section class="dash-main">
<header class="dash-head"><div><h1>Моя анкета</h1></div></header>
<p class="msg" data-toast>Запомнили: отклик уйдёт сам, как только анкета появится в каталоге.</p>
<section class="panel"><div class="block">
  <p><span class="st st-pending">На проверке</span></p>
  <p>Модератор проверит анкету, обычно за два часа.</p>
</div></section></section>'''));
    expect(st.code, 'pending');
    expect(st.editUrl, isNull);
    expect(st.createUrl, isNull);
    expect(st.notice, startsWith('Запомнили: отклик уйдёт сам'));
  });
}
