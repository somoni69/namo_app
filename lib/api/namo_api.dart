import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../push/push_service.dart';
import 'models.dart';
import 'parsers.dart';
import 'site_form.dart';
import 'site_http.dart';

/// Запросы нативных экранов к сайту NAMO.
abstract final class NamoApi {
  static SiteHttp get _http => SiteHttp.instance;

  static CatalogOptions? _options;

  // ─────────────── каталог ───────────────

  /// Одна страница каталога (24 анкеты) — так же, как «Показать ещё» на сайте.
  static Future<CatalogPage> catalog(CatalogFilter f, {int page = 1}) async {
    final res = await _http.get('/catalog', query: {...f.toQuery(), 'partial': '1', 'page': '$page'});
    if (!res.ok) throw SiteException('Каталог не загрузился (${res.status}).');
    final items = await compute(_parseCards, res.body);
    final total = int.tryParse(res.headers['x-total'] ?? '') ?? items.length;
    final more = res.headers['x-more'] == '1';
    return CatalogPage(items, total, more);
  }

  static Future<CatalogOptions>? _optionsLoad;

  /// Списки фильтров. Параллельные вызовы ждут один и тот же запрос.
  static Future<CatalogOptions> catalogOptions() {
    if (_options != null) return Future.value(_options);
    return _optionsLoad ??= _loadOptions().whenComplete(() => _optionsLoad = null);
  }

  static Future<CatalogOptions> _loadOptions() async {
    try {
      final res = await _http.get('/catalog');
      if (res.ok) _options = await compute(_parseOptions, res.body);
    } catch (_) {}
    return _options ?? CatalogOptions.fallback;
  }

  /// Недавно открытые анкеты: лента грузит анкету заранее, пока карточка на экране, —
  /// «Анкета» открывается сразу целиком, без заготовки и прыжка вёрстки.
  static final _profiles = <String, ({DateTime at, Future<AuthorProfile> data, AuthorProfile? done})>{};
  static const _profileTtl = Duration(minutes: 3);

  static String _profileKey(String id) => '$id|${Session.instance.loggedIn}';

  /// Готовая анкета из памяти (если уже загружена и не устарела).
  static AuthorProfile? cachedProfile(String id) {
    final e = _profiles[_profileKey(id)];
    if (e == null || DateTime.now().difference(e.at) > _profileTtl) return null;
    return e.done;
  }

  /// Загрузить анкету заранее; ошибки молча пропускаем.
  static void prefetchProfile(String id) => unawaited(profile(id).then((_) {}, onError: (_) {}));

  static Future<AuthorProfile> profile(String id, {bool fresh = false}) {
    final key = _profileKey(id);
    final e = _profiles[key];
    if (!fresh && e != null && DateTime.now().difference(e.at) <= _profileTtl) return e.data;
    if (_profiles.length > 40) _profiles.remove(_profiles.keys.first);
    final at = DateTime.now();
    final f = _loadProfile(id);
    _profiles[key] = (at: at, data: f, done: null);
    f.then(
      (p) {
        if (identical(_profiles[key]?.data, f)) _profiles[key] = (at: at, data: f, done: p);
      },
      onError: (_) {
        if (identical(_profiles[key]?.data, f)) _profiles.remove(key);
      },
    );
    return f;
  }

  static Future<AuthorProfile> _loadProfile(String id) async {
    final res = await _http.get('/p/$id');
    if (res.status == 404) throw SiteException('Анкета снята с публикации.');
    if (!res.ok) throw SiteException('Анкета не загрузилась (${res.status}).');
    if (res.body.contains('wrap lost')) {
      final doc = Parse.doc(res.body);
      final closedH1 = doc.querySelector('section.lost .empty h1');
      if (closedH1 != null) {
        final p = (doc.querySelector('section.lost .empty p')?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
        final btn = doc.querySelector('section.lost .empty a.btn-red');
        throw ProfileClosedException(
          title: closedH1.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
          text: p,
          actionLabel: (btn?.text ?? '').trim().isNotEmpty ? btn!.text.trim() : 'Весь каталог',
          actionHref: btn?.attributes['href'] ?? '/catalog',
        );
      }
    }
    final realId = RegExp(r'/p/(\d+)').firstMatch(res.url.path)?.group(1) ?? id;
    return compute(_parseProfile, (id: realId, body: res.body));
  }

  // ─────────────── уведомления ───────────────

  static Future<List<NotificationItem>> notifications() async {
    final res = await _http.get('/me/notifications');
    if (res.status == 401 || res.url.path.startsWith('/login')) throw NeedLogin();
    if (!res.ok) throw SiteException('Уведомления не загрузились (${res.status}).');
    return Parse.notifications(Parse.doc(res.body));
  }

  // ─────────────── объявления ───────────────

  static Future<List<BrandRequest>> requests() async {
    final res = await _http.get('/requests');
    if (!res.ok) throw SiteException('Объявления не загрузились (${res.status}).');
    return Parse.requests(Parse.doc(res.body));
  }

  static final _requestDates = <String, Future<String>>{};

  /// Когда опубликовано объявление («18.12.2026»). Пусто — сайт не сказал или нет связи.
  static Future<String> requestDate(String id) => _requestDates[id] ??= _loadRequestDate(id);

  static Future<String> _loadRequestDate(String id) async {
    try {
      final res = await _http.get('/b/$id');
      if (res.ok) return Parse.requestDate(Parse.doc(res.body), id);
    } catch (_) {
      // нет связи — карточка останется без даты, в следующий раз спросим снова
    }
    _requestDates.remove(id);
    return '';
  }

  // ─────────────── вход ───────────────

  /// Вход проверяющего может поднимать демо-мир на сервере: обычно 5–15 секунд, под нагрузкой дольше.
  static const _enterTimeout = Duration(seconds: 90);

  /// Вход или регистрация по номеру и паролю (`/account/enter`, как окно оплаты на сайте).
  /// Возвращает null при успехе или поле и причину. twin — на сайте номера нет, но с ним есть анкета в боте:
  /// сначала предлагаем войти через Telegram. asNew — человек ответил, что анкета не его: создаём новый аккаунт.
  /// sms — номер новый: сайт отправил код, аккаунт появится после smsCode().
  static Future<({String field, String why, bool twin, ({String phone, int wait})? sms})?> enter(String phone, String password, {bool asNew = false}) async {
    final res = await _http.post('/account/enter', {
      'phone_cc': 'tj',
      'phone': phone,
      'password': password,
      'next': '/me',
      if (asNew) 'new': phone,
    }, timeout: _enterTimeout);
    final j = res.json;
    if (j['ok'] == true) {
      await Session.instance.refresh();
      unawaited(PushService.instance.syncWithSession());
      return null;
    }
    return (
      field: '${j['field'] ?? 'password'}',
      why: '${j['why'] ?? 'Не получилось. Попробуйте ещё раз.'}',
      twin: j['twin'] == true,
      sms: j['code'] == true ? (phone: '${j['phone'] ?? ''}', wait: (j['wait'] as num?)?.toInt() ?? 60) : null,
    );
  }

  /// Сайт ждёт ответа сервиса SMS: иногда дольше обычного.
  static const smsTimeout = Duration(seconds: 60);

  /// Код из SMS для нового аккаунта. ok — аккаунт создан, вошли; lost — запрос кода пропал, начинать с номера.
  static Future<({bool ok, bool lost, String why})> smsCode(String code) async {
    final j = (await _http.post('/account/code', {'code': code}, timeout: smsTimeout)).json;
    final ok = j['ok'] == true;
    if (ok) {
      await Session.instance.refresh();
      unawaited(PushService.instance.syncWithSession());
    }
    return (ok: ok, lost: j['lost'] == true, why: '${j['why'] ?? 'Не получилось. Попробуйте ещё раз.'}');
  }

  /// Отправить код ещё раз. wait — через сколько секунд можно снова.
  static Future<({bool ok, bool lost, String why, int wait})> smsAgain() async {
    final j = (await _http.post('/account/code/again', const {}, timeout: smsTimeout)).json;
    return (
      ok: j['ok'] == true,
      lost: j['lost'] == true,
      why: '${j['why'] ?? 'Не получилось. Попробуйте ещё раз.'}',
      wait: (j['wait'] as num?)?.toInt() ?? 0,
    );
  }

  /// Вход через Telegram: ключ, код для бота и ссылка на бота (cookie браузера входа сохраняется в CookieStore).
  static Future<TelegramLogin> telegramLogin() async {
    final res = await _http.get('/login', query: {'via': 'telegram', 'next': '/me'});
    if (res.url.path.startsWith('/me')) {
      await Session.instance.refresh();
      throw SiteException('Вы уже вошли.');
    }
    final d = Parse.doc(res.body);
    final token = d.querySelector('[data-login]')?.attributes['data-login'] ?? '';
    final code = (d.querySelector('.login-code')?.text ?? '').trim();
    final link = d.querySelector('a[data-tg-open]')?.attributes['href'] ?? '';
    if (token.isEmpty || code.isEmpty) throw SiteException('Вход через Telegram сейчас недоступен. Попробуйте позже.');
    return TelegramLogin(token, code, link);
  }

  /// true — вошли, false — ещё ждём, null — код устарел.
  static Future<bool?> telegramCheck(String token) async {
    try {
      final res = await _http.get('/login/check/$token', json: true);
      final j = res.json;
      if (j['ok'] == true) {
        await Session.instance.refresh();
        unawaited(PushService.instance.syncWithSession());
        return true;
      }
      return j['expired'] == true ? null : false;
    } catch (_) {
      return false;
    }
  }

  /// Вход проверяющих App Store и Google Play по коду из заметок для проверки.
  static Future<bool> reviewLogin(String code) async {
    final res = await _http.postFields('/login/review', [MapEntry('code', code)], timeout: _enterTimeout);
    if (res.status == 404) throw SiteException('Вход для проверки сейчас выключен.');
    final ok = res.url.path.startsWith('/me');
    if (ok) {
      await Session.instance.refresh();
      unawaited(PushService.instance.syncWithSession());
    }
    return ok;
  }

  static Future<void> logout() async {
    try {
      await _http.post('/logout', const {}, json: false);
    } catch (_) {}
    await Session.instance.refresh();
    unawaited(PushService.instance.syncWithSession());
  }

  // ─────────────── кабинет ───────────────

  /// Кабинет: null — не вошли.
  static Future<Me?> me() async {
    if (!await _http.hasSession()) return null;
    final res = await _http.get('/me');
    final p = res.url.path;
    if (p.startsWith('/login') || res.status == 401) return null;
    if (!res.ok) throw SiteException('Кабинет не загрузился (${res.status}).');
    return Parse.me(res.url, Parse.doc(res.body));
  }

  // ─────────────── счётчики (чаты и уведомления раздельно) ───────────────

  /// Лёгкий JSON `/me/news`: непрочитанные сообщения чатов (`chats`) и уведомления (`notes`)
  /// раздельно, без двойного счёта — как на сайте.
  static Future<({int chats, int notes})?> news() async {
    try {
      final res = await _http.get('/me/news', json: true);
      if (res.status == 401 || !res.ok) return null;
      final j = res.json;
      if (j['ok'] != true) return null;
      return (
        chats: (j['chats'] as num?)?.toInt() ?? 0,
        notes: (j['notes'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  // ─────────────── чаты ───────────────

  static Future<List<ChatRow>> chats() async {
    final res = await _http.get('/me/chats/rows');
    if (res.status == 401) throw NeedLogin();
    if (!res.ok) throw SiteException('Чаты не загрузились (${res.status}).');
    return Parse.chatRows(Parse.doc('<div>${res.body}</div>'));
  }

  static Future<ChatHead> chatHead(int cid) async {
    final res = await _http.get('/me/chats/$cid');
    if (res.url.path.startsWith('/login') || res.status == 401) throw NeedLogin();
    if (!res.ok) throw SiteException('Чат не открылся (${res.status}).');
    return Parse.chatHead(Parse.doc(res.body));
  }

  static Future<ChatFeed> chatFeed(int cid, {int after = 0}) async {
    final res = await _http.get('/me/chats/$cid/feed', query: {'after': '$after'}, json: true);
    if (res.status == 401) throw NeedLogin();
    final j = res.json;
    if (j['ok'] != true) throw SiteException('Чат не загрузился.');
    final msgs = (j['msgs'] as List? ?? const []).whereType<Map<String, dynamic>>().map(ChatMessage.fromJson).toList();
    final typing = (j['typing'] as List? ?? const []).contains(cid);
    final deal = DealState.from(j['deal']);
    return ChatFeed(
      messages: msgs,
      status: '${j['status'] ?? 'open'}',
      read: (j['read'] as num?)?.toInt() ?? 0,
      deal: deal.code,
      dealDay: deal.day,
      needPay: j['need_pay'] == true,
      peerTyping: typing,
    );
  }

  /// Отправить сообщение. Возвращает (ok, причина отказа, нужна оплата).
  static Future<({bool ok, String why, bool needPay, int masked})> send(int cid, String text) async {
    final res = await _http.post('/me/chats/$cid/send', {'text': text});
    final j = res.json;
    return (
      ok: j['ok'] == true,
      why: '${j['why'] ?? ''}',
      needPay: j['need_pay'] == true,
      masked: (j['masked'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<void> typing(int cid) async {
    try {
      await _http.post('/me/chats/$cid/typing', const {});
    } catch (_) {}
  }

  /// «Договорились» / «Не договорились» / «Съёмка прошла».
  static Future<String?> deal(int cid, String act, {int? score, String text = ''}) async {
    final res = await _http.post('/me/chats/$cid/deal', {
      'act': act,
      if (score != null) 'score': '$score',
      if (text.isNotEmpty) 'text': text,
    }, json: false);
    if (res.url.path == '/me/chats/$cid' && res.ok) {
      final err = Parse.formError(Parse.doc(res.body));
      return err.isEmpty ? null : err;
    }
    return res.ok ? null : 'Не получилось. Попробуйте ещё раз.';
  }

  /// «Предложить дату» (act=propose&day=…): ответ сайта — новая сделка или причина отказа.
  static Future<({bool ok, String why, DealState deal})> proposeDay(int cid, String day) async {
    final res = await _http.post('/me/chats/$cid/deal', {'act': 'propose', 'day': day});
    if (res.status == 401) throw NeedLogin();
    final j = res.json;
    return (
      ok: j['ok'] == true,
      why: '${j['why'] ?? (res.ok ? '' : 'Не получилось. Попробуйте ещё раз.')}',
      deal: DealState.from(j['deal']),
    );
  }

  // ─────────────── рекламные баннеры ───────────────

  /// Баннеры над каталогом из CRM. Пусто или нет связи — приложение показывает свою заглушку.
  static Future<List<Promo>> promos({String place = 'catalog'}) async {
    try {
      final res = await _http.get('/api/promos', query: {'place': place}, json: true);
      final j = res.json;
      if (j['ok'] != true) return const [];
      return [
        for (final x in (j['items'] as List? ?? const []).whereType<Map<String, dynamic>>()) ?Promo.fromJson(x),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Сайт считает просмотры: этот баннер был на экране (повторы за 6 часов сайт не считает).
  static Future<void> promoSeen(List<int> ids) async {
    try {
      await _http.post('/api/promos/seen', {'ids': ids.join(',')});
    } catch (_) {}
  }

  /// Нажатие: переход через `/go/promo/<id>` (сайт засчитывает клик) — возвращает, куда он ведёт.
  static Future<String> promoGo(String href) async {
    try {
      final res = await _http.get(href);
      return res.url.toString();
    } catch (_) {
      return href;
    }
  }

  // ─────────────── календарь занятости ───────────────

  static DateTime _date(Object? s, DateTime fallback) => DateTime.tryParse('${s ?? ''}') ?? fallback;

  /// Когда автор занят (/p/<анкета>/days.json). null — анкеты нет или календарь не открылся.
  static Future<AuthorDays?> authorDays(String subId) async {
    try {
      final res = await _http.get('/p/$subId/days.json', json: true);
      if (!res.ok) return null;
      final j = res.json;
      final today = DateTime.now();
      return AuthorDays(
        from: _date(j['from'], today),
        to: _date(j['to'], today.add(const Duration(days: 60))),
        busy: {for (final d in (j['busy'] as List? ?? const [])) '$d'},
        off: j['off'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  static MyCalendar _myCal(Map<String, dynamic> j) {
    final today = DateTime.now();
    return MyCalendar(
      from: _date(j['from'], today),
      to: _date(j['to'], today.add(const Duration(days: 60))),
      self: {for (final d in (j['self'] as List? ?? const [])) '$d'},
      deal: {for (final d in (j['deal'] as List? ?? const [])) '$d'},
    );
  }

  /// Свой календарь автора (/me/creator/calendar.json).
  static Future<MyCalendar> myCalendar() async {
    final res = await _http.get('/me/creator/calendar.json', json: true);
    if (res.status == 401) throw NeedLogin();
    final j = res.json;
    if (j['ok'] != true) throw SiteException('${j['why'] ?? 'Календарь не открылся.'}');
    return _myCal(j);
  }

  /// Отметить день занятым или свободным. Отказ — SiteException с причиной сайта.
  static Future<MyCalendar> setBusy(String day, bool busy) async {
    final res = await _http.post('/me/creator/calendar', {'day': day, 'busy': busy ? '1' : '0'});
    if (res.status == 401) throw NeedLogin();
    final j = res.json;
    if (j['ok'] != true) throw SiteException('${j['why'] ?? 'Не получилось. Попробуйте ещё раз.'}');
    return _myCal(j);
  }

  /// Фото в чат. Возвращает причину отказа или null.
  static Future<String?> chatPhoto(int cid, List<int> bytes, String name, {String text = ''}) async {
    final res = await _http.multipart(
      '/me/chats/$cid/photo',
      [if (text.isNotEmpty) MapEntry('text', text)],
      [(field: 'photo', name: name.isEmpty ? 'photo.jpg' : name, bytes: bytes, type: 'image/jpeg')],
      json: true,
    );
    final j = res.json;
    if (j['ok'] == true) return null;
    return '${j['why'] ?? 'Фото не отправилось.'}';
  }

  static Future<String?> chatClose(int cid) async {
    final res = await _http.post('/me/chats/$cid/close', const {}, json: false);
    if (!res.ok) return 'Не получилось завершить разговор.';
    final err = Parse.formError(Parse.doc(res.body));
    return err.isEmpty ? null : err;
  }

  /// «Продолжить в Telegram»: бот присылает переписку к себе. Возвращает ссылку на бота.
  static Future<String> chatTelegram(int cid) async {
    final res = await _http.post('/me/chats/$cid/telegram', const {});
    final j = res.json;
    if (j['ok'] == true && j['go'] is String) return j['go'] as String;
    throw SiteException('${j['why'] ?? 'Не получилось. Попробуйте через минуту.'}');
  }

  // ─────────────── избранное ───────────────

  /// Избранное бренда на сайте. У остальных — только в телефоне.
  static Future<void> favToggle(String id, bool on) async {
    await _http.post('/me/fav', {'op': on ? 'add' : 'remove', 'sub_id': id});
  }

  static Future<Set<String>> favIds() async {
    final res = await _http.get('/me/fav.json', json: true);
    final ids = res.json['ids'];
    return ids is List ? ids.map((e) => '$e').toSet() : <String>{};
  }

  // ─────────────── сравнение авторов ───────────────

  static Future<CompareData> compare(String ids) async {
    final res = await _http.get('/compare', query: {if (ids.isNotEmpty) 'ids': ids});
    if (res.url.path.startsWith('/login') || res.status == 401) throw NeedLogin();
    if (!res.ok) throw SiteException('Сравнение не загрузилось (${res.status}).');
    return Parse.compare(Parse.doc(res.body), ids: ids);
  }

  static Future<List<AuthorCard>> compareCards(String ids) async {
    final res = await _http.get('/compare', query: {if (ids.isNotEmpty) 'ids': ids, 'view': 'cards'});
    if (res.url.path.startsWith('/login') || res.status == 401) throw NeedLogin();
    if (!res.ok) throw SiteException('Карточки не загрузились (${res.status}).');
    return Parse.cards(Parse.doc(res.body));
  }

  // ─────────────── моя анкета ───────────────

  /// [query] — с чем сайт прислал на эту страницу: `wish=1` («отклик уйдёт сам»), `noedit=1` (почему анкету нельзя изменить).
  static Future<MyProfileState> myProfile({Map<String, String> query = const {}}) async {
    final res = await _http.get('/me/creator/profile', query: query);
    if (res.url.path.startsWith('/login') || res.status == 401) throw NeedLogin();
    if (!res.ok) throw SiteException('Анкета не загрузилась (${res.status}).');
    return MyProfileState.parse(Parse.doc(res.body));
  }

  /// Удалить анкету, которая ждёт оплаты (POST /me/creator/profile/drop).
  static Future<MyProfileState> dropUnpaidProfile(String id, {String action = '/me/creator/profile/drop'}) async {
    final res = await _http.postFields(action, [MapEntry('id', id)]);
    if (res.url.path.startsWith('/login') || res.status == 401) throw NeedLogin();
    if (res.status == 403) throw SiteException('Сайт не принял действие. Обновите экран и попробуйте ещё раз.');
    if (!res.ok) throw SiteException('Не получилось удалить анкету (${res.status}).');
    return MyProfileState.parse(Parse.doc(res.body));
  }

  /// Форма правки анкеты. null — сайт её сейчас не даёт (вернётся адрес страницы, которую он показал).
  /// [reply] — объявление, с которого пришли исправить анкету: сайт запоминает его на странице формы, и отклик уходит сам.
  static Future<({SiteForm? form, Uri page})> profileForm(String editUrl, {String? reply}) async {
    final ad = int.tryParse(reply ?? '');
    final res = await _http.get(editUrl, query: {if (ad != null) 'reply': '$ad'});
    if (res.url.path.startsWith('/login')) throw NeedLogin();
    return (form: SiteForm.parse(Parse.doc(res.body)), page: res.url);
  }

  /// Загрузить фото или видео к форме. Возвращает имя файла для поля `staged`.
  static Future<String> uploadMedia(String stage, String fileName, List<int> bytes, {bool video = false}) async {
    final res = await _http.upload(
      '/add/upload?stage=${Uri.encodeQueryComponent(stage)}',
      field: 'file',
      fileName: fileName,
      bytes: bytes,
      contentType: video ? 'video/mp4' : 'image/jpeg',
    );
    final j = res.json;
    final id = j['id'];
    if (res.ok && id is String && id.isNotEmpty) return id;
    throw SiteException('${j['error'] ?? 'Файл не загрузился. Попробуйте другой.'}');
  }

  /// «Сохранить»: форма уходит на сайт, затем черновик отправляется модератору.
  /// Ошибки в ответах — новая форма с отметками у полей.
  static Future<({SiteForm? errors, String? sent})> saveProfile(SiteForm form, List<String> staged) async {
    final res = await _http.postFields(form.action, form.body(staged));
    final done = RegExp(r'^/add/done/([A-Za-z0-9_-]{10,40})').firstMatch(res.url.path);
    if (done == null) {
      final again = SiteForm.parse(Parse.doc(res.body));
      if (again != null) return (errors: again, sent: null);
      final why = Parse.formError(Parse.doc(res.body));
      throw SiteException(why.isNotEmpty ? why : 'Сайт не принял анкету (${res.status}). Попробуйте ещё раз.');
    }
    final token = done.group(1)!;
    final sent = await _http.postFields('/add/send/$token', const []);
    if (!sent.ok) throw SiteException('Анкета сохранена, но не отправилась на проверку. Попробуйте ещё раз.');
    return (errors: null, sent: token);
  }

  /// «Принимаю предложения»: анкета видна в каталоге (настройка «Скрыть анкету из каталога» выключена).
  static Future<bool> profileVisible() async {
    final res = await _http.get('/me/settings');
    final f = Parse.doc(res.body).querySelector('form[action="/me/settings"]');
    return f?.querySelector('input[name=visibility]')?.attributes.containsKey('checked') != true;
  }

  static Future<void> setProfileVisible(bool visible) async {
    final res = await _http.get('/me/settings');
    final f = Parse.doc(res.body).querySelector('form[action="/me/settings"]');
    if (f == null) throw SiteException('Настройки не загрузились.');
    // Форма настроек сохраняет все флажки сразу: передаём остальные как есть.
    final fields = <MapEntry<String, String>>[];
    for (final i in f.querySelectorAll('input[name]')) {
      final name = i.attributes['name']!;
      final type = i.attributes['type'] ?? 'text';
      final v = i.attributes['value'] ?? '';
      if (name == 'visibility') {
        if (!visible) fields.add(MapEntry(name, v.isEmpty ? 'hidden' : v));
      } else if (type == 'checkbox' || type == 'radio') {
        if (i.attributes.containsKey('checked')) fields.add(MapEntry(name, v.isEmpty ? 'on' : v));
      } else {
        fields.add(MapEntry(name, v));
      }
    }
    final r = await _http.postFields('/me/settings', fields);
    if (!r.ok) throw SiteException('Не получилось сохранить (${r.status}).');
  }

  // ─────────────── оплата ───────────────

  /// Начать оплату, как кнопка с data-pay на сайте: ответ login | why/go | go | token.
  static Future<Map<String, dynamic>> payStart(String url, {Map<String, String> form = const {}}) async {
    final res = await _http.post(url, form);
    if (res.status == 403) throw SiteException('Сайт не принял запрос. Обновите приложение.');
    return res.json;
  }

  /// Демо-мир: SmartPay нет, сайт засчитывает оплату сам, когда открывают ссылку. Открываем её здесь, а не в браузере:
  /// у браузера нет cookie демо-мира, и он попал бы на настоящий сайт, где такой оплаты нет.
  static Future<String> payDemo(String token) async {
    await _http.get('/pay/$token');
    return payState(token);
  }

  static Future<String> payState(String token) async {
    final res = await _http.get('/pay/state/$token', json: true);
    return '${res.json['status'] ?? 'wait'}';
  }
}

// Разбор тяжёлых страниц — в отдельном изоляте: лента догружается во время листания,
// и разбор HTML в главном потоке съедал бы кадры.
List<AuthorCard> _parseCards(String body) => Parse.cards(Parse.doc(body));
CatalogOptions _parseOptions(String body) => Parse.catalogOptions(Parse.doc(body));
AuthorProfile _parseProfile(({String id, String body}) a) => Parse.profile(a.id, Parse.doc(a.body));

class NeedLogin implements Exception {}

/// Срок анкеты автора закончился: сайт вернул страницу `profile_closed.html`.
class ProfileClosedException implements Exception {
  const ProfileClosedException({
    required this.title,
    required this.text,
    required this.actionLabel,
    required this.actionHref,
  });

  final String title;
  final String text;
  final String actionLabel;
  final String actionHref;
}

class TelegramLogin {
  TelegramLogin(this.token, this.code, this.link);
  final String token;
  final String code;
  final String link;
}

/// Кто вошёл, сколько непрочитанных, что в избранном.
class Session extends ChangeNotifier {
  Session._();
  static final Session instance = Session._();

  Me? me;
  bool loaded = false;

  /// Непрочитанные сообщения в чатах (только чаты, без уведомлений).
  int unread = 0;

  /// Непрочитанные уведомления кабинета (только уведомления, без сообщений чатов).
  int unreadNotes = 0;
  final Set<String> favs = {};
  Timer? _poll;
  bool _started = false;
  bool _active = true;
  final _ready = Completer<void>();

  bool get loggedIn => me != null;

  /// Проверяющий Apple или Google в демо-мире сайта.
  bool demo = false;

  /// Меняется при входе в демо-мир и выходе из него: авторы там другие, лента и поиск загружаются заново.
  int world = 0;

  /// Первая проверка входа закончилась (или связи нет): уже известно, вошёл ли человек.
  Future<void> get ready => _ready.future;

  /// Приложение на экране — счётчики обновляются раз в 45 с; свёрнуто — сеть и батарею не тратим.
  void setActive(bool on) {
    _active = on;
    _syncPoll();
  }

  void _syncPoll() {
    if (_started && _active) {
      _poll ??= Timer.periodic(const Duration(seconds: 45), (_) => refreshUnread());
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    favs.addAll(prefs.getStringList('favs') ?? const []);
    await refresh();
    // Каждый запуск: токен уведомлений — к текущему входу на сайте (вход мог смениться,
    // Firebase мог выдать новый токен, пока приложение было закрыто).
    unawaited(PushService.instance.syncWithSession());
    _started = true;
    _syncPoll();
  }

  Future<void> refresh() async {
    try {
      me = await NamoApi.me();
    } catch (_) {
      // нет связи — оставляем прежнее состояние
    }
    final inDemo = await SiteHttp.instance.inDemo();
    if (inDemo != demo) {
      demo = inDemo;
      if (loaded) world++; // при запуске экраны и так загрузились с этой cookie
    }
    loaded = true;
    if (!_ready.isCompleted) _ready.complete();
    notifyListeners();
    await refreshUnread();
    if (me?.isBrand == true) {
      try {
        final server = await NamoApi.favIds();
        if (server.isNotEmpty) {
          favs.addAll(server);
          await _saveFavs();
          notifyListeners();
        }
      } catch (_) {}
    }
  }

  Future<void> refreshUnread() async {
    if (me == null) {
      if (unread != 0 || unreadNotes != 0) {
        unread = 0;
        unreadNotes = 0;
        notifyListeners();
      }
      return;
    }
    try {
      final counts = await NamoApi.news();
      if (counts != null) {
        if (counts.chats != unread || counts.notes != unreadNotes) {
          unread = counts.chats;
          unreadNotes = counts.notes;
          notifyListeners();
        }
        return;
      }
      // Запасной путь, если /me/news временно недоступен: считаем хотя бы чаты.
      final rows = await NamoApi.chats();
      final n = rows.fold<int>(0, (s, r) => s + r.unread);
      if (n != unread) {
        unread = n;
        notifyListeners();
      }
    } catch (_) {}
  }

  bool isFav(String id) => favs.contains(id);

  Future<void> toggleFav(String id) async {
    final on = !favs.contains(id);
    on ? favs.add(id) : favs.remove(id);
    notifyListeners();
    await _saveFavs();
    if (me?.isBrand == true) {
      try {
        await NamoApi.favToggle(id, on);
      } catch (_) {}
    }
  }

  Future<void> _saveFavs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('favs', favs.toList());
  }
}
