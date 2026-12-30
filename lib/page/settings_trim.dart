import 'package:html/dom.dart' as dom;

/// «Настройки» сайта в приложении — без длинных пояснений: только переключатели, кнопки и короткие подписи.
/// Поля форм не трогаем, на сайт уходит то же самое. Незнакомый текст остаётся как есть.
void trimSettings(dom.Element root) {
  String text(dom.Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  for (final m in root.querySelectorAll('p.msg')) {
    if (text(m).startsWith('Настройки сохранены')) m.text = 'Настройки сохранены';
  }

  // ── переключатели ──
  final form = root.querySelector('form[action="/me/settings"]');
  if (form != null) {
    final heads = form.querySelectorAll('h2').where((h) => text(h).startsWith('Уведомления')).toList();
    final telegram = heads.isNotEmpty && text(heads.first).contains('Telegram');
    for (final (i, h) in heads.indexed) {
      i == 0 ? h.text = 'Уведомления' : h.remove();
    }
    final labels = {
      'notify_brands': 'Подходящие объявления брендов',
      'notify_stats': telegram ? 'Статистика и напоминания в Telegram' : 'Статистика и напоминания',
      'push': 'Уведомления в приложении',
    };
    for (final l in form.querySelectorAll('label.agree')) {
      l.querySelector('small')?.remove();
      final short = labels[l.querySelector('input')?.attributes['name']];
      if (short != null) l.querySelector('span')?.text = short;
    }
    form.querySelectorAll('p.muted').forEach((p) => p.remove());
    form.querySelector('button[type=submit]')?.text = 'Сохранить';
  }

  // ── куда присылать: строки браузера в приложении скрыты, без Telegram раздел пустой ──
  final notify = root.querySelector('#notify');
  if (notify != null) {
    final rows = notify.querySelectorAll('.note-row').where((r) => !r.attributes.containsKey('hidden'));
    if (rows.isEmpty && notify.querySelector('.err-summary') == null) {
      notify.remove();
    } else {
      for (final p in rows.map((r) => r.querySelector('p')).nonNulls) {
        final t = text(p);
        if (t.startsWith('Подключён')) {
          p.text = t.contains('закрыли бота')
              ? 'Уведомления не доходят: откройте бота и нажмите «Старт».'
              : t.contains('выключили')
              ? 'Подключён, уведомления выключены.'
              : 'Подключён: один аккаунт с ботом, уведомления приходят.';
        } else if (t.startsWith('По желанию') || t.startsWith('Бот и сайт станут')) {
          p.text = 'Один аккаунт с ботом. Нажмите «Подключить», потом «Старт» в боте.';
        }
      }
    }
  }

  // ── вход: это устройство и так понятно, остальные — под раскрывающейся строкой ──
  final list = root.querySelector('ul.sess');
  if (list != null) {
    for (final li in list.children.toList()) {
      if (li.querySelector('form') == null) {
        li.remove();
        continue;
      }
      final small = li.querySelector('small');
      final seen = RegExp(r'активность (\d\d\.\d\d)').firstMatch(text(small))?[1];
      if (small != null) {
        if (seen != null) small.text = 'Активность $seen';
        small.parent?.insertBefore(dom.Element.tag('br'), small);
      }
      li.querySelector('button')?.text = 'Выйти';
    }
    final n = list.children.length;
    final panel = list.parent;
    if (n == 0) {
      list.remove();
    } else {
      final details = dom.Element.tag('details');
      list.replaceWith(details);
      details
        ..append(dom.Element.tag('summary')..text = 'Другие устройства: $n')
        ..append(list);
    }
    panel?.querySelector('h2')?.text = 'Вход в аккаунт';
    panel?.querySelector('form[action="/logout/all"] button')?.text = n == 0 ? 'Выйти на всех устройствах' : 'Выйти везде';
  }

  // ── удаление: срок и необратимость оставляем, подробности — по ссылке ──
  final del = root.querySelector('form[action="/me/delete"]');
  final about = del?.parent?.querySelector('p');
  final days = RegExp(r'в течение (\d+) дн').firstMatch(text(about))?[1];
  if (about != null && days != null) {
    final asked = RegExp(r'отправлен (\d\d\.\d\d)').firstMatch(text(about))?[1];
    final link = about.querySelector('a')?..text = 'Подробнее';
    about.nodes.clear();
    about.append(dom.Text(
      asked != null
          ? 'Запрос отправлен $asked. Удалим всё в течение $days дней.'
          : 'Анкеты, объявления и личные данные удалим за $days дней. Восстановить нельзя. ',
    ));
    if (link != null) about.append(link);
  }
  del?.querySelector('input[name=reason]')?.attributes['placeholder'] = 'Причина (необязательно)';

  // Заголовки разделов — мельче, экран короче.
  for (final h in root.querySelectorAll('h2')) {
    h.replaceWith(dom.Element.tag('h3')..text = text(h));
  }
}
