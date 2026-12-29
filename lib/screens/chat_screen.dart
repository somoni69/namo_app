import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../pay/pay_flow.dart';
import '../ui/day_calendar.dart';
import '../ui/kit.dart';
import '../web/external.dart';
import 'home_shell.dart';
import 'login_screen.dart';
import '../ui/dialogs.dart';

/// Переписка: сообщения приходят с сайта `(/me/chats/<id>/feed)` раз в 3 с,
/// отправка — `/me/chats/<id>/send.` Правила те же, что в боте: номера и
/// ссылки скрываются, собеседник получает сообщение и в Telegram.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.id, this.row, this.proposeDay});

  final int id;
  final ChatRow? row;

  /// Открыли с анкеты «Предложить дату», а разговор уже идёт (`/me/chats/<id>?day=…`): сразу выбор дня.
  final String? proposeDay;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _msgs = <ChatMessage>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  ChatHead? _head;
  String _status = 'open';
  String _deal = 'none';
  String? _dealDay;
  bool _proposeAsked = false;
  bool _needPay = false;
  bool _typing = false;
  int _read = 0;
  bool _loaded = false;
  bool _sending = false;
  String? _error;
  String _cookie = '';
  Timer? _timer;
  int _polls = 0;
  DateTime _lastTyping = DateTime(2000);

  int get _lastId => _msgs.isEmpty ? 0 : _msgs.last.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SiteHttp.instance.cookieHeader().then((c) => _cookie = c);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _poll();
      _startTimer();
    } else if (state == AppLifecycleState.paused) {
      _stopTimer();
    }
  }

  void _startTimer() {
    if (!mounted) return;
    // Прошлый запрос ещё идёт (слабая связь) — новый не добавляем.
    _timer ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (_polls == 0) _poll();
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _start() async {
    if (!Session.instance.loggedIn) {
      // Вызываемся из initState: другой экран можно открыть только после первого кадра.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final ok = await LoginScreen.show(context, reason: 'Войдите, чтобы открыть переписку.');
      if (!ok) {
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
    }
    unawaited(
      NamoApi.chatHead(widget.id)
          .then((h) {
            if (mounted) setState(() => _head = h);
          })
          .catchError((_) {}),
    );
    // Таймер — до первого запроса: иначе, если чат закрыть раньше ответа, он запустился бы уже после dispose.
    _startTimer();
    await _poll();
  }

  Future<void> _poll() async {
    _polls++;
    try {
      final f = await NamoApi.chatFeed(widget.id, after: _lastId);
      if (!mounted) return;
      final fresh = f.messages.where((m) => m.id > _lastId).toList();
      // Обычно за 3 секунды ничего не меняется — тогда экран не перерисовываем.
      final changed =
          fresh.isNotEmpty ||
          !_loaded ||
          _error != null ||
          _status != f.status ||
          _deal != f.deal ||
          _dealDay != f.dealDay ||
          _needPay != f.needPay ||
          _typing != f.peerTyping ||
          _read != f.read;
      if (changed) {
        setState(() {
          _msgs.addAll(fresh);
          _status = f.status;
          _deal = f.deal;
          _dealDay = f.dealDay;
          _needPay = f.needPay;
          _typing = f.peerTyping;
          _read = f.read;
          _loaded = true;
          _error = null;
        });
      }
      if (fresh.isNotEmpty) {
        unawaited(Session.instance.refreshUnread());
        _toBottom();
      }
      if (widget.proposeDay != null && !_proposeAsked) {
        _proposeAsked = true;
        if (_canPropose) unawaited(_propose(initial: widget.proposeDay));
      }
    } on NeedLogin {
      _stopTimer();
      if (mounted) setState(() => _error = 'Войдите снова, чтобы открыть переписку.');
    } catch (e) {
      if (mounted && !_loaded) setState(() => _error = e is SiteException ? e.message : 'Чат не загрузился.');
    } finally {
      _polls--;
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    });
  }

  void _onTyping(String _) {
    final now = DateTime.now();
    if (now.difference(_lastTyping) > const Duration(seconds: 3)) {
      _lastTyping = now;
      unawaited(NamoApi.typing(widget.id));
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final r = await NamoApi.send(widget.id, text);
      if (!mounted) return;
      if (r.ok) {
        _input.clear();
        if (r.masked > 0) toast(context, 'Номера и ссылки в сообщении скрыты: так переписка остаётся в NAMO.');
        await _poll();
      } else if (r.needPay) {
        setState(() => _needPay = true);
      } else {
        toast(context, r.why.isEmpty ? 'Сообщение не отправлено.' : r.why);
      }
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pay() async {
    try {
      final r = await NamoApi.payStart('/me/chats/${widget.id}/pay');
      if (!mounted) return;
      final token = '${r['token'] ?? ''}';
      if (token.isNotEmpty) {
        await PayFlow.openToken(
          context,
          token,
          title: 'Разговор с автором',
          payDone: 'Теперь напишите автору.',
        );
        await _poll();
        return;
      }
      final go = r['go'] as String?;
      if (go != null && go.isNotEmpty) {
        if (go.startsWith('/me/chats/${widget.id}')) {
          await _poll();
          return;
        }
        await Nav.open(context, go, title: go.startsWith('/me/brand/plan') ? 'Подписка' : null);
        if (mounted) await _poll();
        return;
      }
      if (r['why'] != null) {
        toast(context, '${r['why']}');
      }
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _dealAct(String act, {int? score, String text = ''}) async {
    final err = await NamoApi.deal(widget.id, act, score: score, text: text);
    if (!mounted) return;
    if (err != null) toast(context, err);
    await _poll();
  }

  bool get _canPropose =>
      _status == 'open' && !_needPay && const {'none', 'sent', 'ask', 'agreed'}.contains(_deal);

  String get _proposeLabel => _deal == 'agreed'
      ? (_dealDay == null ? 'Указать дату съёмки' : 'Изменить дату съёмки')
      : (_dealDay == null ? 'Предложить дату' : 'Предложить другую дату');

  /// Занятые дни: бренду — календарь автора по анкете, автору — свой.
  Future<AuthorDays?> _busyDays() async {
    final url = _head?.profileUrl;
    final peerIsAuthor = (_head?.role ?? widget.row?.role ?? '').toLowerCase().contains('автор');
    if (peerIsAuthor && url != null) {
      final id = RegExp(r'/p/(\d+)').firstMatch(url)?.group(1);
      if (id != null) return NamoApi.authorDays(id);
    }
    if (!peerIsAuthor) {
      try {
        final c = await NamoApi.myCalendar();
        return AuthorDays(from: c.from, to: c.to, busy: {...c.self, ...c.deal}..remove(_dealDay));
      } catch (_) {}
    }
    return null;
  }

  /// «Предложить дату»: собеседник ответит «Да» или «Пока нет»; договорились — дата меняется сразу.
  Future<void> _propose({String? initial}) async {
    final days = await _busyDays();
    if (!mounted) return;
    final agreed = _deal == 'agreed';
    final day = await pickShootDay(
      context,
      days: days,
      initial: initial ?? _dealDay,
      title: _proposeLabel,
      action: agreed ? 'Сохранить' : 'Предложить',
    );
    if (day == null || !mounted) return;
    try {
      final r = await NamoApi.proposeDay(widget.id, day);
      if (!mounted) return;
      if (!r.ok) {
        toast(context, r.why);
      } else {
        setState(() {
          _deal = r.deal.code;
          _dealDay = r.deal.day;
        });
        toast(context, agreed ? 'Дата съёмки: ${Days.full(day)}' : 'Предложили съёмку: ${Days.full(day)}');
      }
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    }
    await _poll();
  }

  Future<void> _sendPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Brand.studio,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined, color: Brand.ink),
            title: const Text('Снять фото'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined, color: Brand.ink),
            title: const Text('Выбрать из галереи'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null) return;
    XFile? f;
    try {
      f = await ImagePicker().pickImage(source: source, maxWidth: 2048, maxHeight: 2048, imageQuality: 85);
    } on PlatformException {
      if (mounted) toast(context, 'Нет доступа к камере или фото. Разрешите его в настройках телефона.');
      return;
    }
    if (f == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final caption = _input.text.trim();
      final err = await NamoApi.chatPhoto(widget.id, await f.readAsBytes(), f.name, text: caption);
      if (!mounted) return;
      if (err != null) {
        toast(context, err);
      } else {
        if (caption.isNotEmpty) _input.clear();
        await _poll();
      }
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _close() async {
    final ok = await confirmDialog(
      context,
      icon: Icons.forum_outlined,
      title: 'Завершить разговор?',
      text: 'Писать в этот чат больше не получится.',
      ok: 'Завершить',
      danger: true,
    );
    if (!ok) return;
    final err = await NamoApi.chatClose(widget.id);
    if (!mounted) return;
    if (err != null) toast(context, err);
    await _poll();
  }

  Future<void> _telegram() async {
    try {
      final go = await NamoApi.chatTelegram(widget.id);
      if (!mounted) return;
      toast(context, 'Переписка отправлена в бота NAMO');
      await Nav.open(context, go);
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  static PopupMenuItem<String> _menuItem(String value, IconData icon, String label, {Color color = Brand.ink}) =>
      PopupMenuItem(
        value: value,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 14),
            Expanded(child: Text(label, style: BrandText.body(size: 16, weight: 500, color: color))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final name = _head?.name.isNotEmpty == true ? _head!.name : (widget.row?.name ?? 'Чат');
    final photo = _head?.photo ?? widget.row?.photo;
    final sub = _typing ? 'печатает…' : (_head?.role.isNotEmpty == true ? _head!.role : (widget.row?.role ?? ''));
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        titleSpacing: 0,
        shape: const Border(bottom: BorderSide(color: Brand.line)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: GestureDetector(
          onTap: _head?.profileUrl == null ? null : () => Nav.open(context, _head!.profileUrl!),
          child: Row(
            children: [
              ClipOval(
                child: SizedBox(width: 40, height: 40, child: NetImage(photo ?? '', placeholder: initials(name))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BrandText.body(size: 17, weight: 700, color: Brand.ink),
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BrandText.body(size: 13, color: _typing ? Ui.green : Brand.ink3),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Действия',
            icon: const Icon(Icons.more_horiz_rounded, color: Brand.ink),
            // Белая карточка под кнопкой: имя собеседника остаётся видно.
            position: PopupMenuPosition.under,
            offset: const Offset(-8, 6),
            color: Brand.studio,
            surfaceTintColor: Colors.transparent,
            elevation: 10,
            shadowColor: const Color(0x40000000),
            menuPadding: const EdgeInsets.symmetric(vertical: 6),
            constraints: const BoxConstraints(minWidth: 250, maxWidth: 320),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: Brand.line),
            ),
            onSelected: (v) {
              switch (v) {
                case 'profile':
                  Nav.open(context, _head!.profileUrl!);
                case 'others':
                  HomeShell.go(1, popToRoot: context);
                case 'agree':
                  _dealAct('agree');
                case 'day':
                  _propose();
                case 'telegram':
                  _telegram();
                case 'close':
                  _close();
              }
            },
            itemBuilder: (_) => [
              if (_head?.profileUrl != null) _menuItem('profile', Icons.person_outline_rounded, 'Анкета автора'),
              if (Session.instance.me?.isBrand == true)
                _menuItem('others', Icons.person_search_outlined, 'Другие кандидаты'),
              if (_status == 'open' && !_needPay && _deal == 'none')
                _menuItem('agree', Icons.handshake_outlined, 'Мы договорились'),
              if (_canPropose) _menuItem('day', Icons.calendar_today_outlined, _proposeLabel),
              // Как на сайте: только в открытом разговоре; в демо-мире проверяющих бота нет.
              if (_status == 'open' && !_needPay && !Session.instance.demo)
                _menuItem('telegram', Icons.send_outlined, 'Продолжить в Telegram'),
              if (_status == 'open') ...[
                const PopupMenuDivider(height: 9, indent: 16, endIndent: 16, color: Brand.line),
                _menuItem('close', Icons.logout_rounded, 'Завершить разговор', color: Brand.red),
              ],
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _list()),
          if (_needPay) _PayBanner(onPay: _pay),
          if (_deal == 'ask')
            _DealAsk(
              text: _dealDay == null
                  ? 'Собеседник отметил, что вы договорились. Подтвердите?'
                  : '${name.isEmpty ? 'Собеседник' : name} предлагает съёмку: ${Days.full(_dealDay!)}. Договорились?',
              onYes: () => _dealAct('agree'),
              onNo: () => _dealAct('no'),
              onOther: _canPropose ? () => _propose() : null,
            ),
          if (_deal == 'sent')
            _DealNote(
              text: _dealDay == null
                  ? 'Вы отметили, что договорились. Ждём, когда ${name.isEmpty ? 'собеседник' : name} подтвердит.'
                  : 'Вы предложили съёмку: ${Days.full(_dealDay!)}. Ждём ответа${name.isEmpty ? '' : ': $name'}.',
              onChange: _canPropose ? () => _propose() : null,
            ),
          if (_deal == 'agreed')
            _DealDone(day: _dealDay, onDone: () => _dealAct('done'), onChange: _canPropose ? () => _propose() : null),
          if (_deal == 'review') _DealReview(onSend: (score, text) => _dealAct('review', score: score, text: text)),
          if (_status == 'open' && !_needPay) _composer() else if (_status != 'open') _closed(),
        ],
      ),
    );
  }

  Widget _list() {
    if (!_loaded) {
      return _error != null ? ErrorView(message: _error!, onRetry: _poll) : const Loading();
    }
    if (_msgs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Напишите первое сообщение: что снимаете, когда и где.',
            textAlign: TextAlign.center,
            style: BrandText.body(size: 15, color: Brand.ink3),
          ),
        ),
      );
    }
    final items = _msgs.reversed.toList();
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      itemCount: items.length + (_deal == 'agreed' ? 1 : 0),
      itemBuilder: (context, i) {
        if (_deal == 'agreed') {
          if (i == 0) return _DealAgreed(day: _dealDay);
          i--;
        }
        final m = items[i];
        final older = i + 1 < items.length ? items[i + 1] : null;
        final showDay = older == null || older.day != m.day;
        return Column(
          children: [
            if (showDay && m.dayName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(m.dayName, style: BrandText.body(size: 13, color: Brand.ink3)),
              ),
            _Bubble(m: m, cookie: _cookie, read: m.mine && m.id <= _read),
          ],
        );
      },
    );
  }

  Widget _closed() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Brand.line)),
    ),
    child: SafeArea(
      top: false,
      child: Text(
        'Разговор завершён',
        textAlign: TextAlign.center,
        style: BrandText.body(size: 15, color: Brand.ink3),
      ),
    ),
  );

  Widget _composer() {
    return Container(
      decoration: const BoxDecoration(
        color: Brand.studio,
        border: Border(top: BorderSide(color: Brand.line)),
      ),
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Фото',
              icon: const Icon(Icons.add_rounded, color: Brand.ink, size: 28),
              onPressed: _sending ? null : _sendPhoto,
            ),
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                textCapitalization: TextCapitalization.sentences,
                onChanged: _onTyping,
                style: BrandText.body(size: 16.5, color: Brand.ink),
                decoration: InputDecoration(
                  hintText: 'Сообщение',
                  counterText: '',
                  hintStyle: BrandText.body(size: 16.5, color: Brand.ink3),
                  filled: true,
                  fillColor: Brand.sheet,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(Ui.radius),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: Brand.red,
              borderRadius: BorderRadius.circular(Ui.radius),
              child: InkWell(
                borderRadius: BorderRadius.circular(Ui.radius),
                onTap: _send,
                child: SizedBox(
                  width: 50,
                  height: 48,
                  child: _sending
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                        )
                      : const Icon(Icons.arrow_upward_rounded, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.cookie, required this.read});
  final ChatMessage m;
  final String cookie;
  final bool read;

  @override
  Widget build(BuildContext context) {
    if (m.service) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: Ui.greenSoft, borderRadius: BorderRadius.circular(12)),
          child: Text(
            m.who == 'namo' ? 'NAMO: ${m.text}' : m.text,
            textAlign: TextAlign.center,
            style: BrandText.body(size: 14, color: Ui.green, weight: 600),
          ),
        ),
      );
    }
    final mine = m.mine;
    final fg = mine ? Colors.white : Brand.ink;
    final att = m.attachment;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .78),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(color: mine ? Brand.ink : Brand.sheet, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (m.photo.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      fullscreenDialog: true,
                      builder: (_) => _ChatMedia(url: m.photo, cookie: cookie),
                    )),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: NetImage(m.photo, fit: BoxFit.cover, cookie: cookie),
                    ),
                  ),
                ),
              )
            else if (att != null)
              GestureDetector(
                onTap: () async {
                  if (m.video.isNotEmpty || m.audio.isNotEmpty) {
                    await Navigator.of(context).push(MaterialPageRoute(
                      fullscreenDialog: true,
                      builder: (_) => _ChatMedia(url: att, cookie: cookie, play: true, audio: m.audio.isNotEmpty),
                    ));
                  } else {
                    final err = await External.downloadAndShare(SiteHttp.instance.resolve(att));
                    if (err != null && context.mounted) toast(context, err);
                  }
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.attach_file_rounded, size: 18, color: fg),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(m.label, style: BrandText.body(size: 15, color: fg, weight: 600)),
                    ),
                  ],
                ),
              )
            else if (m.label.isNotEmpty && m.text.isEmpty)
              Text(m.label, style: BrandText.body(size: 15, color: fg.withValues(alpha: .7))),
            if (m.text.isNotEmpty) Text(m.text, style: BrandText.body(size: 16, color: fg).copyWith(height: 1.35)),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m.lost)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text('не доставлено', style: BrandText.body(size: 11.5, color: const Color(0xFFFF8A9B))),
                  ),
                Text(m.hm, style: BrandText.body(size: 11.5, color: mine ? const Color(0x99FFFFFF) : Brand.ink3)),
                if (mine) ...[
                  const SizedBox(width: 3),
                  Icon(read ? Icons.done_all_rounded : Icons.done_rounded, size: 14, color: const Color(0x99FFFFFF)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PayBanner extends StatelessWidget {
  const _PayBanner({required this.onPay});
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Ui.redSoft,
        border: Border(top: BorderSide(color: Brand.line)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Автор написал вам первым', style: BrandText.display(size: 17, weight: 800)),
            const SizedBox(height: 4),
            Text(
              'Ответить — 1 контакт. Если автор не ответит за 2 суток, контакт вернётся.',
              style: BrandText.body(size: 14),
            ),
            const SizedBox(height: 12),
            Btn('Ответить — 1 контакт', onPressed: onPay, height: 48),
          ],
        ),
      ),
    );
  }
}

class _DealAsk extends StatelessWidget {
  const _DealAsk({required this.text, required this.onYes, required this.onNo, this.onOther});
  final String text;
  final VoidCallback onYes;
  final VoidCallback onNo;
  final VoidCallback? onOther;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Brand.studio,
        borderRadius: BorderRadius.circular(Ui.radius),
        border: Border.all(color: Brand.ink, width: 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.event_available_rounded, color: Brand.red, size: 20),
              const SizedBox(width: 6),
              Text('Предложение', style: BrandText.body(size: 15, weight: 700, color: Brand.red)),
            ],
          ),
          const SizedBox(height: 6),
          Text(text, style: BrandText.body(size: 15, color: Brand.ink)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Btn('Договорились', onPressed: onYes, height: 44)),
              const SizedBox(width: 10),
              Expanded(
                child: Btn('Нет', kind: BtnKind.outline, onPressed: onNo, height: 44),
              ),
            ],
          ),
          if (onOther != null) _DayLink('Предложить другую дату', onOther!),
        ],
      ),
    );
  }
}

class _DealAgreed extends StatelessWidget {
  const _DealAgreed({this.day});
  final String? day;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: Ui.greenSoft, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          const Icon(Icons.check_rounded, color: Ui.green, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              day == null ? 'Вы договорились' : 'Вы договорились: ${Days.full(day!)}',
              style: BrandText.body(size: 15, weight: 700, color: Ui.green),
            ),
          ),
        ],
      ),
    );
  }
}

/// Тихая ссылка под карточкой сделки: «Предложить другую дату», «Изменить дату».
class _DayLink extends StatelessWidget {
  const _DayLink(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36), foregroundColor: Brand.ink),
          onPressed: onTap,
          icon: const Icon(Icons.event_rounded, size: 18),
          label: Text(label, style: BrandText.body(size: 14.5, weight: 700, color: Brand.ink)),
        ),
      );
}

class _DealNote extends StatelessWidget {
  const _DealNote({required this.text, this.onChange});
  final String text;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: EdgeInsets.fromLTRB(14, 14, 14, onChange == null ? 14 : 4),
        decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(Ui.radius)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: BrandText.body(size: 14.5, color: Brand.ink2)),
            if (onChange != null) _DayLink('Предложить другую дату', onChange!),
          ],
        ),
      );
}

class _DealDone extends StatelessWidget {
  const _DealDone({required this.onDone, this.day, this.onChange});
  final VoidCallback onDone;
  final String? day;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: EdgeInsets.fromLTRB(14, 14, 14, onChange == null ? 14 : 4),
        decoration: BoxDecoration(color: Ui.greenSoft, borderRadius: BorderRadius.circular(Ui.radius)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.check_rounded, color: Ui.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  day == null ? 'Вы договорились' : 'Вы договорились: ${Days.full(day!)}',
                  style: BrandText.body(size: 15, weight: 700, color: Ui.green),
                ),
              ),
              Btn('Съёмка прошла', expand: false, height: 40, onPressed: onDone),
            ]),
            if (onChange != null) _DayLink(day == null ? 'Указать дату съёмки' : 'Изменить дату съёмки', onChange!),
          ],
        ),
      );
}

class _DealReview extends StatefulWidget {
  const _DealReview({required this.onSend});
  final void Function(int score, String text) onSend;

  @override
  State<_DealReview> createState() => _DealReviewState();
}

class _DealReviewState extends State<_DealReview> {
  int? _score;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Brand.studio,
        borderRadius: BorderRadius.circular(Ui.radius),
        border: Border.all(color: Brand.ink, width: 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Как прошла съёмка?', style: BrandText.display(size: 17, weight: 800)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            for (final o in const [(3, 'Отлично'), (2, 'Нормально'), (1, 'Плохо')])
              Pill(o.$2, selected: _score == o.$1, onTap: () => setState(() => _score = o.$1)),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: _text,
            maxLength: 500,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Пара слов о съёмке, по желанию',
              counterText: '',
              filled: true,
              fillColor: Brand.sheet,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          Btn('Отправить отзыв', height: 44, onPressed: _score == null ? null : () => widget.onSend(_score!, _text.text.trim())),
        ],
      ),
    );
  }
}

/// Фото, видео или голосовое из чата (файлы доступны только вошедшему — с cookie).
class _ChatMedia extends StatefulWidget {
  const _ChatMedia({required this.url, required this.cookie, this.play = false, this.audio = false});
  final String url;
  final String cookie;
  final bool play;
  final bool audio;

  @override
  State<_ChatMedia> createState() => _ChatMediaState();
}

class _ChatMediaState extends State<_ChatMedia> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.play) {
      final c = VideoPlayerController.networkUrl(
        SiteHttp.instance.resolve(widget.url),
        httpHeaders: {'User-Agent': SiteHttp.instance.userAgent, 'Cookie': widget.cookie},
      );
      _c = c;
      c.initialize().then((_) {
        if (mounted) setState(() {});
        c.play();
      }).catchError((_) {
        if (mounted) setState(() => _failed = true);
      });
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    Widget body;
    if (!widget.play) {
      body = InteractiveViewer(maxScale: 4, child: Center(child: NetImage(widget.url, fit: BoxFit.contain, cookie: widget.cookie, fullRes: true)));
    } else if (_failed) {
      body = Center(child: Text('Не получилось открыть файл', style: BrandText.body(size: 16, color: Colors.white)));
    } else if (c == null || !c.value.isInitialized) {
      body = const Loading(color: Colors.white);
    } else if (widget.audio) {
      body = Center(
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: c,
          builder: (_, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              iconSize: 72,
              color: Colors.white,
              icon: Icon(v.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
              onPressed: () => v.isPlaying ? c.pause() : c.play(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Brand.red)),
            ),
          ]),
        ),
      );
    } else {
      body = GestureDetector(
        onTap: () => setState(() => c.value.isPlaying ? c.pause() : c.play()),
        child: Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: body,
    );
  }
}
