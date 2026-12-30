import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:html/dom.dart' as dom;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/parsers.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../pay/pay_flow.dart';
import '../push/push_service.dart';
import '../screens/login_screen.dart';
import '../ui/author_tile.dart';
import '../ui/kit.dart';
import '../ui/request_card.dart';
import '../ui/sms_code.dart';
import '../ui/dialogs.dart';
import '../web/link_policy.dart';
import 'settings_trim.dart';

/// Страница сайта NAMO, нарисованная нативно.
///
/// Для разделов без отдельного экрана (настройки, уведомления, статьи, бренды,
/// объявления бренда, отклики, формы): страница загружается с сайта, а её
/// содержимое — заголовки, текст, списки, карточки авторов и заявок, кнопки и
/// формы — рисуется виджетами приложения. Формы отправляются как в браузере;
/// если сайт ведёт на анкету, чат или вкладку, открывается нативный экран.
class SitePageScreen extends StatefulWidget {
  const SitePageScreen({super.key, required this.url, this.title, this.post = false, this.closeOnLogin = false});

  final Uri url;
  final String? title;

  /// Страница открывается отправкой формы без полей («Подтвердите номер» → SMS).
  final bool post;

  /// Открыта с экрана входа («Забыли пароль?»): вошли — закрываем, дальше решает он.
  final bool closeOnLogin;

  @override
  State<SitePageScreen> createState() => _SitePageScreenState();
}

class _SitePageScreenState extends State<SitePageScreen> with WidgetsBindingObserver {
  late Uri _url = widget.url;
  dom.Element? _root;
  String _title = '';
  String? _error;
  String _cookie = '';
  bool _busy = false;
  int _gen = 0;

  /// Отправленное объявление или анкета: сайт сообщает, что с ними («Публикуем» → «Опубликовано»).
  Timer? _live;
  int _liveTries = 0;

  /// Человек ушёл в бот подключать Telegram: вернётся — покажем, что получилось.
  bool _inBot = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _title = widget.title ?? '';
    _load(_url);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _live?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _inBot) unawaited(_afterBot());
  }

  Future<void> _afterBot() async {
    try {
      final from = _url;
      final res = await SiteHttp.instance.get(from.toString());
      if (!mounted || _url != from || !res.ok) return;
      // Подключили — сайт ведёт с /me/telegram в настройки. Ещё нет — ждём следующего возвращения.
      final done = Parse.doc(res.body).querySelector('form[action="/me/notes/telegram"] button[name=off]') != null;
      if (!done) return;
      _inBot = false;
      await _show(res, requested: from);
      await Session.instance.refresh();
    } catch (_) {} // нет связи — страница остаётся как была
  }

  void _noteBot(Uri to) {
    if (const {'/me/telegram', '/me/settings'}.contains(_url.path) && LinkPolicy.telegramToNative(to) != null) _inBot = true;
  }

  /// Как livestate.js на сайте: первые две минуты раз в 5 секунд, дальше реже, около часа.
  void _planLive() {
    _live?.cancel();
    final box = _root?.querySelector('[data-live-state]');
    final url = box?.attributes['data-live-state'] ?? '';
    if (url.isEmpty || box!.attributes['data-final'] == '1' || _liveTries >= 200) return;
    _live = Timer(Duration(seconds: _liveTries < 24 ? 5 : 20), () async {
      if (!mounted) return;
      final state = WidgetsBinding.instance.lifecycleState;
      final visible = (state == null || state == AppLifecycleState.resumed) && ModalRoute.of(context)?.isCurrent != false;
      if (visible) {
        _liveTries++;
        try {
          final code = '${(await SiteHttp.instance.get(url, json: true)).json['code'] ?? ''}';
          final now = box.querySelector('[data-chip]')?.classes ?? const <String>{};
          if (mounted && code.isNotEmpty && !now.contains('is-$code')) await _refreshQuiet();
        } catch (_) {} // нет связи — спросим в следующий раз
      }
      if (mounted) _planLive();
    });
  }

  Future<void> _load(Uri u) async {
    setState(() => _error = null);
    try {
      final res = widget.post && _root == null && u == widget.url
          ? await SiteHttp.instance.postFields(u.toString(), const [], timeout: NamoApi.smsTimeout)
          : await SiteHttp.instance.get(u.toString());
      await _show(res, requested: u);
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Ответ сайта: другая страница с нативным экраном — туда, иначе рисуем здесь.
  Future<void> _show(SiteResponse res, {required Uri requested}) async {
    if (!mounted) return;
    final nav = Navigator.of(context);
    final to = res.url;
    if (!SiteHttp.isSite(to)) {
      _noteBot(to);
      await Nav.open(context, to.toString());
      if (_root == null && mounted) nav.maybePop();
      return;
    }
    if (to.path.startsWith('/login') && to.path != requested.path) {
      if (widget.closeOnLogin) {
        toast(context, 'Прошло много времени. Введите номер ещё раз.');
        nav.maybePop();
        return;
      }
      final ok = await LoginScreen.show(context);
      if (!mounted) return;
      if (ok) {
        // «Войти с номером и паролем» (/logout?next=/me/telegram): возвращаемся на страницу, а не на адрес выхода.
        final next = to.queryParameters['next'] ?? '';
        await _load(requested.path == '/logout' && next.startsWith('/me') ? to.resolve(next) : requested);
      } else {
        nav.maybePop();
      }
      return;
    }
    if (to.path != requested.path && (Nav.nativeFor(to) != null || Nav.tabFor(to) != null)) {
      if (Nav.tabFor(to) != null && Nav.nativeFor(to) == null) {
        Nav.open(context, to.toString());
        return;
      }
      nav.pushReplacement(MaterialPageRoute(builder: (_) => Nav.nativeFor(to)!));
      return;
    }
    if (res.status == 404) {
      setState(() => _error = 'Страница не найдена.');
      return;
    }
    final d = Parse.doc(res.body);
    final root = d.querySelector('.dash-main') ?? d.querySelector('main') ?? d.body;
    if (root != null && to.path == '/me/settings') trimSettings(root);
    _cookie = await SiteHttp.instance.cookieHeader();
    if (!mounted) return;
    final h1 = (root?.querySelector('h1')?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    var title = h1.isNotEmpty ? h1 : (d.querySelector('title')?.text ?? '').replaceAll(RegExp(r'\s*—\s*NAMO.*$'), '').trim();
    if (title.isEmpty) title = widget.title ?? '';
    setState(() {
      // Страница пришла в ответ на форму (data-here): обновлять нужно обычный адрес, а не адрес формы.
      final here = root?.querySelector('[data-here]')?.attributes['data-here'] ?? '';
      _url = here.startsWith('/') ? to.resolve(here) : _withoutNotices(to);
      _root = root;
      _title = title;
      _gen++;
    });
    _planLive();
  }

  /// Как forms.js на сайте: «Объявление отозвано» и «Принято» показываем один раз, после обновления страницы их нет.
  static Uri _withoutNotices(Uri u) {
    const once = {'saved', 'queued', 'withdrawn', 'refused', 'sms'};
    if (!u.queryParameters.keys.any(once.contains)) return u;
    final q = {
      for (final e in u.queryParametersAll.entries)
        if (!once.contains(e.key)) e.key: e.value,
    };
    return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: u.path, queryParameters: q.isEmpty ? null : q);
  }

  /// Формы, после которых человек входит или выходит: экраны дальше должны это уже знать.
  static bool _changesLogin(String path) =>
      path == '/logout' ||
      path.startsWith('/account/') ||
      path.startsWith('/login/new/') ||
      RegExp(r'^/add/[a-z]+/start$').hasMatch(path);

  Future<void> _submit(SiteFormSubmit s) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final action = _url.resolve(s.action.isEmpty ? _url.toString() : s.action);
      if (s.method == 'GET') {
        final q = <String, String>{for (final e in s.fields) e.key: e.value};
        final target = action.replace(queryParameters: q.isEmpty ? null : q);
        if (target.path == _url.path) {
          await _load(target);
        } else {
          await Nav.open(context, target.toString());
        }
        return;
      }
      final res = s.files.isEmpty
          ? await SiteHttp.instance.postFields(action.toString(), s.fields, timeout: _changesLogin(action.path) || action.path == '/me/phone' ? NamoApi.smsTimeout : const Duration(seconds: 25))
          : await SiteHttp.instance.multipart(action.toString(), s.fields, s.files);
      if (_changesLogin(action.path)) {
        await Session.instance.refresh();
        unawaited(PushService.instance.syncWithSession());
      } else {
        unawaited(Session.instance.refresh());
      }
      if (!mounted) return;
      if (res.status == 403) {
        toast(context, 'Сайт не принял действие. Обновите страницу и попробуйте ещё раз.');
        return;
      }
      // Telegram после смены пароля отключён: сайт предлагает подключить его снова — сначала покажем это.
      if (widget.closeOnLogin && Session.instance.loggedIn && res.url.path != '/me/telegram') {
        Navigator.of(context).pop();
        return;
      }
      await _show(res, requested: action); // сравниваем с адресом формы: ушли на чат или анкету — нативный экран
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _link(String href) async {
    if (href.isEmpty || href.startsWith('#') || href.startsWith('javascript:')) return;
    final u = _url.resolve(href);
    if (SiteHttp.isSite(u) && u.path == _url.path && u.query != _url.query) {
      await _load(u); // вкладки страницы: ?days=30, ?list=2
      return;
    }
    // Код из SMS: «Изменить номер» и «Вернуться в настройки» — на этом же экране, без стопки одинаковых.
    if (_url.path == '/account/code' &&
        SiteHttp.isSite(u) &&
        (u.path == '/account/forgot' || u.path == '/me/settings' || u.path.startsWith('/add/'))) {
      await _load(u);
      return;
    }
    if (SiteHttp.isSite(u) &&
        u.path == '/login' &&
        u.queryParameters['via'] != 'telegram' &&
        (widget.closeOnLogin || Session.instance.loggedIn)) {
      Navigator.of(context).maybePop(); // «Вспомнили пароль? Войти»
      return;
    }
    if (SiteHttp.isSite(u) && u.path == '/login' && u.queryParameters['via'] == 'telegram') {
      await _telegramLogin(u.resolve(u.queryParameters['next'] ?? '/me'));
      return;
    }
    _noteBot(u);
    await Nav.open(context, u.toString());
    if (mounted && SiteHttp.isSite(u)) unawaited(_refreshQuiet());
  }

  /// «Войти через Telegram» на странице сайта: сразу код для бота, потом — туда, куда вела ссылка (своя анкета).
  Future<void> _telegramLogin(Uri next) async {
    if (!await LoginScreen.showTelegram(context) || !mounted) return;
    if (widget.closeOnLogin) {
      Navigator.of(context).pop();
      return;
    }
    final screen = SiteHttp.isSite(next) ? Nav.nativeFor(next) : null;
    if (screen != null) {
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => screen));
    } else if (SiteHttp.isSite(next)) {
      await Nav.open(context, next.toString());
    }
  }

  Future<void> _refreshQuiet() async {
    try {
      final res = await SiteHttp.instance.get(_url.toString());
      if (res.url.path == _url.path) await _show(res, requested: _url);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final root = _root;
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis, style: BrandText.display(size: 19, weight: 800)),
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2, color: Brand.red, backgroundColor: Brand.studio),
              )
            : null,
      ),
      body: root == null
          ? (_error != null ? ErrorView(message: _error!, onRetry: () => _load(_url)) : const Loading())
          : RefreshIndicator(
              color: Brand.red,
              onRefresh: () => _load(_url),
              child: SiteHtmlView(
                key: ValueKey(_gen),
                root: root,
                base: _url,
                cookie: _cookie,
                onLink: _link,
                onSubmit: _submit,
                skipFirstH1: _title.isNotEmpty,
              ),
            ),
    );
  }
}

/// Отправка формы: куда, как и что.
class SiteFormSubmit {
  SiteFormSubmit(this.method, this.action, this.fields, this.files);
  final String method;
  final String action;
  final List<MapEntry<String, String>> fields;
  final List<({String field, String name, List<int> bytes, String type})> files;
}

/// Содержимое страницы сайта нативными виджетами.
class SiteHtmlView extends StatefulWidget {
  const SiteHtmlView({
    super.key,
    required this.root,
    required this.base,
    required this.cookie,
    required this.onLink,
    required this.onSubmit,
    this.skipFirstH1 = false,
  });

  final dom.Element root;
  final Uri base;
  final String cookie;
  final Future<void> Function(String href) onLink;
  final Future<void> Function(SiteFormSubmit s) onSubmit;
  final bool skipFirstH1;

  @override
  State<SiteHtmlView> createState() => _SiteHtmlViewState();
}

class _SiteHtmlViewState extends State<SiteHtmlView> {
  final _recognizers = <TapGestureRecognizer>[];
  final _forms = <dom.Element, _FormState>{};
  bool _h1Skipped = false;

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    for (final f in _forms.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    _h1Skipped = false;
    final blocks = _blocks(widget.root, null);
    return ListView(
      padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 40),
      children: blocks,
    );
  }

  // ─────────────── разбор ───────────────

  static const _skipTags = {
    'script', 'style', 'svg', 'noscript', 'template', 'dialog', 'head', 'iframe', 'meta', 'link', 'canvas', 'object',
  };
  static const _skipClasses = {'sr', 'hp', 'crumb', 'side', 'strip-run', 'pass-eye', 'quick', 'ph', 'wz-top', 'tabs-scroll-hint'};
  static const _inlineTags = {
    'a', 'b', 'strong', 'i', 'em', 'span', 'small', 'time', 'code', 'br', 'abbr', 'sup', 'sub', 'u', 's', 'mark', 'bdi', 'q', 'cite',
  };
  static const _blockClasses = {'btn', 'list-link', 'chat-row', 'firm-row', 'set', 'post', 'print-link', 'tel-row', 'pass-row', 'badge', 'st'};

  bool _skip(dom.Element e) {
    if (_skipTags.contains(e.localName)) return true;
    if (e.attributes.containsKey('hidden')) return true;
    if (e.attributes['aria-hidden'] == 'true' && e.localName != 'img') return true;
    // Поле файла сайт прячет (.sr), а кнопкой служит подпись: само поле нам нужно.
    final control = e.localName == 'input' && const {'file', 'radio', 'checkbox'}.contains(e.attributes['type']);
    if (!control && e.classes.any(_skipClasses.contains)) return true;
    final type = e.attributes['type'];
    if (e.localName == 'button' && type == 'button') return true; // кнопки только для скриптов сайта
    return false;
  }

  bool _isInline(dom.Node n) {
    if (n is dom.Text) return true;
    if (n is! dom.Element) return false;
    if (!_inlineTags.contains(n.localName)) return false;
    if (n.classes.any(_blockClasses.contains)) return false;
    return !n.children.any((c) => !_isInline(c));
  }

  List<Widget> _blocks(dom.Element e, _FormState? form) {
    final out = <Widget>[];
    final inline = <dom.Node>[];
    void flush() {
      if (inline.isEmpty) return;
      final w = _paragraph(inline, _styleFor(e), form);
      if (w != null) out.add(w);
      inline.clear();
    }

    for (final n in e.nodes) {
      if (n is dom.Element && _skip(n)) continue;
      if (_isInline(n)) {
        inline.add(n);
        continue;
      }
      flush();
      if (n is dom.Element) out.addAll(_block(n, form));
    }
    flush();
    return out;
  }

  TextStyle _styleFor(dom.Element e) {
    final c = e.classes;
    if (c.contains('err') || c.contains('review-bad')) return BrandText.body(size: 14.5, weight: 600, color: Brand.red);
    if (c.contains('muted') || c.contains('hint') || c.contains('meta') || c.contains('small') || e.localName == 'small') {
      return BrandText.body(size: 14, color: Brand.ink3);
    }
    if (c.contains('lead')) return BrandText.body(size: 17, color: Brand.ink2);
    return BrandText.body(size: 16, color: Brand.ink);
  }

  String _text(dom.Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  Widget? _paragraph(List<dom.Node> nodes, TextStyle style, _FormState? form, {TextAlign align = TextAlign.start}) {
    final spans = <InlineSpan>[];
    for (final n in nodes) {
      _inline(n, style, spans);
    }
    // убираем пустые края
    final plain = spans.map((s) => s.toPlainText()).join();
    if (plain.trim().isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Text.rich(TextSpan(children: spans), textAlign: align),
    );
  }

  void _inline(dom.Node n, TextStyle style, List<InlineSpan> out) {
    if (n is dom.Text) {
      final t = n.text.replaceAll(RegExp(r'\s+'), ' ');
      if (t.isNotEmpty) out.add(TextSpan(text: t, style: style));
      return;
    }
    if (n is! dom.Element || _skip(n)) return;
    switch (n.localName) {
      case 'br':
        out.add(TextSpan(text: '\n', style: style));
        return;
      case 'b' || 'strong':
        style = style.copyWith(fontWeight: FontWeight.w700, fontVariations: const [FontVariation('wght', 700)]);
      case 'i' || 'em':
        style = style.copyWith(fontStyle: FontStyle.italic);
      case 'small':
        style = style.copyWith(fontSize: (style.fontSize ?? 16) - 2, color: Brand.ink3);
      case 'a':
        final href = n.attributes['href'] ?? '';
        final r = TapGestureRecognizer()..onTap = () => _tapLink(n, href);
        _recognizers.add(r);
        out.add(TextSpan(
          text: _text(n),
          style: style.copyWith(color: Brand.ink, decoration: TextDecoration.underline, fontWeight: FontWeight.w600),
          recognizer: r,
        ));
        return;
    }
    if (n.classes.contains('err')) style = style.copyWith(color: Brand.red);
    for (final c in n.nodes) {
      _inline(c, style, out);
    }
  }

  void _tapLink(dom.Element a, String href) {
    if (a.attributes.containsKey('data-pay') || (a.attributes['data-pay-token'] ?? '').isNotEmpty) {
      PayFlow.start(context, _payAction(a));
      return;
    }
    if (a.attributes.containsKey('data-share')) {
      SharePlus.instance.share(ShareParams(text: widget.base.toString()));
      return;
    }
    widget.onLink(href);
  }

  ContactAction _payAction(dom.Element el, {Map<String, String> form = const {}}) => ContactAction(
        href: el.attributes['data-pay-next'] ?? el.attributes['href'] ?? widget.base.path,
        payUrl: el.attributes['data-pay'],
        payToken: el.attributes['data-pay-token'],
        payTitle: el.attributes['data-pay-title'] ?? 'Оплата',
        payDone: el.attributes['data-pay-done'] ?? '',
        amount: int.tryParse(el.attributes['data-pay-sum'] ?? '') ?? 0,
        form: form,
      );

  List<Widget> _block(dom.Element e, _FormState? form) {
    final tag = e.localName ?? '';
    final c = e.classes;

    // ── особые блоки сайта ──
    if (c.contains('board') && e.querySelector('article.print') != null) return [_cardsGrid(e)];
    if (c.contains('calls') || (tag == 'article' && c.contains('call'))) return _calls(e);
    if (tag == 'article' && c.contains('print')) return [_cardsGrid(e.parent ?? e)];
    if (tag == 'article' && c.contains('item') && e.id.startsWith('ad-')) return [_myAd(e)];
    if (tag == 'article' && c.contains('reply')) return [_reply(e)];
    if (tag == 'p' && _isReplies) {
      // «Мои объявления» над заголовком — то же, что стрелка «Назад».
      if (e.children.length == 1 && e.children.first.attributes['href'] == '/me/brand/requests') return const [];
      if (_text(e).startsWith('«Выбрать»')) return [_repliesHint(e)];
    }
    if (tag == 'section' && c.contains('spark')) return [_spark(e)];
    if (tag == 'dl' && c.contains('kpis')) return [_kpis(e)];
    if (c.contains('tel-row')) return [_telRow(e, form)];
    if (c.contains('pass-row')) return _blocks(e, form);

    switch (tag) {
      case 'h1':
        if (widget.skipFirstH1 && !_h1Skipped) {
          _h1Skipped = true;
          return const [];
        }
        return [_heading(e, 28, 900, top: 6)];
      case 'h2':
        return [_heading(e, 21, 800, top: 18)];
      case 'legend' when e.children.any((x) => !_isInline(x) && !_skip(x)):
        return _blocks(e, form); // заголовок шага и пояснение под ним — отдельными строками
      case 'h3' || 'h4' || 'legend' || 'summary':
        return [_heading(e, 17, 800, top: 12)];
      case 'p' || 'blockquote' || 'figcaption' || 'caption':
        final w = _paragraphOf(e, form);
        if (w == null) return const [];
        if (c.contains('msg') || c.contains('err-summary') || c.contains('todo')) return [_notice(w, c)];
        return [w];
      case 'hr':
        return const [Divider(height: 28, color: Brand.line)];
      case 'img':
        return [_img(e)];
      case 'video':
        return [_img(e, src: e.attributes['poster'] ?? '')];
      case 'ul' || 'ol':
        return [_list(e, form, ordered: tag == 'ol')];
      case 'dl':
        return [_dl(e)];
      case 'table':
        return [_table(e)];
      case 'details':
        return [_details(e, form)];
      case 'progress':
        final v = double.tryParse(e.attributes['value'] ?? '') ?? 0;
        final m = double.tryParse(e.attributes['max'] ?? '') ?? 100;
        return [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: LinearProgressIndicator(value: m == 0 ? 0 : v / m, color: Brand.red, backgroundColor: Brand.sheet, minHeight: 6),
          ),
        ];
      case 'form':
        return [_FormView(key: ObjectKey(e), form: _forms.putIfAbsent(e, () => _FormState(e)), view: this)];
      case 'a':
        return [_blockLink(e, form)];
      case 'button':
        return [_button(e, form)];
      case 'input' || 'select' || 'textarea':
        return form == null ? const [] : [_control(e, form)];
      case 'label':
        return _label(e, form);
    }
    if ((tag == 'nav' || c.contains('tabs')) && e.children.isNotEmpty && e.children.every((x) => x.localName == 'a')) {
      // «Настройки | Уведомления» — в приложении это разные экраны (уведомления — с колокольчика), вкладки не нужны.
      const split = {'/me/settings', '/me/notifications'};
      if (e.children.every((a) => split.contains(Uri.tryParse(a.attributes['href'] ?? '')?.path))) return const [];
      // Одна активная вкладка (например, единственный список «Избранное 2») только дублирует заголовок экрана.
      if (e.children.length == 1 && e.children.first.attributes['aria-current'] != null) return const [];
      return [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 6),
            children: [
              for (final a in e.children) ...[
                Pill(
                  _text(a),
                  selected: a.attributes['aria-current'] != null,
                  onTap: () => _tapLink(a, a.attributes['href'] ?? ''),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      ];
    }
    if (c.contains('badge') || c.contains('st')) {
      final red = c.contains('badge-red');
      return [
        Align(
          alignment: Alignment.centerLeft,
          child: Tag(
            _text(e),
            color: red ? Colors.white : Brand.ink2,
            bg: red ? Brand.red : Brand.sheet,
          ),
        ),
      ];
    }
    if (c.contains('plan') && e.querySelector('h3') != null) {
      return [_planCard(e)];
    }
    final inner = _blocks(e, form);
    if (inner.isEmpty) return const [];
    if (c.contains('msg') || c.contains('err-summary') || c.contains('empty') || c.contains('band') || c.contains('todo') || c.contains('panel') || c.contains('push-hint')) {
      return [
        _notice(
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: inner),
          c,
        ),
      ];
    }
    if (c.contains('row-btns') || c.contains('item-acts') || c.contains('push-btns') || c.contains('slip-acts')) {
      return [Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Wrap(spacing: 10, runSpacing: 10, children: inner))];
    }
    return inner;
  }

  Widget? _paragraphOf(dom.Element e, _FormState? form) {
    if (e.children.any((ch) => !_isInline(ch) && !_skip(ch))) {
      final inner = _blocks(e, form);
      return inner.isEmpty ? null : Column(crossAxisAlignment: CrossAxisAlignment.start, children: inner);
    }
    return _paragraph(e.nodes, _styleFor(e), form);
  }

  Widget _heading(dom.Element e, double size, double weight, {double top = 12}) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 6),
        child: Text(_text(e), style: BrandText.display(size: size, weight: weight)),
      );

  /// «Мои объявления»: карточка с цветным статусом и кнопкой к откликам.
  /// У закрытого объявления сайт пишет только «Откликов: 5» без ссылки, хотя страница откликов есть, — ведём на неё сами.
  Widget _myAd(dom.Element e) {
    final body = e.querySelector('.item-body');
    final st = body?.querySelector('.st');
    final code = st?.classes.firstWhere((x) => x.startsWith('st-'), orElse: () => '') ?? '';
    final (fg, bg) = switch (code) {
      'st-published' => (Ui.green, Ui.greenSoft),
      'st-fix' || 'st-unpaid' => (Brand.red, Ui.redSoft),
      _ => (Brand.ink2, Brand.sheet),
    };
    final rows = body?.children ?? const <dom.Element>[];
    final heading = body?.querySelector('h2');
    final task = body?.querySelector('p.text');
    final meta = rows.where((x) => x.localName == 'p' && x.classes.contains('meta')).firstOrNull;
    final statusRow = rows.where((x) => x.querySelector('.st') != null).firstOrNull;
    final rest = rows.where((x) => x != heading && x != task && x != meta && x != statusRow);

    // «Объявление #230, 08.12.2026, Душанбе» → «Душанбе · 08.12.2026 · № 230»
    final m = RegExp(r'^Объявление #(\d+), ([\d.]+)(?:, (.+))?$').firstMatch(_text(meta));
    final info = m == null ? _text(meta) : [?m[3], m[2]!, '№ ${m[1]}'].join(' · ');

    final counts = _text(statusRow?.querySelector('.meta'));
    int count(String word) => int.tryParse(RegExp('$word: (\\d+)').firstMatch(counts)?.group(1) ?? '') ?? 0;
    final replies = count('Откликов');
    final fresh = count('новых');

    final acts = e.querySelector('.item-acts')?.children ?? const <dom.Element>[];
    bool toReplies(dom.Element x) => (x.attributes['href'] ?? '').startsWith('/me/brand/requests/');
    // У объявлений прежней формы (без описания .text) страницы откликов нет: отклики ниже, в «Прежних запросах».
    final repliesHref = acts.where(toReplies).firstOrNull?.attributes['href'] ??
        (task != null ? '/me/brand/requests/${e.id.substring(3)}' : '');
    final adHref = heading?.querySelector('a')?.attributes['href'] ?? '';
    final hint = switch (code) {
      'st-pending' => 'Модератор проверяет объявление.',
      'st-published' when replies == 0 => 'Откликов пока нет.',
      _ => '',
    };
    final more = [
      for (final a in acts)
        if (!toReplies(a) && !_skip(a)) ..._block(a, null),
      if (adHref.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Btn('Подробнее', kind: BtnKind.outline, expand: false, height: 46, onPressed: () => widget.onLink(adHref)),
        ),
    ];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Brand.studio,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.line, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (st != null) ...[Tag(_text(st), color: fg, bg: bg), const SizedBox(height: 10)],
          Text(_text(heading), style: BrandText.display(size: 20, weight: 800)),
          if (task != null) ...[
            const SizedBox(height: 6),
            Text(_text(task), style: BrandText.body(size: 16, color: Brand.ink)),
          ],
          const SizedBox(height: 6),
          Text(info, style: BrandText.body(size: 14, color: Brand.ink3)),
          for (final x in rest) ..._block(x, null),
          if (hint.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(hint, style: BrandText.body(size: 15, color: Brand.ink2)),
          ],
          if (replies > 0) ...[
            const SizedBox(height: 14),
            if (repliesHref.isEmpty)
              Text(counts, style: BrandText.body(size: 15, weight: 700, color: Brand.ink))
            else
              Btn(
                fresh > 0 ? 'Смотреть отклики: $replies, новых $fresh' : 'Смотреть отклики: $replies',
                kind: fresh > 0 ? BtnKind.red : BtnKind.dark, // красная — есть непросмотренные
                height: 48,
                onPressed: () => widget.onLink(repliesHref),
              ),
          ],
          if (more.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 10, children: more),
          ],
        ],
      ),
    );
  }

  /// Страница откликов на объявление бренда.
  bool get _isReplies => RegExp(r'^/me/brand/requests/\d+/?$').hasMatch(widget.base.path);

  /// Пояснение к кнопкам: каждая мысль с новой строки, про «Выбрать» — только если такая кнопка есть (набор открыт).
  Widget _repliesHint(dom.Element e) {
    final canPick = widget.root.querySelector('form[action\$="/pick"]') != null;
    final nodes = <dom.Node>[];
    for (final n in e.nodes) {
      if (n is! dom.Text) {
        nodes.add(n);
        continue;
      }
      for (final line in n.text.trim().split(RegExp(r'(?<=\.)\s+(?=«|Новый)'))) {
        if (line.isEmpty || (!canPick && line.startsWith('«Выбрать»'))) continue;
        if (nodes.isNotEmpty) nodes.add(dom.Element.tag('br'));
        nodes.add(dom.Text('$line '));
      }
    }
    return _notice(_paragraph(nodes, BrandText.body(size: 15, color: Brand.ink), null) ?? const SizedBox.shrink(), e.classes);
  }

  /// Отклик автора: кто это, сколько стоит и что можно сделать.
  Widget _reply(dom.Element e) {
    final st = e.querySelector('.st');
    final (fg, bg) = switch (st?.classes.firstWhere((x) => x.startsWith('st-'), orElse: () => '')) {
      'st-pending' => (Brand.red, Ui.redSoft), // новый
      'st-published' => (Ui.green, Ui.greenSoft), // выбрали
      _ => (Brand.ink2, Brand.sheet),
    };
    final name = _text(e.querySelector('h2'));
    final href = e.querySelector('h2 a')?.attributes['href'] ?? '';
    final price = e.querySelector('.reply-price');
    final about = _text(e.querySelector('.reply-about'));
    void open() => widget.onLink(href);

    final main = <Widget>[];
    Widget? skip;
    for (final a in e.querySelector('.acts')?.children ?? const <dom.Element>[]) {
      final b = a.localName == 'form' ? a.querySelector('button') : a;
      if (b == null) continue;
      void press() => a.localName == 'form'
          ? _submitForm(_forms.putIfAbsent(a, () => _FormState(a)), b)
          : _tapLink(a, a.attributes['href'] ?? '');
      if (b.classes.contains('txt')) {
        skip = TextButton(
          onPressed: press,
          child: Text(_text(b), style: BrandText.body(size: 15, weight: 600, color: Brand.ink3)),
        );
      } else {
        main.add(Btn(_text(b), height: 48, kind: b.classes.contains('btn-red') ? BtnKind.red : BtnKind.outline, onPressed: press));
      }
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        color: Brand.studio,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.line, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: open,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 84,
                    height: 104,
                    child: NetImage(
                      e.querySelector('.reply-photo img')?.attributes['src'] ?? '',
                      cookie: widget.cookie,
                      placeholder: _text(e.querySelector('.reply-photo span')),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (st != null) Tag(_text(st), color: fg, bg: bg),
                          const Spacer(),
                          Text(_text(e.querySelector('time')), style: BrandText.body(size: 14, color: Brand.ink3)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: BrandText.display(size: 19, weight: 800)),
                      const SizedBox(height: 4),
                      Text(_text(e.querySelector('.meta')), style: BrandText.body(size: 14.5, color: Brand.ink3)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (price != null) ...[const SizedBox(height: 8), ?_paragraphOf(price, null)],
          if (about.isNotEmpty) Text(about, style: BrandText.body(size: 15, color: Brand.ink2)),
          const SizedBox(height: 12),
          if (main.isNotEmpty)
            Row(
              children: [
                for (final (i, b) in main.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: b)],
              ],
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: open,
                child: Text('Смотреть анкету', style: BrandText.body(size: 15, weight: 700, color: Brand.ink)),
              ),
              ?skip,
            ],
          ),
        ],
      ),
    );
  }

  Widget _planCard(dom.Element e) {
    final isMine = e.classes.contains('is-mine');
    final title = _text(e.querySelector('h3'));
    final contactsText = _text(e.querySelector('.plan-n'));
    final priceText = _text(e.querySelector('.plan-price'));
    final note = e.children
        .where((ch) => ch.localName == 'p' && !ch.classes.contains('plan-n') && !ch.classes.contains('plan-price'))
        .map(_text)
        .where((s) => s.isNotEmpty)
        .join('\n');

    final priceMatch = RegExp(r'^(\d[\d\s]*)\s*(.*)$').firstMatch(priceText);
    final priceNumStr = priceMatch?.group(1)?.trim() ?? '';
    final priceUnit = priceMatch?.group(2)?.trim() ?? '';
    final priceVal = int.tryParse(priceNumStr.replaceAll(RegExp(r'\s+'), ''));
    final contactsVal = int.tryParse(RegExp(r'\d+').firstMatch(contactsText)?.group(0) ?? '');
    String perContact = '';
    if (priceVal != null && priceVal > 0 && contactsVal != null && contactsVal > 0) {
      final ratio = priceVal / contactsVal;
      final formatted = ratio == ratio.roundToDouble()
          ? '${ratio.round()}'
          : ratio.toStringAsFixed(1).replaceAll('.', ',');
      perContact = '$formatted сом. за контакт';
    }

    final formEl = e.querySelector('form');
    final btnEl = formEl?.querySelector('button');
    final btnLabel = _text(btnEl).isNotEmpty ? _text(btnEl) : (isMine ? 'Продлить' : 'Выбрать');
    final formState = formEl == null ? null : _forms.putIfAbsent(formEl, () => _FormState(formEl));

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        color: isMine ? const Color(0xFFFFFCFC) : Brand.studio,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isMine ? Brand.red : Brand.line,
          width: isMine ? 1.6 : 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0B0B0C),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isMine) ...[
            const Align(
              alignment: Alignment.centerLeft,
              child: Tag('Ваш тариф', color: Colors.white, bg: Brand.red),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: BrandText.display(size: 21, weight: 800, color: Brand.ink),
                    ),
                    if (contactsText.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: isMine ? Ui.redSoft : Brand.sheet,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.forum_outlined,
                              size: 15,
                              color: isMine ? Brand.red : Brand.ink2,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                contactsText,
                                style: BrandText.body(
                                  size: 13.5,
                                  weight: 700,
                                  color: isMine ? Brand.red : Brand.ink,
                                ).copyWith(height: 1.15),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (priceText.isNotEmpty) ...[
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      priceNumStr.isNotEmpty ? priceNumStr : priceText,
                      style: BrandText.display(
                        size: 30,
                        weight: 900,
                        color: isMine ? Brand.red : Brand.ink,
                      ).copyWith(height: 1.05),
                    ),
                    if (priceUnit.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        '$priceUnit / 30 дн.',
                        style: BrandText.body(size: 12.5, color: Brand.ink3).copyWith(height: 1.2),
                      ),
                    ],
                    if (perContact.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        perContact,
                        style: BrandText.body(
                          size: 12,
                          weight: 600,
                          color: isMine ? Brand.red : Brand.ink2,
                        ).copyWith(height: 1.2),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.insights_outlined, size: 16, color: Brand.ink2),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    note,
                    style: BrandText.body(size: 13.5, weight: 500, color: Brand.ink2).copyWith(height: 1.3),
                  ),
                ),
              ],
            ),
          ],
          if (formState != null) ...[
            const SizedBox(height: 16),
            Btn(
              btnLabel,
              height: 46,
              kind: isMine ? BtnKind.red : BtnKind.dark,
              onPressed: () => _submitForm(formState, btnEl),
            ),
          ],
        ],
      ),
    );
  }

  Widget _notice(Widget child, dom.CssClassSet c) {
    final bad = c.contains('err-summary') || c.contains('msg-fix');
    final band = c.contains('band');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bad ? Ui.redSoft : (band ? Ui.greenSoft : Brand.sheet),
        borderRadius: BorderRadius.circular(Ui.radius),
      ),
      child: child,
    );
  }

  Widget _img(dom.Element e, {String? src}) {
    final s = src ?? e.attributes['src'] ?? '';
    if (s.isEmpty) return const SizedBox.shrink();
    final w = double.tryParse(e.attributes['width'] ?? '');
    final h = double.tryParse(e.attributes['height'] ?? '');
    final small = w != null && w <= 120;
    final img = ClipRRect(
      borderRadius: BorderRadius.circular(small ? 10 : Ui.radius),
      child: NetImage(s, cookie: widget.cookie, fit: BoxFit.cover),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: small
            ? SizedBox(width: 64, height: 64, child: img)
            : AspectRatio(aspectRatio: (w != null && h != null && h > 0) ? w / h : 4 / 3, child: img),
      ),
    );
  }

  Widget _list(dom.Element e, _FormState? form, {required bool ordered}) {
    final items = e.children.where((li) => li.localName == 'li' && !_skip(li)).toList();
    final plainLinks = items.every((li) => li.children.length == 1 && li.children.first.localName == 'a' && li.children.first.classes.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++)
          if (plainLinks || e.classes.contains('list') || e.classes.contains('sess') || e.classes.contains('trust') || e.classes.contains('nums-list'))
            Container(
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: e.classes.contains('sess')
                  ? _session(items[i], form)
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: _blocks(items[i], form)),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(ordered ? '${i + 1}.' : '•', style: BrandText.body(size: 16, color: Brand.ink2)),
                    ),
                  ),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _blocks(items[i], form))),
                ],
              ),
            ),
      ],
    );
  }

  /// Устройство, где открыт аккаунт: слева название и дата, справа «Выйти».
  Widget _session(dom.Element li, _FormState? form) {
    final out = li.children.where((x) => x.localName == 'form').toList();
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final x in li.children)
                if (!out.contains(x)) ..._block(x, form),
            ],
          ),
        ),
        for (final f in out) ...[const SizedBox(width: 12), ..._block(f, form)],
      ],
    );
  }

  Widget _dl(dom.Element e) {
    final rows = <(String, String)>[];
    for (final d in e.querySelectorAll('div')) {
      final dt = _text(d.querySelector('dt'));
      final dd = d.querySelectorAll('dd').map(_text).where((s) => s.isNotEmpty).join(' · ');
      if (dt.isNotEmpty || dd.isNotEmpty) rows.add((dt, dd));
    }
    if (rows.isEmpty) {
      final dts = e.querySelectorAll('dt');
      final dds = e.querySelectorAll('dd');
      for (var i = 0; i < dts.length && i < dds.length; i++) {
        rows.add((_text(dts[i]), _text(dds[i])));
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(
        spacing: 24,
        runSpacing: 10,
        children: [
          for (final r in rows)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(r.$1, style: BrandText.body(size: 13.5, color: Brand.ink3)),
                Text(r.$2, style: BrandText.body(size: 16, weight: 700, color: Brand.ink)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _kpis(dom.Element e) {
    final items = e.querySelectorAll('.kpi');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        runSpacing: 16,
        children: [
          for (final k in items)
            FractionallySizedBox(
              widthFactor: .5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_text(k.querySelector('dd b')), style: BrandText.display(size: 28, weight: 900)),
                  Text(_text(k.querySelector('dt')), style: BrandText.body(size: 14, color: Brand.ink3)),
                  if (_text(k.querySelector('dd small')).isNotEmpty)
                    Text(_text(k.querySelector('dd small')), style: BrandText.body(size: 13, color: Brand.ink3)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _table(dom.Element e) {
    final headRow = e.querySelector('thead tr');
    final head = (headRow?.children ?? e.querySelectorAll('thead th')).map(_text).toList();
    final rows = e.querySelectorAll('tbody tr');
    return Column(
      children: [
        for (final r in rows)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
            child: Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                for (var i = 0; i < r.children.length; i++)
                  Text.rich(TextSpan(children: [
                    if (i < head.length && head[i].isNotEmpty)
                      TextSpan(text: '${head[i]}: ', style: BrandText.body(size: 13.5, color: Brand.ink3)),
                    TextSpan(text: _cellText(r.children[i]), style: BrandText.body(size: 15, weight: 600, color: Brand.ink)),
                  ])),
              ],
            ),
          ),
      ],
    );
  }

  String _cellText(dom.Element cell) {
    final divs = cell.children.where((c) => c.localName == 'div').toList();
    if (divs.isEmpty) return _text(cell);
    return divs.map(_text).where((s) => s.isNotEmpty).join('\n');
  }

  Widget _details(dom.Element e, _FormState? form) {
    final summary = e.querySelector('summary');
    final title = summary == null ? 'Подробнее' : _text(summary.querySelector('b') ?? summary);
    final sub = summary?.querySelector('span') == null ? '' : _text(summary!.querySelector('span'));
    final copy = e.clone(true)..querySelector('summary')?.remove();
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      // Свой Material: на серой плашке иначе не видно отклика на нажатие.
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        initiallyExpanded: e.attributes.containsKey('open'),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text(title, style: BrandText.display(size: 17, weight: 800)),
        subtitle: sub.isEmpty ? null : Text(sub, style: BrandText.body(size: 13.5, color: Brand.ink3)),
        // На всю ширину: иначе узкое содержимое ExpansionTile ставит по центру.
        children: [
          SizedBox(
            width: double.infinity,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _blocks(copy, form)),
          ),
        ],
        ),
      ),
    );
  }

  Widget _cardsGrid(dom.Element e) {
    final cards = Parse.cards(e);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: cards.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 16,
          childAspectRatio: .66,
        ),
        itemBuilder: (_, i) => AuthorTile(card: cards[i], aspect: .82),
      ),
    );
  }

  List<Widget> _calls(dom.Element e) {
    final holder = Parse.doc('<div>${e.outerHtml}</div>');
    final items = Parse.requests(holder);
    if (items.isEmpty) {
      // карточки объявлений в кабинете (без ссылки на бренд): рисуем как обычный блок
      final out = <Widget>[];
      for (final a in e.localName == 'article' ? [e] : e.querySelectorAll('article.call')) {
        out.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(border: Border.all(color: Brand.line), borderRadius: BorderRadius.circular(Ui.radius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _blocks(a, null)),
        ));
      }
      return out;
    }
    return [
      for (final r in items)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: RequestCard(r: r, onReply: () => widget.onLink(r.replyUrl)),
        ),
    ];
  }

  Widget _spark(dom.Element e) {
    final title = _text(e.querySelector('h2'));
    final bars = <(String, int)>[];
    for (final r in e.querySelectorAll('rect')) {
      final t = _text(r.querySelector('title'));
      final m = RegExp(r'^(.*?):\s*(\d+)').firstMatch(t);
      if (m != null) bars.add((m.group(1)!, int.parse(m.group(2)!)));
    }
    final max = bars.fold<int>(1, (a, b) => b.$2 > a ? b.$2 : a);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(Ui.radius)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: BrandText.display(size: 17, weight: 800)),
          const SizedBox(height: 12),
          SizedBox(
            height: 90,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final b in bars)
                  Expanded(
                    child: Tooltip(
                      message: '${b.$1}: ${b.$2}',
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        height: b.$2 == 0 ? 2 : 88 * b.$2 / max,
                        decoration: BoxDecoration(
                          color: b.$2 == 0 ? Brand.line : Brand.red,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (bars.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Text(bars.first.$1, style: BrandText.body(size: 12.5, color: Brand.ink3)),
                const Spacer(),
                Text('сегодня', style: BrandText.body(size: 12.5, color: Brand.ink3)),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _blockLink(dom.Element a, _FormState? form) {
    final href = a.attributes['href'] ?? '';
    if (a.classes.contains('btn')) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Btn(
          _text(a),
          expand: false,
          height: 46,
          kind: a.classes.contains('btn-red') ? BtnKind.red : BtnKind.outline,
          onPressed: () => _tapLink(a, href),
        ),
      );
    }
    if (a.classes.contains('firm-row')) {
      final logo = a.querySelector('img')?.attributes['src'];
      final body = a.querySelector('.firm-body');
      return InkWell(
        onTap: () => _tapLink(a, href),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(width: 56, height: 56, child: NetImage(logo ?? '', placeholder: _text(a.querySelector('.firm-logo span')))),
              ),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: body == null ? const [] : _blocks(body, null))),
            ],
          ),
        ),
      );
    }
    // ссылка-карточка: подборка, статья, строка списка, уведомление
    final imgs = a.querySelectorAll('img');
    final strip = a.classes.contains('set') && imgs.isNotEmpty;
    final copy = a.clone(true);
    if (strip) copy.querySelector('.set-strip')?.remove();
    final inner = _blocks(copy, form);
    return InkWell(
      onTap: () => _tapLink(a, href),
      borderRadius: BorderRadius.circular(Ui.radius),
      child: Container(
        width: double.infinity,
        margin: EdgeInsets.symmetric(vertical: a.classes.contains('list-link') ? 0 : 6),
        padding: a.classes.contains('list-link') || a.classes.contains('chat-row')
            ? const EdgeInsets.symmetric(vertical: 8)
            : const EdgeInsets.all(14),
        decoration: a.classes.contains('list-link') || a.classes.contains('chat-row')
            ? null
            : BoxDecoration(border: Border.all(color: Brand.line), borderRadius: BorderRadius.circular(Ui.radius)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (strip)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(
                  height: 120,
                  child: Row(children: [
                    for (final i in imgs.take(3)) ...[
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox.expand(child: NetImage(i.attributes['src'] ?? '')),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ]),
                ),
              ),
            Row(
              children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: inner)),
                const Icon(Icons.chevron_right_rounded, color: Brand.ink3),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────── формы ───────────────

  Widget _telRow(dom.Element e, _FormState? form) {
    final input = e.querySelector('input');
    if (input == null || form == null) return const SizedBox.shrink();
    return _control(input, form, prefix: _text(e.querySelector('b')));
  }

  List<Widget> _label(dom.Element e, _FormState? form) {
    final box = e.querySelector('input[type=checkbox], input[type=radio]');
    if (box != null && form != null) {
      final copy = e.clone(true)..querySelector('input')?.remove();
      final small = copy.querySelector('small');
      final hint = _text(small);
      small?.remove();
      final err = copy.querySelector('.err');
      final errText = _text(err);
      err?.remove();
      return [_check(box, form, _text(copy), hint, errText)];
    }
    // обычная подпись к полю
    if (e.querySelector('input, select, textarea') == null) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: Text(_text(e), style: BrandText.body(size: 14.5, weight: 700, color: Brand.ink)),
        ),
      ];
    }
    return _blocks(e, form);
  }

  Widget _check(dom.Element input, _FormState form, String label, String hint, String err) {
    final radio = input.attributes['type'] == 'radio';
    return StatefulBuilder(
      builder: (context, set) {
        final on = form.isChecked(input);
        return InkWell(
          onTap: () => set(() => form.toggle(input)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  radio
                      ? (on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded)
                      : (on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded),
                  color: on ? Brand.ink : Brand.ink3,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: BrandText.body(size: 15.5, color: Brand.ink)),
                      if (hint.isNotEmpty) Text(hint, style: BrandText.body(size: 13.5, color: Brand.ink3)),
                      if (err.isNotEmpty) Text(err, style: BrandText.body(size: 13.5, color: Brand.red, weight: 600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _button(dom.Element b, _FormState? form) {
    final label = _text(b);
    if (label.isEmpty) return const SizedBox.shrink();
    // У формы поиска «Найти» — значок внутри поля (_SearchInput), отдельная кнопка не нужна.
    if (form != null && form.isSearch) return const SizedBox.shrink();
    final hasRedSibling = form != null && form.element.querySelector('.btn-red') != null;
    if (b.attributes.containsKey('data-code-again') && form != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SmsAgainButton(
          label: label,
          wait: int.tryParse(b.attributes['data-wait'] ?? '') ?? 0,
          onPressed: () => _submitForm(form, b),
        ),
      );
    }
    final red = b.classes.contains('btn-red') ||
        (!hasRedSibling && (b.attributes['type'] ?? 'submit') == 'submit' && b.classes.contains('btn-lg') &&
            !(form?.element.querySelector('input[name=new]') != null)); // «Создать новый аккаунт»: главная кнопка — вход через Telegram
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Btn(
        label,
        expand: b.classes.contains('btn-lg'),
        height: 46,
        kind: red ? BtnKind.red : BtnKind.outline,
        onPressed: form == null ? null : () => _submitForm(form, b),
      ),
    );
  }

  Widget _control(dom.Element e, _FormState form, {String prefix = ''}) {
    final tag = e.localName;
    final type = (e.attributes['type'] ?? 'text').toLowerCase();
    if (tag == 'input' && (type == 'hidden')) return const SizedBox.shrink();
    if (tag == 'input' && (type == 'submit')) {
      return Btn(e.attributes['value'] ?? 'Отправить', expand: false, onPressed: () => _submitForm(form, e));
    }
    if (tag == 'input' && (type == 'checkbox' || type == 'radio')) {
      return _check(e, form, e.attributes['aria-label'] ?? '', '', '');
    }
    if (e.attributes.containsKey('disabled')) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          tag == 'select' ? _text(e.querySelector('option[selected]') ?? e.querySelector('option')) : (e.attributes['value'] ?? ''),
          style: BrandText.body(size: 16, color: Brand.ink3),
        ),
      );
    }
    if (tag == 'input' && type == 'file') return _FileField(input: e, form: form);
    if (tag == 'select') {
      return _SelectField(select: e, form: form, onPicked: form.isSearch ? () => _submitForm(form, null) : null);
    }
    final ctrl = form.controller(e);
    if (type == 'search') {
      return _SearchInput(
        ctrl: ctrl,
        hint: e.attributes['placeholder'] ?? 'Поиск',
        maxLength: int.tryParse(e.attributes['maxlength'] ?? ''),
        onSubmit: () => _submitForm(form, null),
      );
    }
    if (e.attributes.containsKey('data-code')) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SmsCodeField(ctrl: ctrl, error: e.attributes['aria-invalid'] == 'true', onSubmit: () => _submitForm(form, null)),
      );
    }
    final password = type == 'password';
    final mode = e.attributes['inputmode'] ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _TextInput(
        ctrl: ctrl,
        password: password,
        multiline: tag == 'textarea',
        hint: e.attributes['placeholder'] ?? '',
        maxLength: int.tryParse(e.attributes['maxlength'] ?? ''),
        prefix: prefix,
        keyboard: type == 'tel'
            ? TextInputType.phone
            : (mode == 'numeric' || mode == 'decimal' || type == 'number')
                ? const TextInputType.numberWithOptions(decimal: true)
                : type == 'email'
                    ? TextInputType.emailAddress
                    : (mode == 'url' || type == 'url')
                        ? TextInputType.url
                        : tag == 'textarea'
                            ? TextInputType.multiline
                            : TextInputType.text,
        onSubmit: tag == 'textarea' ? null : () => _submitForm(form, null),
      ),
    );
  }

  Future<void> _submitForm(_FormState form, dom.Element? button) async {
    final f = form.element;
    final confirm = button?.attributes['data-confirm'] ?? f.attributes['data-confirm'];
    if (confirm != null && confirm.isNotEmpty) {
      // «Точно отозвать объявление «…»? Модератор его больше не увидит…»: вопрос — заголовком, пояснение — текстом.
      final parts = RegExp(r'^([^«»?]*(?:«.*?»)?[^«»?]*\?)\s+(\S.*)$', dotAll: true).firstMatch(confirm.trim());
      final ok = await confirmDialog(
        context,
        icon: Icons.help_outline_rounded,
        title: parts?.group(1) ?? confirm,
        text: parts?.group(2) ?? '',
        ok: f.attributes['data-confirm-ok'] ?? button?.attributes['data-confirm-ok'] ?? 'Да',
      );
      if (!ok || !mounted) return;
    }
    final fields = form.collect(button);
    if (f.attributes.containsKey('data-pay')) {
      await PayFlow.start(context, _payAction(f, form: {for (final e in fields) e.key: e.value}));
      return;
    }
    final action = button?.attributes['formaction'] ?? f.attributes['action'] ?? '';
    final method = (f.attributes['method'] ?? 'get').toUpperCase();
    await widget.onSubmit(SiteFormSubmit(method, action, fields, await form.files()));
  }
}

/// Значения одной формы: то, что ввёл человек, поверх значений со страницы.
class _FormState {
  _FormState(this.element);
  final dom.Element element;
  final _ctrls = <dom.Element, TextEditingController>{};
  final _checked = <dom.Element, bool>{};
  final _selects = <dom.Element, String>{};
  final _files = <dom.Element, List<XFile>>{};

  /// Форма поиска на странице (`<form role="search">` с полем `type="search"`).
  late final bool isSearch =
      element.attributes['role'] == 'search' && element.querySelector('input[type=search]') != null;

  TextEditingController controller(dom.Element e) => _ctrls.putIfAbsent(
        e,
        () => TextEditingController(text: e.localName == 'textarea' ? e.text : (e.attributes['value'] ?? '')),
      );

  bool isChecked(dom.Element e) => _checked[e] ?? e.attributes.containsKey('checked');

  void toggle(dom.Element e) {
    if (e.attributes['type'] == 'radio') {
      final name = e.attributes['name'];
      for (final r in element.querySelectorAll('input[type=radio]')) {
        if (r.attributes['name'] == name) _checked[r] = false;
      }
      _checked[e] = true;
    } else {
      _checked[e] = !isChecked(e);
    }
  }

  String selectValue(dom.Element s) {
    final v = _selects[s];
    if (v != null) return v;
    final sel = s.querySelector('option[selected]') ?? s.querySelector('option');
    return sel?.attributes['value'] ?? _txt(sel);
  }

  void setSelect(dom.Element s, String v) => _selects[s] = v;
  List<XFile> filesOf(dom.Element e) => _files[e] ?? const [];
  void setFiles(dom.Element e, List<XFile> f) => _files[e] = f;

  static String _txt(dom.Element? e) => (e?.text ?? '').trim();

  /// Поля в том порядке и виде, как их отправил бы браузер.
  List<MapEntry<String, String>> collect(dom.Element? button) {
    final out = <MapEntry<String, String>>[];
    for (final e in element.querySelectorAll('input, select, textarea')) {
      final name = e.attributes['name'];
      if (name == null || name.isEmpty || e.attributes.containsKey('disabled')) continue;
      final type = (e.attributes['type'] ?? 'text').toLowerCase();
      if (e.localName == 'select') {
        out.add(MapEntry(name, selectValue(e)));
      } else if (e.localName == 'textarea') {
        out.add(MapEntry(name, controller(e).text));
      } else if (type == 'checkbox' || type == 'radio') {
        if (isChecked(e)) out.add(MapEntry(name, e.attributes['value'] ?? 'on'));
      } else if (type == 'file' || type == 'submit' || type == 'button' || type == 'image') {
        continue;
      } else if (type == 'hidden') {
        out.add(MapEntry(name, e.attributes['value'] ?? ''));
      } else {
        out.add(MapEntry(name, _ctrls[e]?.text ?? (e.attributes['value'] ?? '')));
      }
    }
    final bn = button?.attributes['name'];
    if (bn != null && bn.isNotEmpty) out.add(MapEntry(bn, button!.attributes['value'] ?? ''));
    return out;
  }

  Future<List<({String field, String name, List<int> bytes, String type})>> files() async {
    final out = <({String field, String name, List<int> bytes, String type})>[];
    for (final e in _files.entries) {
      final field = e.key.attributes['name'] ?? 'file';
      for (final f in e.value) {
        final lower = f.name.toLowerCase();
        final type = f.mimeType ??
            (lower.endsWith('.mp4') || lower.endsWith('.mov')
                ? 'video/mp4'
                : lower.endsWith('.png')
                    ? 'image/png'
                    : 'image/jpeg');
        out.add((field: field, name: f.name, bytes: await f.readAsBytes(), type: type));
      }
    }
    return out;
  }

  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
  }
}

class _FormView extends StatelessWidget {
  const _FormView({super.key, required this.form, required this.view});
  final _FormState form;
  final _SiteHtmlViewState view;

  @override
  Widget build(BuildContext context) {
    final blocks = view._blocks(form.element, form);
    // У формы из одной кнопки (действие) — только кнопка.
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks);
  }
}

/// Поле поиска, как во вкладке «Поиск»: лупа слева, справа — «Найти» (набрали новое) или «Очистить» (уже нашли).
class _SearchInput extends StatefulWidget {
  const _SearchInput({required this.ctrl, required this.hint, required this.maxLength, required this.onSubmit});

  final TextEditingController ctrl;
  final String hint;
  final int? maxLength;
  final VoidCallback onSubmit;

  @override
  State<_SearchInput> createState() => _SearchInputState();
}

class _SearchInputState extends State<_SearchInput> {
  /// Что искали в последний раз: страница пришла с этим словом.
  late String _asked = widget.ctrl.text.trim();

  void _submit() {
    FocusScope.of(context).unfocus();
    setState(() => _asked = widget.ctrl.text.trim());
    widget.onSubmit();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.ctrl,
        builder: (context, v, _) {
          final text = v.text.trim();
          return TextField(
            controller: widget.ctrl,
            maxLength: widget.maxLength,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            style: BrandText.body(size: 17, color: Brand.ink, weight: 500),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: BrandText.body(size: 17, color: Brand.ink3),
              counterText: '',
              filled: true,
              fillColor: Brand.sheet,
              prefixIcon: const Icon(Icons.search_rounded, color: Brand.ink),
              suffixIcon: text != _asked
                  ? IconButton(
                      tooltip: 'Найти',
                      icon: const Icon(Icons.arrow_forward_rounded, color: Brand.red),
                      onPressed: _submit,
                    )
                  : text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Очистить',
                      icon: const Icon(Icons.close_rounded, color: Brand.ink3),
                      onPressed: () {
                        widget.ctrl.clear();
                        _submit();
                      },
                    ),
              contentPadding: const EdgeInsets.symmetric(vertical: 16),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Ui.radius),
                borderSide: const BorderSide(color: Brand.ink, width: 1.4),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TextInput extends StatefulWidget {
  const _TextInput({
    required this.ctrl,
    required this.password,
    required this.multiline,
    required this.hint,
    required this.maxLength,
    required this.prefix,
    required this.keyboard,
    required this.onSubmit,
  });

  final TextEditingController ctrl;
  final bool password;
  final bool multiline;
  final String hint;
  final int? maxLength;
  final String prefix;
  final TextInputType keyboard;
  final VoidCallback? onSubmit;

  @override
  State<_TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<_TextInput> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.ctrl,
      obscureText: widget.password && !_show,
      minLines: widget.multiline ? 3 : 1,
      maxLines: widget.multiline ? 8 : 1,
      maxLength: widget.maxLength,
      keyboardType: widget.keyboard,
      textInputAction: widget.multiline ? TextInputAction.newline : TextInputAction.done,
      onSubmitted: widget.onSubmit == null ? null : (_) => widget.onSubmit!(),
      style: BrandText.body(size: 16, color: Brand.ink, weight: 500),
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: BrandText.body(size: 16, color: Brand.ink3),
        counterText: '',
        filled: true,
        fillColor: Brand.sheet,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        prefixIcon: widget.prefix.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 16, right: 8),
                child: Text(widget.prefix, style: BrandText.body(size: 16, weight: 700, color: Brand.ink)),
              ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: widget.password
            ? TextButton(
                onPressed: () => setState(() => _show = !_show),
                child: Text(_show ? 'Скрыть' : 'Показать', style: BrandText.body(size: 14, weight: 600, color: Brand.ink2)),
              )
            : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Ui.radius),
          borderSide: const BorderSide(color: Brand.ink, width: 1.4),
        ),
      ),
    );
  }
}

class _SelectField extends StatefulWidget {
  const _SelectField({required this.select, required this.form, this.onPicked});
  final dom.Element select;
  final _FormState form;

  /// Выбрали значение (в поиске список обновляется сразу).
  final VoidCallback? onPicked;

  @override
  State<_SelectField> createState() => _SelectFieldState();
}

class _SelectFieldState extends State<_SelectField> {
  @override
  Widget build(BuildContext context) {
    final opts = widget.select
        .querySelectorAll('option')
        .map((o) => (o.text.trim(), o.attributes['value'] ?? o.text.trim()))
        .toList();
    final value = widget.form.selectValue(widget.select);
    final label = opts.where((o) => o.$2 == value).map((o) => o.$1).firstOrNull ?? '';
    // «Другой вариант»: поле <имя>_other показываем, когда выбран он
    final name = widget.select.attributes['name'] ?? '';
    final other = widget.form.element.querySelector('input[name="${name}_other"]');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Brand.sheet,
            borderRadius: BorderRadius.circular(Ui.radius),
            child: InkWell(
              borderRadius: BorderRadius.circular(Ui.radius),
              onTap: () async {
                final v = await pickOne(context, title: label.isEmpty ? 'Выберите' : label, options: opts, current: value);
                if (v == null || !mounted) return;
                setState(() => widget.form.setSelect(widget.select, v));
                widget.onPicked?.call();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                child: Row(
                  children: [
                    Expanded(child: Text(label.isEmpty ? 'Выберите' : label, style: BrandText.body(size: 16, color: Brand.ink, weight: 500))),
                    const Icon(Icons.expand_more_rounded, color: Brand.ink2),
                  ],
                ),
              ),
            ),
          ),
          if (other != null && value == '__other')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _TextInput(
                ctrl: widget.form.controller(other),
                password: false,
                multiline: false,
                hint: other.attributes['placeholder'] ?? 'Ваш вариант',
                maxLength: int.tryParse(other.attributes['maxlength'] ?? ''),
                prefix: '',
                keyboard: TextInputType.text,
                onSubmit: null,
              ),
            ),
        ],
      ),
    );
  }
}

class _FileField extends StatefulWidget {
  const _FileField({required this.input, required this.form});
  final dom.Element input;
  final _FormState form;

  @override
  State<_FileField> createState() => _FileFieldState();
}

class _FileFieldState extends State<_FileField> {
  Future<void> _pick() async {
    final multiple = widget.input.attributes.containsKey('multiple');
    final accept = widget.input.attributes['accept'] ?? 'image/*';
    final picker = ImagePicker();
    try {
      List<XFile> files;
      if (accept.contains('video')) {
        files = await picker.pickMultipleMedia(maxWidth: 2048, maxHeight: 2048, imageQuality: 88);
      } else if (multiple) {
        files = await picker.pickMultiImage(maxWidth: 2048, maxHeight: 2048, imageQuality: 88);
      } else {
        final f = await picker.pickImage(source: ImageSource.gallery, maxWidth: 2048, maxHeight: 2048, imageQuality: 88);
        files = f == null ? [] : [f];
      }
      if (!multiple && files.length > 1) files = files.take(1).toList();
      final max = int.tryParse(widget.input.attributes['data-max'] ?? '');
      if (max != null && files.length > max) files = files.take(max).toList();
      if (files.isNotEmpty) setState(() => widget.form.setFiles(widget.input, files));
    } on PlatformException {
      if (mounted) toast(context, 'Нет доступа к фото. Разрешите его в настройках телефона.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.form.filesOf(widget.input);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Btn(files.isEmpty ? 'Выбрать фото' : 'Выбрать другие', icon: Icons.photo_library_outlined, kind: BtnKind.outline, height: 46, expand: false, onPressed: _pick),
          if (files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                height: 84,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: files.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 84,
                      child: FutureBuilder<Uint8List>(
                        future: files[i].readAsBytes(),
                        builder: (_, snap) => snap.hasData
                            ? Image.memory(snap.data!, fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, _, _) => const ColoredBox(color: Brand.ink, child: Icon(Icons.videocam_rounded, color: Colors.white)))
                            : const ColoredBox(color: Brand.sheet),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
