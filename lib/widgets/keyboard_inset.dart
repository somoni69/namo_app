import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Нижний отступ под клавиатуру и системную панель навигации, который
/// меняется один раз, когда клавиатура уже открылась или закрылась.
///
/// Scaffold сам сжимает тело на каждом кадре анимации клавиатуры. Для
/// WebView (Hybrid Composition) каждое такое сжатие — пересчёт и перерисовка
/// всей страницы: на TECNO LH7n кадры при открытии клавиатуры шли по 200–350 мс.
/// Здесь размер WebView меняется один раз за открытие клавиатуры.
class KeyboardInset extends StatefulWidget {
  const KeyboardInset({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardInset> createState() => _KeyboardInsetState();
}

class _KeyboardInsetState extends State<KeyboardInset>
    with WidgetsBindingObserver {
  static const _settle = Duration(milliseconds: 120);

  double _bottom = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bottom = _measure();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  /// Пока клавиатура едет, метрики меняются каждый кадр: ждём, пока они
  /// не замрут на [_settle], и только тогда применяем.
  @override
  void didChangeMetrics() {
    _timer?.cancel();
    _timer = Timer(_settle, _apply);
  }

  void _apply() {
    if (!mounted) return;
    final next = _measure();
    if ((next - _bottom).abs() >= 0.5) setState(() => _bottom = next);
  }

  double _measure() {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final dpr = view.devicePixelRatio;
    final keyboard = view.viewInsets.bottom / dpr;
    // iOS: нижний безопасный отступ сайт берёт сам (env(safe-area-inset-bottom)).
    final navBar = Platform.isIOS ? 0.0 : view.viewPadding.bottom / dpr;
    return math.max(keyboard, navBar);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: _bottom),
      child: widget.child,
    );
  }
}
