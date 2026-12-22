import 'package:html/dom.dart' as dom;
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/parsers.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../page/site_page.dart';
import '../pay/pay_flow.dart';
import '../api/namo_api.dart';
import '../ui/day_calendar.dart';
import '../ui/kit.dart';
import 'chat_screen.dart';
import 'login_screen.dart';

/// «Написать автору» (/chat/new/`id`): первое сообщение после «Связаться».
/// Разговор не оплачен — сначала оплата; оплачен или бесплатный — поле сообщения.
/// Отправили — сразу открывается чат.
class FirstMessageScreen extends StatefulWidget {
  const FirstMessageScreen({super.key, required this.subId, this.pk, this.day});

  final String subId;
  final String? pk;

  /// Дата съёмки (ГГГГ-ММ-ДД), выбранная в «Когда свободен»: идёт через оплату и встаёт в начало сообщения.
  final String? day;

  @override
  State<FirstMessageScreen> createState() => _FirstMessageScreenState();
}

class _FirstMessageScreenState extends State<FirstMessageScreen> {
  final _text = TextEditingController();
  final _name = TextEditingController();
  dom.Document? _doc;
  String? _error;
  bool _sending = false;
  String _textErr = '';
  String _nameErr = '';
  String _dayErr = '';
  late String? _day = widget.day;
  AuthorDays? _days;

  String get _path => '/chat/new/${widget.subId}';

  @override
  void initState() {
    super.initState();
    _load();
    NamoApi.authorDays(widget.subId).then((d) {
      if (mounted) setState(() => _days = d);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final res = await SiteHttp.instance.get(_path, query: {
        if (widget.pk != null) 'pk': widget.pk!,
        'day': ?_day,
      });
      if (!mounted) return;
      if (res.url.path.startsWith('/login')) {
        final ok = await LoginScreen.show(context, reason: 'Войдите, чтобы написать автору.');
        if (ok) {
          await _load();
        } else if (mounted) {
          Navigator.of(context).maybePop();
        }
        return;
      }
      if (_toChat(res.url)) return;
      if (res.url.path == '/me/brand/plan') {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => SitePageScreen(url: res.url, title: 'Подписка')),
        );
        return;
      }
      final d = Parse.doc(res.body);
      // Сайт помнит дату из оплаты — подставляем её в поле.
      final v = d.querySelector('input[name=day]')?.attributes['value'] ?? '';
      setState(() {
        _doc = d;
        if (v.isNotEmpty) _day = v;
        _dayErr = _t(d.querySelector('input[name=day]')?.parent?.querySelector('.err'));
      });
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Чат с автором уже открыт или только что создан — заменяем этот экран чатом.
  bool _toChat(Uri u) {
    final m = RegExp(r'^/me/chats/(\d+)').firstMatch(u.path);
    if (m == null) return false;
    final masked = int.tryParse(u.queryParameters['m'] ?? '') ?? 0;
    final day = u.queryParameters['day'];
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ChatScreen(id: int.parse(m.group(1)!), proposeDay: day)),
    );
    if (masked > 0) toast(context, 'Номера и ссылки в сообщении скрыты: так переписка остаётся в NAMO.');
    return true;
  }

  Future<void> _send() async {
    final d = _doc;
    if (d == null || _sending) return;
    final needName = d.querySelector('input[name=name]') != null;
    setState(() {
      _textErr = _text.text.trim().isEmpty ? 'Напишите сообщение автору.' : '';
      _nameErr = needName && _name.text.trim().isEmpty ? 'Как представить вас автору?' : '';
    });
    if (_textErr.isNotEmpty || _nameErr.isNotEmpty) return;
    setState(() => _sending = true);
    try {
      final res = await SiteHttp.instance.postFields(_path, [
        MapEntry('text', _text.text.trim()),
        if (needName) MapEntry('name', _name.text.trim()),
        if (widget.pk != null) MapEntry('pk', widget.pk!),
        MapEntry('day', _day ?? ''),
      ]);
      if (!mounted) return;
      if (_toChat(res.url)) return;
      final again = Parse.doc(res.body);
      final errs = {
        for (final f in again.querySelectorAll('.add-field'))
          (f.querySelector('textarea, input')?.attributes['name'] ?? ''): (f.querySelector('.err')?.text ?? '').trim(),
      };
      setState(() {
        _doc = again;
        _textErr = errs['text'] ?? '';
        _nameErr = errs['name'] ?? '';
        _dayErr = errs['day'] ?? '';
      });
      if (_textErr.isEmpty && _nameErr.isEmpty && _dayErr.isEmpty) {
        final why = Parse.formError(again);
        toast(context, why.isNotEmpty ? why : 'Сообщение не отправилось. Попробуйте ещё раз.');
      }
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pay(dom.Element form) async {
    await PayFlow.start(
      context,
      ContactAction(
        href: _path,
        payUrl: form.attributes['data-pay'],
        payTitle: form.attributes['data-pay-title'] ?? 'Разговор с автором',
        payDone: form.attributes['data-pay-done'] ?? '',
        amount: int.tryParse(form.attributes['data-pay-sum'] ?? '') ?? 0,
        form: {if (widget.pk != null) 'pk': widget.pk!, 'day': ?_day},
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _pickDay() async {
    final d = await pickShootDay(context, days: _days, initial: _day, action: 'Выбрать');
    if (d != null && mounted) {
      setState(() {
        _day = d;
        _dayErr = '';
      });
    }
  }

  /// Поле «Дата съёмки»: необязательно, день встанет в начало сообщения.
  Widget _dayField() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Дата съёмки', style: BrandText.body(size: 14.5, weight: 700, color: Brand.ink)),
          Text('Необязательно. Дата будет в начале сообщения.', style: BrandText.body(size: 13.5, color: Brand.ink3)),
          const SizedBox(height: 8),
          Material(
            color: Brand.sheet,
            borderRadius: BorderRadius.circular(Ui.radius),
            child: InkWell(
              borderRadius: BorderRadius.circular(Ui.radius),
              onTap: _pickDay,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                constraints: const BoxConstraints(minHeight: 54),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Ui.radius),
                  border: _dayErr.isEmpty ? null : Border.all(color: Brand.red, width: 1.4),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.event_rounded, color: Brand.ink, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _day == null ? 'Выбрать день' : Days.full(_day!),
                        style: BrandText.body(size: 16, color: _day == null ? Brand.ink3 : Brand.ink, weight: 500),
                      ),
                    ),
                    if (_day != null)
                      IconButton(
                        tooltip: 'Убрать дату',
                        icon: const Icon(Icons.close_rounded, color: Brand.ink3),
                        onPressed: () => setState(() {
                          _day = null;
                          _dayErr = '';
                        }),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (_dayErr.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 12),
              child: Text(_dayErr, style: BrandText.body(size: 13, color: Brand.red)),
            ),
        ],
      );

  static String _t(dom.Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  InputDecoration _deco(String hint, String err) => InputDecoration(
        hintText: hint,
        hintStyle: BrandText.body(size: 16, color: Brand.ink3),
        errorText: err.isEmpty ? null : err,
        filled: true,
        fillColor: Brand.sheet,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Ui.radius),
          borderSide: const BorderSide(color: Brand.ink, width: 1.4),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = _doc;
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
        title: Text('Написать автору', style: BrandText.display(size: 22, weight: 800)),
      ),
      body: d == null ? (_error != null ? ErrorView(message: _error!, onRetry: _load) : const Loading()) : _body(d),
    );
  }

  Widget _body(dom.Document d) {
    final who = d.querySelector('.chat-who');
    final photo = who?.querySelector('img')?.attributes['src'];
    final nameLine = _t(who?.querySelector('.chat-who-name'));
    final payForm = d.querySelector('.chat-pay form[data-pay]');
    final terms = d.querySelectorAll('.chat-terms li').map(_t).toList();
    final lead = _t(d.querySelector('.chat-new .lead'));
    final package = _t(d.querySelector('.chat-note'));
    final needName = d.querySelector('input[name=name]') != null;
    final known = _t(d.querySelector('textarea[name=text]')?.parent?.querySelector('p.hint'));
    final maxLen = int.tryParse(d.querySelector('textarea[name=text]')?.attributes['maxlength'] ?? '') ?? 4000;
    final foot = _t(d.querySelector('.form-tail .muted'));

    return ListView(
      padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 32),
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(width: 56, height: 70, child: NetImage(photo ?? '', placeholder: initials(nameLine))),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(nameLine, style: BrandText.body(size: 17, weight: 700, color: Brand.ink))),
          ],
        ),
        const SizedBox(height: 22),
        if (payForm != null) ...[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${payForm.attributes['data-pay-sum'] ?? ''} сомони', style: BrandText.display(size: 28, weight: 900, color: Brand.red)),
                Text('за разговор с автором', style: BrandText.body(size: 15)),
                const SizedBox(height: 12),
                if (_day != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(children: [
                      const Icon(Icons.event_rounded, size: 18, color: Brand.ink),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Дата съёмки: ${Days.full(_day!)}. После оплаты она будет в начале сообщения.',
                          style: BrandText.body(size: 14.5, weight: 600, color: Brand.ink),
                        ),
                      ),
                    ]),
                  ),
                for (final t in terms)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(Icons.check_rounded, size: 18, color: Ui.green),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(t, style: BrandText.body(size: 14.5, color: Brand.ink))),
                    ]),
                  ),
                const SizedBox(height: 8),
                Btn('Оплатить ${payForm.attributes['data-pay-sum'] ?? ''} сомони', onPressed: () => _pay(payForm)),
                const SizedBox(height: 8),
                Text('Оплата через SmartPay. После неё сразу откроется поле для сообщения.',
                    style: BrandText.body(size: 13.5, color: Brand.ink3)),
              ],
            ),
          ),
        ] else ...[
          if (lead.isNotEmpty) Text(lead, style: BrandText.body(size: 16)),
          if (package.isNotEmpty) ...[
            const SizedBox(height: 12),
            Tag(package, color: Brand.ink, bg: Brand.sheet),
          ],
          if (needName) ...[
            const SizedBox(height: 18),
            Text('Как представить вас автору', style: BrandText.body(size: 14.5, weight: 700, color: Brand.ink)),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              style: BrandText.body(size: 16, color: Brand.ink, weight: 500),
              decoration: _deco('Название бренда или ваше имя', _nameErr),
            ),
          ],
          const SizedBox(height: 18),
          _dayField(),
          const SizedBox(height: 18),
          Text('Сообщение', style: BrandText.body(size: 14.5, weight: 700, color: Brand.ink)),
          if (known.isNotEmpty) Text(known, style: BrandText.body(size: 13.5, color: Brand.ink3)),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            minLines: 5,
            maxLines: 10,
            maxLength: maxLen,
            autofocus: !needName,
            textCapitalization: TextCapitalization.sentences,
            style: BrandText.body(size: 16, color: Brand.ink),
            decoration: _deco('Задача, сроки, бюджет или бартер', _textErr),
          ),
          const SizedBox(height: 16),
          Btn('Отправить', onPressed: _send, busy: _sending),
          if (foot.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(foot, style: BrandText.body(size: 13.5, color: Brand.ink3)),
          ],
        ],
      ],
    );
  }
}
