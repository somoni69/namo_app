import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../page/site_page.dart';
import '../ui/kit.dart';
import '../ui/dialogs.dart';
import 'sms_code_screen.dart';

/// Вход по номеру и паролю — как окно оплаты на сайте (/account/enter):
/// новый номер создаёт аккаунт, известный — входит. Telegram — веб-страницей.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.reason});

  /// Подпись над формой: «Чтобы написать автору, войдите».
  final String? reason;

  /// true — вошли.
  static Future<bool> show(BuildContext context, {String? reason}) async {
    if (Session.instance.loggedIn) return true;
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => LoginScreen(reason: reason)));
    return ok == true || Session.instance.loggedIn;
  }

  /// Сразу вход через Telegram, без номера и пароля. true — вошли.
  static Future<bool> showTelegram(BuildContext context) async {
    if (Session.instance.loggedIn) return true;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _TelegramLogin()));
    return ok == true || Session.instance.loggedIn;
  }

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  final _passFocus = FocusNode();
  bool _show = false;
  bool _busy = false;
  String _errField = '';
  String _err = '';

  /// Анкета с этим номером есть в боте: ждём, войдёт человек через Telegram или создаст новый аккаунт.
  bool _twin = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _phone.dispose();
    _pass.dispose();
    _passFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setErr(String field, String why) => setState(() {
    _errField = field;
    _err = why;
  });

  Future<void> _submit() async {
    if (_busy) return;
    final phone = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (phone.length < 9) {
      _setErr('phone', 'Введите номер: 9 цифр после +992.');
      return;
    }
    if (_pass.text.length < 6) {
      _setErr('password', 'Пароль — от 6 знаков.');
      _passFocus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final res = await NamoApi.enter(phone, _pass.text, asNew: _twin);
      if (!mounted) return;
      if (res == null) {
        Navigator.of(context).pop(true);
        return;
      }
      if (res.sms case final sms?) {
        setState(() => _busy = false);
        final done = await Navigator.of(context).push<Object>(
          MaterialPageRoute(builder: (_) => SmsCodeScreen(phone: sms.phone, wait: sms.wait)),
        );
        if (!mounted) return;
        if (done == true) {
          Navigator.of(context).pop(true);
        } else if (done is String) {
          _setErr('phone', done);
        }
        return;
      }
      if (res.twin) {
        FocusScope.of(context).unfocus();
        setState(() => _twin = true);
        if (_scroll.hasClients) _scroll.jumpTo(0);
        return;
      }
      _setErr(res.field, res.why);
    } on SiteException catch (e) {
      if (mounted) _setErr('password', e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Номер → код из SMS → новый пароль. Пока SMS на сайте выключены, он сам ведёт в поддержку.
  Future<void> _forgot() async {
    final nav = Navigator.of(context);
    await nav.push<void>(
      MaterialPageRoute(
        builder: (_) => SitePageScreen(
          url: SiteHttp.instance.resolve('/account/forgot?next=/me'),
          title: 'Забыли пароль?',
          closeOnLogin: true,
        ),
      ),
    );
    if (mounted && Session.instance.loggedIn) nav.pop(true);
  }

  Future<void> _telegram() async {
    final nav = Navigator.of(context);
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const _TelegramLogin()),
    );
    if (ok == true && mounted) nav.pop(true);
  }

  Future<void> _review() async {
    final c = TextEditingController();
    final code = await showNamoDialog<String>(
      context,
      icon: Icons.verified_user_outlined,
      title: 'Вход для проверки',
      content: TextField(
        controller: c,
        autofocus: true,
        autocorrect: false,
        textAlign: TextAlign.center,
        style: BrandText.body(size: 17, color: Brand.ink, weight: 600),
        decoration: InputDecoration(
          hintText: 'Код из заметок для проверки',
          filled: true,
          fillColor: Brand.sheet,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        const DialogAction('Отмена', '', kind: BtnKind.outline),
        DialogAction('Войти', '\u0000', kind: BtnKind.dark),
      ],
    ).then((v) => v == '\u0000' ? c.text.trim() : v);
    if (code == null || code.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final ok = await NamoApi.reviewLogin(code);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        toast(context, 'Код не подошёл. Проверьте его и попробуйте ещё раз.');
      }
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _deco(String hint, {Widget? prefix, Widget? suffix, bool error = false}) => InputDecoration(
    hintText: hint,
    hintStyle: BrandText.body(size: 17, color: Brand.ink3),
    filled: true,
    fillColor: Brand.sheet,
    prefixIcon: prefix,
    suffixIcon: suffix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Ui.radius),
      borderSide: error ? const BorderSide(color: Brand.red, width: 1.4) : BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Ui.radius),
      borderSide: BorderSide(color: error ? Brand.red : Brand.ink, width: 1.4),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final label = BrandText.body(size: 14, weight: 600, color: Brand.ink);
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Brand.ink),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: Text('Вход в NAMO', style: BrandText.display(size: 22, weight: 800)),
      ),
      body: SafeArea(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 24),
          children: [
            Text(
              widget.reason ?? 'Номер и пароль: с ними вы вернётесь к своим чатам, анкете и объявлениям.',
              style: BrandText.body(size: 16),
            ),
            if (_twin) ...[const SizedBox(height: 18), _TwinCard(onTelegram: _busy ? null : _telegram)],
            const SizedBox(height: 26),
            Text('Номер телефона', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumberNational],
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d ]')),
                LengthLimitingTextInputFormatter(14),
              ],
              style: BrandText.body(size: 17, color: Brand.ink, weight: 500),
              onChanged: (_) {
                if (_twin) setState(() => _twin = false); // другой номер — спросим сайт заново
              },
              onSubmitted: (_) => _passFocus.requestFocus(),
              decoration: _deco(
                '93 123 45 67',
                error: _errField == 'phone' && _err.isNotEmpty,
                prefix: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  child: Text('+992', style: BrandText.body(size: 17, color: Brand.ink, weight: 700)),
                ),
              ).copyWith(prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0)),
            ),
            if (_errField == 'phone' && _err.isNotEmpty) _ErrText(_err),
            const SizedBox(height: 18),
            Text('Пароль', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _pass,
              focusNode: _passFocus,
              obscureText: !_show,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: BrandText.body(size: 17, color: Brand.ink, weight: 500),
              decoration: _deco(
                '',
                error: _errField != 'phone' && _err.isNotEmpty,
                suffix: TextButton(
                  onPressed: () => setState(() => _show = !_show),
                  child: Text(
                    _show ? 'Скрыть' : 'Показать',
                    style: BrandText.body(size: 14, weight: 600, color: Brand.ink2),
                  ),
                ),
              ),
            ),
            if (_errField != 'phone' && _err.isNotEmpty) _ErrText(_err),
            const SizedBox(height: 8),
            Text(
              'Вы здесь впервые? Придумайте пароль, от 6 знаков: аккаунт создастся сам.',
              style: BrandText.body(size: 14, color: Brand.ink3),
            ),
            const SizedBox(height: 10),
            _Link('Забыли пароль?', _forgot),
            const SizedBox(height: 24),
            if (_twin)
              Btn('Создать новый аккаунт', kind: BtnKind.outline, onPressed: _submit, busy: _busy)
            else ...[
              Btn('Продолжить', onPressed: _submit, busy: _busy),
              const SizedBox(height: 14),
              Btn(
                'Войти через Telegram',
                onPressed: _busy ? null : _telegram,
                kind: BtnKind.outline,
                icon: Icons.send_rounded,
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              children: [
                Text('Продолжая, вы принимаете ', style: BrandText.body(size: 13, color: Brand.ink3)),
                _Link('правила', () => Nav.open(context, '/rules', title: 'Правила')),
                Text(' и ', style: BrandText.body(size: 13, color: Brand.ink3)),
                _Link('политику конфиденциальности', () => Nav.open(context, '/privacy', title: 'Политика')),
                Text('.', style: BrandText.body(size: 13, color: Brand.ink3)),
              ],
            ),
            const SizedBox(height: 18),
            Center(
              child: TextButton(
                onPressed: _busy ? null : _review,
                child: Text('Вход для проверки', style: BrandText.body(size: 13, color: Brand.ink3)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Похоже, вы уже есть в боте»: второй аккаунт — только если человек сам так решит.
class _TwinCard extends StatelessWidget {
  const _TwinCard({required this.onTelegram});
  final VoidCallback? onTelegram;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Похоже, вы уже есть в боте NAMO', style: BrandText.display(size: 19, weight: 800)),
          const SizedBox(height: 6),
          Text(
            'Там есть анкета с этим номером. Войдите через Telegram, и это будет тот же аккаунт: анкета и чаты уже там.',
            style: BrandText.body(size: 15),
          ),
          const SizedBox(height: 14),
          Btn('Войти через Telegram', icon: Icons.send_rounded, onPressed: onTelegram),
          const SizedBox(height: 12),
          Text('Это не ваша анкета? Нажмите «Создать новый аккаунт» внизу.', style: BrandText.body(size: 14, color: Brand.ink3)),
        ],
      ),
    ),
  );
}

class _ErrText extends StatelessWidget {
  const _ErrText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(text, style: BrandText.body(size: 14, color: Brand.red, weight: 600)),
  );
}

class _Link extends StatelessWidget {
  const _Link(this.text, this.onTap);
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Text(
      text,
      style: BrandText.body(size: 13, color: Brand.ink, weight: 600).copyWith(decoration: TextDecoration.underline),
    ),
  );
}

/// Вход через Telegram без браузера: код на экране, бот подтверждает,
/// приложение спрашивает сайт /login/check/<ключ>, пока не войдёт.
class _TelegramLogin extends StatefulWidget {
  const _TelegramLogin();

  @override
  State<_TelegramLogin> createState() => _TelegramLoginState();
}

class _TelegramLoginState extends State<_TelegramLogin> with WidgetsBindingObserver {
  TelegramLogin? _t;
  String? _error;
  String _status = 'Ждём код в боте. После этого вы войдёте сами.';
  Timer? _timer;
  Timer? _copiedTimer;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _copiedTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _start() async {
    _copiedTimer?.cancel();
    setState(() {
      _error = null;
      _t = null;
      _copied = false;
    });
    try {
      final t = await NamoApi.telegramLogin();
      if (!mounted) return;
      setState(() => _t = t);
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _check());
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _check() async {
    final t = _t;
    if (t == null) return;
    final r = await NamoApi.telegramCheck(t.token);
    if (!mounted) return;
    if (r == true) {
      _timer?.cancel();
      Navigator.of(context).pop(true);
    } else if (r == null) {
      _timer?.cancel();
      setState(() => _status = 'Код устарел. Получите новый.');
    }
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    toast(context, 'Код скопирован');
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: Text('Вход через Telegram', style: BrandText.display(size: 22, weight: 800)),
      ),
      body: t == null
          ? (_error != null ? ErrorView(message: _error!, onRetry: _start) : const Loading())
          : ListView(
              padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 24),
              children: [
                Text('Пароль не нужен. Откройте бота NAMO и введите в нём код.', style: BrandText.body(size: 16)),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(18)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ваш код', style: BrandText.body(size: 15)),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                t.code,
                                maxLines: 1,
                                style: BrandText.display(size: 52, weight: 900).copyWith(letterSpacing: 4),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          _CopyCodeButton(copied: _copied, onTap: () => _copyCode(t.code)),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Btn('Открыть Telegram', icon: Icons.send_rounded, onPressed: () => Nav.open(context, t.link)),
                      const SizedBox(height: 14),
                      Row(children: [
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Brand.red)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_status, style: BrandText.body(size: 15, weight: 600, color: Brand.ink))),
                      ]),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Никому не отправляйте этот код. Если его прислал вам другой человек, не входите: так он получит доступ к вашему аккаунту.',
                  style: BrandText.body(size: 14, color: Brand.ink3),
                ),
                const SizedBox(height: 10),
                Text('Код действует 15 минут.', style: BrandText.body(size: 14, color: Brand.ink3)),
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                  onPressed: _start,
                  child: Text('Получить новый код', style: BrandText.body(size: 15, weight: 700, color: Brand.red)),
                ),
                Text(
                  'Подключали Telegram в кабинете? Отправьте боту команду /site — там будет кнопка «Войти на сайте».',
                  style: BrandText.body(size: 14, color: Brand.ink3),
                ),
              ],
            ),
    );
  }
}

class _CopyCodeButton extends StatelessWidget {
  const _CopyCodeButton({required this.copied, required this.onTap});
  final bool copied;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: copied ? 'Код скопирован' : 'Скопировать код',
      child: Tooltip(
        message: 'Скопировать код',
        child: Pressable(
          scale: .92,
          child: Material(
            color: copied ? Ui.greenSoft : Brand.studio,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: copied ? Ui.green.withValues(alpha: 0.35) : Brand.line),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: SizedBox(
                width: 48,
                height: 48,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Icon(
                    copied ? Icons.check_rounded : Icons.copy_rounded,
                    key: ValueKey(copied),
                    size: 22,
                    color: copied ? Ui.green : Brand.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
