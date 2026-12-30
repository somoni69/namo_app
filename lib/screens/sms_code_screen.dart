import 'package:material_ui/material_ui.dart';

import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../ui/kit.dart';
import '../ui/sms_code.dart';

/// Код из SMS для нового аккаунта (site/sms.py). Кому отправлен код, сайт помнит по своей cookie.
/// Закрывается с true — вошли, с текстом — запрос кода пропал: что сказать на экране входа.
class SmsCodeScreen extends StatefulWidget {
  const SmsCodeScreen({super.key, required this.phone, required this.wait});
  final String phone;
  final int wait;

  @override
  State<SmsCodeScreen> createState() => _SmsCodeScreenState();
}

class _SmsCodeScreenState extends State<SmsCodeScreen> {
  final _code = TextEditingController();
  late int _wait = widget.wait;
  int _sends = 0;
  bool _busy = false;
  String _err = '';
  String _note = 'SMS не пришла?';

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      await job();
    } on SiteException catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() => _run(() async {
    if (_code.text.length < SmsCodeField.length) {
      _err = 'Введите код из SMS: ${SmsCodeField.length} цифр.';
      return;
    }
    final r = await NamoApi.smsCode(_code.text);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(true);
    } else if (r.lost) {
      Navigator.of(context).pop(r.why);
    } else {
      setState(() => _err = r.why);
    }
  });

  Future<void> _again() => _run(() async {
    final r = await NamoApi.smsAgain();
    if (!mounted) return;
    if (r.lost) {
      Navigator.of(context).pop(r.why);
      return;
    }
    setState(() {
      if (r.ok) {
        _code.clear();
        _note = 'Отправили новый код.';
      } else {
        _err = r.why;
      }
      _wait = r.wait;
      _sends++;
    });
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Код из SMS', style: BrandText.display(size: 22, weight: 800)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 24),
          children: [
            Text.rich(
              TextSpan(
                style: BrandText.body(size: 16),
                children: [
                  const TextSpan(text: 'Отправили на номер '),
                  TextSpan(text: widget.phone, style: BrandText.body(size: 16, weight: 700, color: Brand.ink)),
                  const TextSpan(text: '. Код действует 10 минут.'),
                ],
              ),
            ),
            const SizedBox(height: 24),
            SmsCodeField(ctrl: _code, onSubmit: _submit, error: _err.isNotEmpty),
            if (_err.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_err, style: BrandText.body(size: 14, color: Brand.red, weight: 600)),
                ),
              ),
            const SizedBox(height: 18),
            Btn('Подтвердить', onPressed: _submit, busy: _busy),
            const SizedBox(height: 28),
            Text(_note, style: BrandText.body(size: 15)),
            const SizedBox(height: 10),
            SmsAgainButton(key: ValueKey(_sends), wait: _wait, onPressed: _busy ? null : _again),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('Изменить номер', style: BrandText.body(size: 15, weight: 700, color: Brand.ink)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
