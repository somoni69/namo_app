import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'models.dart';

/// Разбор страниц namo.tj в данные нативных экранов.
///
/// Сайт отдаёт HTML (JSON-API для каталога и анкет пока нет), поэтому здесь
/// опора на классы из шаблонов talent-board-v2/site/templates: _macros.html
/// (карточка .print), profile.html, requests.html, _chat_rows.html,
/// dash_creator.html, dash_brand.html. Меняется шаблон — правится этот файл.
abstract final class Parse {
  static String _t(Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  static Document doc(String body) => html.parse(body);

  // ─────────────────────────── каталог ───────────────────────────

  static List<AuthorCard> cards(Node root) {
    final out = <AuthorCard>[];
    final els = root is Document
        ? root.querySelectorAll('article.print')
        : (root as Element).querySelectorAll('article.print');
    for (final a in els) {
      final link = a.querySelector('a.print-link');
      final href = link?.attributes['href'] ?? '';
      final id =
          RegExp(r'/p/(\d+)').firstMatch(href)?.group(1) ?? a.querySelector('[data-fav]')?.attributes['data-fav'];
      if (id == null) continue;
      final imgs = a.querySelectorAll('.print-crop img');
      // В .print-name за именем идёт значок «Статистика подтверждена» со скрытым текстом — берём только имя.
      final nameEl = a.querySelector('.print-name');
      final nameText = nameEl == null ? '' : _t(nameEl.children.isNotEmpty ? nameEl.children.first : nameEl);
      final lines = a.querySelectorAll('.print-line').map(_t).where((s) => s.isNotEmpty).toList();
      out.add(
        AuthorCard(
          id: id,
          name: nameText,
          line: lines.isNotEmpty ? lines.first : '',
          extra: lines.skip(1).toList(),
          terms: _t(a.querySelector('.print-price')),
          photo: imgs.isNotEmpty ? (imgs.first.attributes['src'] ?? '') : '',
          badges: a.querySelectorAll('.print-badges .badge').map(_t).toList(),
          hasVideo: a.querySelector('.tag-video') != null,
        ),
      );
    }
    return out;
  }

  static CatalogOptions catalogOptions(Document d) {
    final kinds = <SpecItem>[];
    for (final a in d.querySelectorAll('.rail-kinds a[data-kind]')) {
      final label = _t(a).replaceAll(RegExp(r'\s*\d+$'), '');
      kinds.add(SpecItem(label, a.attributes['data-kind'] ?? ''));
    }
    List<SpecItem> opts(String sel) => d
        .querySelectorAll('$sel option')
        .where((o) => (o.attributes['value'] ?? '').isNotEmpty)
        .map((o) => SpecItem(_t(o), o.attributes['value']!))
        .toList();
    final cities = opts('#f-city').map((s) => s.value).toList();
    final sorts = opts('#sort');
    return CatalogOptions(
      kinds: kinds.isEmpty ? CatalogOptions.fallback.kinds : kinds,
      cities: cities.isEmpty ? CatalogOptions.fallback.cities : cities,
      sorts: sorts.isEmpty ? CatalogOptions.fallback.sorts : sorts,
      budgets: opts('#f-budget'),
    );
  }

  // ─────────────────────────── анкета ───────────────────────────

  static AuthorProfile profile(String id, Document d) {
    final media = <MediaItem>[];
    for (final s in d.querySelectorAll('.reel .g-slide')) {
      final video = s.querySelector('video');
      if (video != null) {
        media.add(MediaItem(image: video.attributes['poster'] ?? '', video: video.attributes['src']));
        continue;
      }
      final img = s.querySelector('img');
      if (img == null) continue;
      media.add(MediaItem(image: img.attributes['src'] ?? '', full: img.attributes['data-full']));
    }

    final spec = <SpecItem>[];
    for (final row in d.querySelectorAll('dl.spec > div')) {
      final dt = _t(row.querySelector('dt'));
      final dd = _t(row.querySelector('dd'));
      if (dt.isNotEmpty && dd.isNotEmpty) spec.add(SpecItem(dt, dd));
    }

    final trust = d
        .querySelectorAll('ul.trust li')
        .map((li) => TrustItem(_t(li.querySelector('b')), _t(li.querySelector('span'))))
        .where((t) => t.title.isNotEmpty)
        .toList();

    final facts = <FactBlock>[];
    for (final h in d.querySelectorAll('.bio h2.facts-h')) {
      final box = h.parent;
      if (box == null) continue;
      final rows = box
          .querySelectorAll('.nums-list li')
          .map((li) {
            final spans = li.children;
            final label = spans.isNotEmpty ? _t(spans.first) : '';
            final value = spans.length > 1 ? _t(spans.last) : '';
            return SpecItem(label, value);
          })
          .where((s) => s.label.isNotEmpty)
          .toList();
      final clone = box.clone(true);
      clone.querySelector('h2')?.remove();
      clone.querySelector('.nums-list')?.remove();
      facts.add(FactBlock(_t(h), rows: rows, text: rows.isEmpty ? _t(clone) : ''));
    }

    final similarHead = d.querySelectorAll('.section-head h2').where((h) => _t(h).startsWith('Похож'));
    var similar = <AuthorCard>[];
    if (similarHead.isNotEmpty) {
      final section = similarHead.first.parent?.parent;
      if (section != null) similar = cards(section);
    }

    ContactAction? contact;
    final c = d.querySelector('aside.contact a.btn-red') ?? d.querySelector('[data-sticky-cta] a.btn-red');
    if (c != null) {
      // В блоке бывает и подсказка календаря «Нажмите на свободный день…» (.free): она не про цену и вход.
      final notes = d
          .querySelectorAll('aside.contact .slip-note')
          .where((e) => e.parent?.classes.contains('free') != true)
          .map(_t)
          .toList();
      final note = notes.isEmpty ? '' : notes.first;
      // С 23.12.2026 цена разговора на сайте только в нижней полосе: «Разговор — 1 контакт».
      final bar = _t(d.querySelector('[data-sticky-cta] p'));
      contact = ContactAction(
        href: c.attributes['data-go'] ?? c.attributes['href'] ?? '/chat/new/$id',
        payUrl: c.attributes['data-pay'],
        payTitle: c.attributes['data-pay-title'] ?? 'Разговор с автором',
        payDone: c.attributes['data-pay-done'] ?? '',
        amount: int.tryParse(c.attributes['data-pay-sum'] ?? '') ?? 0,
        label: _t(c),
        note: note,
        cost: RegExp(r'Новый разговор с автором — ([^.]+)\.').firstMatch(note)?.group(1)?.trim() ??
            RegExp(r'Разговор — (\d+ контакт[а-я]*)$').firstMatch(bar)?.group(1) ??
            '',
      );
    }

    final report = d.querySelector('.slip-report a')?.attributes['href'];
    final crumb = d.querySelector('a.crumb')?.attributes['href'] ?? '/catalog';
    return AuthorProfile(
      id: id,
      name: _t(d.querySelector('header.who h1')),
      sub: _t(d.querySelector('header.who .who-sub')),
      badges: d.querySelectorAll('header.who .badge').map(_t).toList(),
      media: media,
      spec: spec,
      about: _t(d.querySelector('.bio-text')),
      trust: trust,
      facts: facts,
      similar: similar,
      contact: contact,
      reportUrl: report,
      note: _t(d.querySelector('.bio .note-line')),
      kindUrl: crumb,
    );
  }

  // ─────────────────────────── объявления брендов ───────────────────────────

  static List<BrandRequest> requests(Document d) {
    final out = <BrandRequest>[];
    for (final a in d.querySelectorAll('article.call')) {
      final link = a.querySelector('h2 a');
      final href = link?.attributes['href'] ?? '';
      final id = RegExp(r'/b/(\d+)').firstMatch(href)?.group(1);
      if (id == null) continue;
      final facts = a
          .querySelectorAll('.call-foot dl > div')
          .map((r) => SpecItem(_t(r.querySelector('dt')), _t(r.querySelector('dd'))))
          .where((s) => s.label.isNotEmpty)
          .toList();
      final whoEl = a.querySelector('.call-who');
      final whoClone = whoEl?.clone(true);
      final urgentBadge = whoEl?.querySelector('.badge');
      final isUrgent = urgentBadge != null && _t(urgentBadge).toLowerCase().contains('сроч');
      whoClone?.querySelectorAll('.badge').forEach((b) => b.remove());
      final reply = a.querySelector('.call-foot a.btn');
      out.add(
        BrandRequest(
          id: id,
          brand: _t(link),
          logo: a.querySelector('.firm-logo img')?.attributes['src'],
          initials: _t(a.querySelector('.firm-logo span')),
          who: _t(whoClone),
          task: _t(a.querySelector('.call-task')),
          facts: facts,
          badges: a.querySelectorAll('.call-badges .badge').map(_t).toList(),
          replyUrl: reply?.attributes['href'] ?? '/b/$id/reply',
          meta: _t(a.querySelector('.call-what')),
          isUrgent: isUrgent,
        ),
      );
    }
    return out;
  }

  /// Дата объявления на странице бренда `/b/<id>`: в общем списке сайт её не показывает.
  static String requestDate(Document d, String id) {
    for (final a in d.querySelectorAll('article.call')) {
      if (a.querySelector('a[href="/b/$id/reply"]') == null) continue;
      return RegExp(r'\d{2}\.\d{2}\.\d{4}').firstMatch(_t(a.querySelector('.call-what')))?.group(0) ?? '';
    }
    return '';
  }

  // ─────────────────────────── уведомления ───────────────────────────

  /// /me/notifications: `ul.list > li[.is-new] > a.list-link` — значок, текст, `<time>`.
  static List<NotificationItem> notifications(Document d) {
    final out = <NotificationItem>[];
    for (final li in d.querySelectorAll('ul.list > li')) {
      final a = li.querySelector('a') ?? li;
      final timeEl = a.querySelector('time');
      final (date, clock) = _notificationDateTime(timeEl);
      final copy = a.clone(true);
      for (final x in copy.querySelectorAll('time, .sr, svg')) {
        x.remove();
      }
      final text = _t(copy);
      if (text.isEmpty) continue;
      out.add(NotificationItem(
        text: text,
        date: date,
        time: clock,
        href: a.attributes['href'] ?? '',
        isNew: li.classes.contains('is-new'),
      ));
    }
    return out;
  }

  /// Достаёт дату и время из `<time>`: в приоритете `datetime` (ISO-8601 с учётом
  /// часового пояса устройства), иначе текст («15.12.2026 14:30», «15.12.2026, 14:30»)
  /// или атрибут `title`.
  static (String, String) _notificationDateTime(Element? el) {
    if (el == null) return ('', '');
    final raw = _t(el);
    final clockRe = RegExp(r'\b(\d{1,2}:\d{2})\b');
    final dateRe = RegExp(r'\b(\d{2}\.\d{2}\.\d{4})\b');

    // 1. ISO-8601 в атрибуте datetime (например, "2026-12-15T14:30:00+05:00"):
    // при наличии часового пояса конвертируем в локальное время телефона.
    final dtAttr = (el.attributes['datetime'] ?? '').trim();
    if (dtAttr.isNotEmpty) {
      final hasTime = clockRe.hasMatch(dtAttr);
      final parsed = DateTime.tryParse(dtAttr.replaceFirst(' ', 'T'));
      if (parsed != null && hasTime) {
        final hasTz = parsed.isUtc || RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(dtAttr);
        final dt = hasTz ? parsed.toLocal() : parsed;
        final dd = dt.day.toString().padLeft(2, '0');
        final mm = dt.month.toString().padLeft(2, '0');
        final hh = dt.hour.toString().padLeft(2, '0');
        final mi = dt.minute.toString().padLeft(2, '0');
        return ('$dd.$mm.${dt.year}', '$hh:$mi');
      }
    }

    String date = raw;
    String clock = '';

    // 2. Время прямо в тексте тега <time> («15.12.2026 14:30», «15.12.2026, 14:30», «15.12.2026 в 14:30»).
    final textClock = clockRe.firstMatch(raw);
    if (textClock != null) {
      clock = _padClock(textClock.group(1)!);
      final textDate = dateRe.firstMatch(raw);
      date = textDate != null
          ? textDate.group(1)!
          : raw
              .replaceFirst(textClock.group(0)!, '')
              .replaceAll(RegExp(r'[\s,·•в]+$'), '')
              .replaceAll(RegExp(r'^[\s,·•]+'), '')
              .trim();
    }

    // 3. Запасной вариант — атрибут title="15.12.2026 14:30".
    if (clock.isEmpty) {
      final titleAttr = (el.attributes['title'] ?? '').trim();
      final m = clockRe.firstMatch(titleAttr);
      if (m != null) clock = _padClock(m.group(1)!);
    }

    return (date, clock);
  }

  static String _padClock(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return hhmm;
    return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
  }

  // ─────────────────────────── чаты ───────────────────────────

  static List<ChatRow> chatRows(Document d) {
    final out = <ChatRow>[];
    for (final a in d.querySelectorAll('a.chat-row')) {
      final id = int.tryParse(RegExp(r'/me/chats/(\d+)').firstMatch(a.attributes['href'] ?? '')?.group(1) ?? '');
      if (id == null) continue;
      final nameBox = a.querySelector('.chat-row-name');
      final count = _t(a.querySelector('.chat-count')).replaceAll(RegExp(r'\D'), '');
      out.add(
        ChatRow(
          id: id,
          name: _t(nameBox?.querySelector('b')),
          role: _t(nameBox?.querySelector('small')),
          last: _t(a.querySelector('.chat-row-last')),
          when: _t(a.querySelector('.chat-row-side time')),
          unread: int.tryParse(count) ?? 0,
          photo: a.querySelector('.face img')?.attributes['src'],
        ),
      );
    }
    return out;
  }

  static ChatHead chatHead(Document d) {
    final head = d.querySelector('header.chat-head');
    final h1 = head?.querySelector('h1');
    final who = head?.querySelector('.chat-head-who');
    // «печатает…» на сайте скрыто (hidden), пока собеседник не пишет: это не часть роли.
    final sub = who?.children
        .where((e) => e.localName != 'h1' && !e.attributes.containsKey('hidden') && !e.classes.contains('chat-typing'))
        .map(_t).where((s) => s.isNotEmpty).join(' ');
    return ChatHead(
      name: _t(h1),
      role: sub ?? '',
      photo: head?.querySelector('.face img')?.attributes['src'],
      profileUrl: h1?.querySelector('a')?.attributes['href'],
    );
  }

  // ─────────────────────────── кабинет ───────────────────────────

  static Me me(Uri url, Document d) {
    final path = url.path;
    final role = path.startsWith('/me/brand')
        ? 'brand'
        : path.startsWith('/me/creator')
        ? 'creator'
        : 'none';
    final head = d.querySelector('.dash-head');
    final st = head?.querySelector('.st');
    final stCode = (st?.classes.firstWhere((c) => c.startsWith('st-'), orElse: () => '') ?? '').replaceFirst('st-', '');
    String? profileUrl;
    for (final a in head?.querySelectorAll('a') ?? const <Element>[]) {
      final h = a.attributes['href'] ?? '';
      if (RegExp(r'^/p/\d+').hasMatch(h)) profileUrl = h;
    }
    final kpis = d.querySelectorAll('dl.kpis .kpi').map((k) {
      return Kpi(_t(k.querySelector('dt')), _t(k.querySelector('dd b')), hint: _t(k.querySelector('dd small')));
    }).toList();

    final tips = <CabinetLink>[];
    final replies = <MyReply>[];
    var tipsNote = '';
    for (final block in d.querySelectorAll('section.block')) {
      final title = _t(block.querySelector('h2'));
      if (title.startsWith('Что добавить')) {
        for (final a in block.querySelectorAll('a.list-link')) {
          final span = a.querySelector('span');
          final small = span?.querySelector('small');
          final why = _t(small);
          small?.remove();
          tips.add(CabinetLink(_t(span), a.attributes['href'] ?? '/me/creator/profile', hint: why));
        }
        final note = _t(block.querySelector('p.muted'));
        if (tips.isEmpty && !note.startsWith('Анкета заполнена')) tipsNote = note;
      } else if (title.startsWith('Мои отклики')) {
        for (final a in block.querySelectorAll('a.list-link')) {
          final span = a.querySelector('span');
          final smalls = span?.querySelectorAll('small') ?? const <Element>[];
          final st = span?.querySelector('.st');
          final code = (st?.classes.firstWhere((c) => c.startsWith('st-'), orElse: () => '') ?? '').replaceFirst(
            'st-',
            '',
          );
          final what = smalls.isNotEmpty && smalls.first.querySelector('.st') == null ? _t(smalls.first) : '';
          for (final s in smalls) {
            s.remove();
          }
          replies.add(
            MyReply(
              title: _t(span),
              what: what,
              status: _t(st),
              code: code,
              date: _t(a.querySelector('time')),
              href: a.attributes['href'] ?? '/me/creator',
            ),
          );
        }
      }
    }

    TopOffer? topOffer;
    final topBox = d.querySelector('.todo-top');
    final topForms = d.querySelectorAll('form[action="/me/creator/top"]');
    final topActions = <ContactAction>[
      for (final topForm in topForms)
        ContactAction(
          href: topForm.attributes['data-pay-next'] ?? '/me/creator',
          payUrl: topForm.attributes['data-pay'],
          payTitle: topForm.attributes['data-pay-title'] ?? 'ТОП анкеты',
          payDone: topForm.attributes['data-pay-done'] ?? '',
          amount: int.tryParse(topForm.attributes['data-pay-sum'] ?? '') ?? 0,
          label: _t(topForm.querySelector('button')),
          note: _t(topBox?.querySelector('small') ?? topForm.parent?.querySelector('small')),
          title: _t(topBox?.querySelector('b') ?? topForm.parent?.querySelector('b')),
          form: {
            for (final i in topForm.querySelectorAll('input[type=hidden]'))
              if ((i.attributes['name'] ?? '').isNotEmpty) i.attributes['name']!: i.attributes['value'] ?? '',
          },
        ),
    ];
    if (topBox != null || topActions.isNotEmpty) {
      topOffer = TopOffer(
        title: _t(topBox?.querySelector('b') ?? topForms.firstOrNull?.parent?.querySelector('b')),
        notes: [
          for (final s in topBox?.querySelectorAll('small') ?? const <Element>[])
            if (_t(s).isNotEmpty) _t(s),
        ],
        actions: topActions,
      );
    }

    CabinetLink? payProfile;
    int? contactsLeft;
    for (final todo in d.querySelectorAll('.todos .todo')) {
      final link = todo.querySelector('a[href="/me/creator/profile"]');
      if (link != null && payProfile == null) {
        payProfile = CabinetLink(
          _t(todo.querySelector('b')),
          link.attributes['href'] ?? '/me/creator/profile',
          hint: _t(todo.querySelector('small')),
          actionLabel: _t(link),
        );
      }
      final bText = _t(todo.querySelector('b'));
      final m = RegExp(r'Контактов на счёте:\s*(\d+)').firstMatch(bText);
      if (m != null) contactsLeft = int.tryParse(m.group(1)!);
    }

    final headText = head?.querySelector('.dash-head-who p');
    return Me(
      role: role,
      name: _t(head?.querySelector('h1')),
      status: st != null ? _t(st) : _t(headText),
      statusCode: stCode,
      photo: head?.querySelector('.face img')?.attributes['src'],
      profileUrl: profileUrl,
      kpis: kpis,
      tips: tips,
      replies: replies,
      payTop: topActions.firstOrNull,
      topOffer: topOffer,
      payProfile: payProfile,
      contactsLeft: contactsLeft,
      hasProfile: profileUrl != null || (role == 'creator' && d.querySelector('.empty a[href="/add"]') == null),
      tipsNote: tipsNote,
      createHint: d.querySelector('.empty a[href="/add"]') == null ? '' : _t(d.querySelector('.empty > p')),
      botTwin: d.querySelector('.push-hint a[href="/me/telegram"]') != null,
      phoneAsk: d
              .querySelectorAll('.push-hint')
              .where((x) => x.querySelector('form[action="/me/phone"]') != null)
              .map((x) => _t(x.querySelector('p')))
              .firstOrNull ??
          '',
    );
  }

  // ─────────────────────────── сравнение ───────────────────────────

  /// `/compare?ids=...`: таблица `.cmp` с фото в шапке, строками параметров,
  /// ценами/соцсетями в `<div>`, проверками `.yes`/`.no` и кнопками «Связаться».
  static CompareData compare(Document d, {String ids = ''}) {
    final table = d.querySelector('table.cmp');
    if (table == null) {
      return CompareData(ids: ids, authors: const [], rows: const []);
    }

    final authors = <CompareAuthor>[];
    for (final th in table.querySelectorAll('thead th')) {
      final link = th.querySelector('a.cmp-face') ?? th.querySelector('a');
      final href = link?.attributes['href'] ?? '';
      final id = RegExp(r'/p/(\d+)').firstMatch(href)?.group(1) ?? '';
      final nameEl = link?.querySelector('b') ?? th.querySelector('b');
      final name = _t(nameEl).isNotEmpty ? _t(nameEl) : _t(th);
      final init = _t(th.querySelector('.ph'));
      final img = th.querySelector('img')?.attributes['src'] ?? '';
      authors.add(CompareAuthor(
        id: id,
        name: name,
        initials: init,
        photo: img,
        href: href.isNotEmpty ? href : (id.isNotEmpty ? '/p/$id' : ''),
      ));
    }

    final rows = <CompareRow>[];
    final priceRe = RegExp(
      r'^(.+?)\s*[:\-–—]\s*(\d[\d\s]*(?:[.,]\d+)?(?:\s*(?:сомони|смн|с\.|\$|₽|%|тыс\.?|млн\.?))?)$',
      caseSensitive: false,
    );

    for (final tr in table.querySelectorAll('tbody tr')) {
      final th = tr.querySelector('th');
      final tds = tr.querySelectorAll('td');
      if (tds.isEmpty) continue;

      // Последняя строка таблицы — кнопки «Связаться» (переносим их в authors[i].contact).
      final hasContact = tds.any((td) => td.querySelector('a[href^="/chat/new/"]') != null);
      if (hasContact) {
        for (var i = 0; i < tds.length && i < authors.length; i++) {
          final a = tds[i].querySelector('a');
          if (a == null) continue;
          final href = a.attributes['href'] ?? '';
          if (href.isEmpty) continue;
          authors[i] = authors[i].copyWith(
            contact: ContactAction(
              href: a.attributes['data-go'] ?? href,
              payUrl: a.attributes['data-pay'],
              payToken: a.attributes['data-pay-token'],
              payTitle: a.attributes['data-pay-title'] ?? 'Разговор с автором',
              payDone: a.attributes['data-pay-done'] ?? '',
              amount: int.tryParse(a.attributes['data-pay-sum'] ?? '') ?? 0,
              label: _t(a).isEmpty ? 'Связаться' : _t(a),
            ),
          );
        }
        continue;
      }

      final label = _t(th);
      final cells = <CompareCell>[];
      for (final td in tds) {
        final best = td.classes.contains('best') ? _t(td.querySelector('small')) : '';
        final divs = td.children.where((c) => c.localName == 'div').toList();

        if (divs.isNotEmpty && divs.any((x) => x.classes.contains('yes') || x.classes.contains('no'))) {
          final checks = <CompareCheck>[];
          for (final div in divs) {
            final copy = div.clone(true);
            for (final s in copy.querySelectorAll('svg, .sr')) {
              s.remove();
            }
            final txt = _t(copy);
            if (txt.isEmpty) continue;
            checks.add(CompareCheck(text: txt, ok: div.classes.contains('yes')));
          }
          cells.add(CompareCell(checks: checks, bestLabel: best));
          continue;
        }

        if (divs.isNotEmpty) {
          final pairs = <SpecItem>[];
          for (final div in divs) {
            final copy = div.clone(true);
            copy.querySelector('small')?.remove();
            final b = copy.querySelector('b');
            if (b != null) {
              final val = _t(b);
              b.remove();
              final key = _t(copy).replaceFirst(RegExp(r'[\s:\-–—]+$'), '').trim();
              if (key.isNotEmpty) {
                pairs.add(SpecItem(key, val));
                continue;
              }
              final m = priceRe.firstMatch(val);
              if (m != null) {
                pairs.add(SpecItem(m.group(1)!.trim(), m.group(2)!.trim()));
                continue;
              }
              if (val.isNotEmpty) pairs.add(SpecItem('', val));
              continue;
            }
            final raw = _t(copy);
            if (raw.isEmpty) continue;
            final m = priceRe.firstMatch(raw);
            if (m != null) {
              pairs.add(SpecItem(m.group(1)!.trim(), m.group(2)!.trim()));
            } else {
              pairs.add(SpecItem('', raw));
            }
          }
          cells.add(CompareCell(pairs: pairs, bestLabel: best));
          continue;
        }

        final copy = td.clone(true);
        copy.querySelector('small')?.remove();
        cells.add(CompareCell(text: _t(copy), bestLabel: best));
      }

      if (label.isNotEmpty || cells.any((c) => !c.isEmpty)) {
        rows.add(CompareRow(label: label, cells: cells));
      }
    }

    final resolvedIds = ids.isNotEmpty ? ids : authors.map((a) => a.id).where((s) => s.isNotEmpty).join(',');
    return CompareData(ids: resolvedIds, authors: authors, rows: rows);
  }

  /// Подпись к ошибке формы со страницы (`.err`, `.msg-err`).
  static String formError(Document d) {
    for (final sel in ['.err:not([hidden])', '.msg-err', '.form-err', 'p.err']) {
      final t = _t(d.querySelector(sel));
      if (t.isNotEmpty) return t;
    }
    return '';
  }
}
