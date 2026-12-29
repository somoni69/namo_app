import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../screens/login_screen.dart';
import '../web/external.dart';
import '../ui/kit.dart';
import '../ui/dialogs.dart';

/// Оплата как на сайте (site/static/pay.js):
/// 1) не вошёл — вход по номеру и паролю;
/// 2) сайт отвечает: ключ оплаты, «идите дальше» (уже оплачено) или отказ;
/// 3) SmartPay на весь экран внутри приложения, приложение ждёт ответа сайта
///    `/pay/state/<ключ>;` 4) «Оплата прошла» → дальше (data-pay-next).
abstract final class PayFlow {
  static Future<void> start(
    BuildContext context,
    ContactAction a, {
    Map<String, String> form = const {},
    bool navigateOnDone = true,
  }) async {
    final readyToken = a.payToken;
    if (readyToken != null && readyToken.isNotEmpty) {
      await openToken(
        context,
        readyToken,
        title: a.payTitle,
        amount: a.amount,
        payDone: a.payDone,
        next: navigateOnDone ? a.href : null,
      );
      return;
    }
    final payUrl = a.payUrl;
    if (payUrl == null || payUrl.isEmpty) {
      await Nav.open(context, a.href);
      return;
    }
    if (!Session.instance.loggedIn) {
      final ok = await LoginScreen.show(
        context,
        reason: a.amount > 0
            ? '${a.payTitle} — ${a.amount} сомони. Войдите или создайте аккаунт по номеру телефона.'
            : 'Войдите или создайте аккаунт по номеру телефона.',
      );
      if (!ok || !context.mounted) return;
      if (Session.instance.demo) {
        // Вошёл проверяющий: этого автора в демо-мире нет, показываем кабинет — как pay.js на сайте.
        await Nav.open(context, '/me');
        return;
      }
    }

    Map<String, dynamic> r;
    try {
      r = await _withSpinner(context, NamoApi.payStart(payUrl, form: {...a.form, ...form}));
    } on SiteException catch (e) {
      if (context.mounted) await _fail(context, e.message);
      return;
    }
    if (!context.mounted) return;
    final amount = (r['amount'] as num?)?.toInt() ?? a.amount;

    if (r['login'] == true) {
      await Session.instance.refresh();
      if (!context.mounted) return;
      final ok = await LoginScreen.show(context);
      if (ok && context.mounted) await start(context, a, form: form);
      return;
    }
    if (r['why'] != null) {
      await _fail(context, '${r['why']}', go: r['go'] as String?);
      return;
    }
    final token = '${r['token'] ?? ''}';
    if (token.isEmpty) {
      final go = r['go'];
      if (go is String && go.isNotEmpty) {
        await Nav.open(context, go);
      } else {
        await _fail(context, 'Не получилось. Попробуйте ещё раз.');
      }
      return;
    }

    final go = await _confirm(context, a.payTitle, amount);
    if (go != true || !context.mounted) return;
    final status = await _waitPayment(context, token, a.payTitle, amount);
    if (!context.mounted) return;
    var st = status ?? 'wait';
    if (st == 'wait') {
      try {
        st = await NamoApi.payState(token);
      } catch (_) {}
    }
    if (!context.mounted) return;
    switch (st) {
      case 'paid':
        await _done(context, a, amount, navigateOnDone: navigateOnDone);
      case 'closed' || 'notfound':
        await _fail(context, 'Эта ссылка на оплату больше не действует. Нажмите ещё раз: откроем новую.');
      default:
        toast(context, 'Оплата пока не прошла. Если вы уже оплатили, подождите минуту.');
    }
  }

  /// Оплата по готовому ключу (ссылка из уведомления, бота или `data-pay-token`).
  /// Возвращает итоговый статус: `paid` | `closed` | `notfound` | `wait`.
  static Future<String> openToken(
    BuildContext context,
    String token, {
    String title = 'Оплата',
    int amount = 0,
    String payDone = '',
    String? next,
  }) async {
    final status = await _waitPayment(context, token, title, amount);
    if (!context.mounted) return status ?? 'wait';
    var st = status ?? 'wait';
    if (st == 'wait') {
      try {
        st = await NamoApi.payState(token);
      } catch (_) {}
    }
    if (!context.mounted) return st;
    switch (st) {
      case 'paid':
        if (payDone.isNotEmpty || title != 'Оплата' || (next != null && next.isNotEmpty)) {
          await _showDone(context, title: title, amount: amount, payDone: payDone, next: next);
        } else {
          await Session.instance.refresh();
          if (context.mounted) toast(context, 'Оплата прошла успешно');
        }
      case 'closed' || 'notfound':
        await _fail(context, 'Эта ссылка на оплату больше не действует.');
      default:
        toast(context, 'Оплата пока не прошла. Если вы уже оплатили, подождите минуту.');
    }
    return st;
  }

  /// SmartPay открывается в браузере поверх приложения (не WebView: проверка «не робот»
  /// в рамке не проходит). Приложение ждёт ответа сайта /pay/state/<ключ>.
  static Future<String?> _waitPayment(BuildContext context, String token, String title, int amount) async {
    if (Session.instance.demo) {
      try {
        return await _withSpinner(context, NamoApi.payDemo(token));
      } on SiteException {
        return null;
      }
    }
    final url = SiteHttp.instance.resolve('/pay/$token/go');
    await External.openInBrowser(url);
    if (!context.mounted) return null;
    return showModalBottomSheet<String>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Brand.studio,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _PayWait(token: token, url: url, title: title, amount: amount),
    );
  }

  static Future<T> _withSpinner<T>(BuildContext context, Future<T> f) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(canPop: false, child: Loading(color: Colors.white)),
    );
    try {
      return await f;
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  static Future<bool?> _confirm(BuildContext context, String title, int amount) {
    return showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Brand.studio,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Ui.pad, 0, Ui.pad, Ui.pad),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: BrandText.display(size: 22, weight: 800)),
              if (amount > 0) ...[
                const SizedBox(height: 6),
                Text('$amount сомони', style: BrandText.display(size: 28, weight: 900, color: Brand.red)),
              ],
              const SizedBox(height: 12),
              Text(
                'Оплата через SmartPay. Приложение подождёт и само покажет, что оплата прошла.',
                style: BrandText.body(size: 15),
              ),
              const SizedBox(height: 20),
              Btn(
                amount > 0 ? 'Оплатить $amount сомони' : 'Перейти к оплате',
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Future<void> _done(BuildContext context, ContactAction a, int amount, {bool navigateOnDone = true}) =>
      _showDone(
        context,
        title: a.payTitle,
        amount: amount,
        payDone: a.payDone,
        next: navigateOnDone ? a.href : null,
      );

  static Future<void> _showDone(
    BuildContext context, {
    required String title,
    required int amount,
    required String payDone,
    String? next,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      backgroundColor: Brand.studio,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Ui.pad),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.check_circle_rounded, color: Ui.green, size: 44),
              const SizedBox(height: 12),
              Text('Оплата прошла успешно', style: BrandText.display(size: 24, weight: 900)),
              const SizedBox(height: 6),
              Text(
                [title + (amount > 0 ? ', $amount сомони' : ''), if (payDone.isNotEmpty) payDone].join('. '),
                style: BrandText.body(size: 15),
              ),
              const SizedBox(height: 20),
              Btn('Продолжить', onPressed: () => Navigator.pop(ctx)),
            ],
          ),
        ),
      ),
    );
    await Session.instance.refresh();
    if (next != null && next.isNotEmpty && context.mounted) await Nav.open(context, next);
  }

  static Future<void> _fail(BuildContext context, String why, {String? go}) async {
    final more = go != null && go.isNotEmpty;
    final r = await showNamoDialog<bool>(
      context,
      icon: Icons.error_outline_rounded,
      iconColor: Brand.red,
      iconBg: Ui.redSoft,
      title: 'Не получилось',
      text: why,
      actions: [
        DialogAction('Закрыть', false, kind: more ? BtnKind.outline : BtnKind.dark),
        if (more) const DialogAction('Продолжить', true),
      ],
    );
    if (r == true && context.mounted) await Nav.open(context, go!);
  }
}

/// «Ждём оплату»: пока открыт — спрашиваем сайт каждые 3 с и сразу после возврата в приложение.
class _PayWait extends StatefulWidget {
  const _PayWait({required this.token, required this.url, required this.title, required this.amount});
  final String token;
  final Uri url;
  final String title;
  final int amount;

  @override
  State<_PayWait> createState() => _PayWaitState();
}

class _PayWaitState extends State<_PayWait> with WidgetsBindingObserver {
  Timer? _timer;
  bool _done = false;
  String _line = 'Оплатите в открывшемся окне SmartPay. Как только оплата пройдёт, здесь появится сообщение.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check({bool asked = false}) async {
    if (_done) return;
    try {
      final st = await NamoApi.payState(widget.token);
      if (!mounted || _done) return;
      if (st == 'paid' || st == 'closed' || st == 'notfound') {
        _done = true;
        // Оплата прошла: сами закрываем браузер, дальше всё в приложении (чат, анкета).
        await External.returnToApp();
        if (!mounted) return;
        Navigator.of(context).pop(st);
      } else if (asked) {
        setState(() => _line = 'Пока не видим оплату. Если вы уже оплатили, подождите минуту: мы проверяем сами.');
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Ui.pad, 24, Ui.pad, Ui.pad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ждём оплату', style: BrandText.display(size: 24, weight: 900)),
            const SizedBox(height: 4),
            Text(widget.title + (widget.amount > 0 ? ', ${widget.amount} сомони' : ''), style: BrandText.body(size: 16)),
            const SizedBox(height: 16),
            const LinearProgressIndicator(color: Brand.red, backgroundColor: Brand.sheet),
            const SizedBox(height: 14),
            Text(_line, style: BrandText.body(size: 15)),
            const SizedBox(height: 20),
            Btn('Открыть оплату', onPressed: () => External.openInBrowser(widget.url)),
            const SizedBox(height: 10),
            Btn('Я оплатил, проверить', kind: BtnKind.outline, onPressed: () => _check(asked: true)),
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop('wait'),
                child: Text('Закрыть', style: BrandText.body(size: 15, weight: 600, color: Brand.ink3)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
