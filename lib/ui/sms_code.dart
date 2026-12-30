import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'kit.dart';

/// Поле кода из SMS: ввели или вставили шесть цифр — отправляем сами (как code.js на сайте).
class SmsCodeField extends StatefulWidget {
  const SmsCodeField({super.key, required this.ctrl, required this.onSubmit, this.error = false});
  final TextEditingController ctrl;
  final VoidCallback onSubmit;
  final bool error;

  static const length = 6;

  @override
  State<SmsCodeField> createState() => _SmsCodeFieldState();
}

class _SmsCodeFieldState extends State<SmsCodeField> {
  String _sent = '';

  void _changed(String v) {
    if (v.length != SmsCodeField.length || v == _sent) return;
    _sent = v; // тот же код второй раз сами не отправляем
    widget.onSubmit();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.ctrl,
    autofocus: true,
    keyboardType: TextInputType.number,
    autofillHints: const [AutofillHints.oneTimeCode],
    textInputAction: TextInputAction.done,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(SmsCodeField.length)],
    textAlign: TextAlign.center,
    style: BrandText.display(size: 30, weight: 800).copyWith(letterSpacing: 8),
    onChanged: _changed,
    onSubmitted: (_) => widget.onSubmit(),
    decoration: InputDecoration(
      filled: true,
      fillColor: Brand.sheet,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ui.radius),
        borderSide: widget.error ? const BorderSide(color: Brand.red, width: 1.4) : BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ui.radius),
        borderSide: BorderSide(color: widget.error ? Brand.red : Brand.ink, width: 1.4),
      ),
    ),
  );
}

/// «Отправить ещё раз» — через минуту: на кнопке видно, сколько осталось. То же правило проверяет сайт.
class SmsAgainButton extends StatefulWidget {
  const SmsAgainButton({super.key, required this.wait, required this.onPressed, this.label = 'Отправить ещё раз'});

  /// Сколько секунд ждать с этой минуты.
  final int wait;
  final VoidCallback? onPressed;
  final String label;

  @override
  State<SmsAgainButton> createState() => _SmsAgainButtonState();
}

class _SmsAgainButtonState extends State<SmsAgainButton> {
  late int _left = widget.wait;
  late DateTime _end = DateTime.now().add(Duration(seconds: widget.wait));
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didUpdateWidget(SmsAgainButton old) {
    super.didUpdateWidget(old);
    if (old.wait == widget.wait) return;
    _left = widget.wait;
    _end = DateTime.now().add(Duration(seconds: widget.wait));
    _run();
  }

  /// Считаем по часам: пока человек читает SMS, приложение свёрнуто и таймер может стоять.
  void _run() {
    _timer?.cancel();
    if (_left <= 0) return;
    _timer = Timer.periodic(const Duration(milliseconds: 500), (t) {
      final left = (_end.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      if (left <= 0) t.cancel();
      if (left != _left) setState(() => _left = left);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Btn(
    _left > 0 ? '${widget.label} через 0:${'${_left.clamp(0, 59)}'.padLeft(2, '0')}' : widget.label,
    kind: BtnKind.outline,
    height: 46,
    onPressed: _left > 0 ? null : widget.onPressed,
  );
}
