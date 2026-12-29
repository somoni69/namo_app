import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'kit.dart';

/// Заставка при запуске: знак NAMO рисуется одной линией, затем появляются буквы и подпись.
///
/// Лежит поверх приложения, лента под ней уже загружается. Системная заставка
/// (flutter_native_splash) — просто чёрный фон того же цвета, поэтому стыка не видно.
class SplashIntro extends StatefulWidget {
  const SplashIntro({super.key, required this.child, this.initialLink});

  final Widget child;

  /// Открыли по ссылке или нажатием на push — человек ждёт нужный экран, заставку убираем сразу.
  final Future<Uri?>? initialLink;

  static const duration = Duration(milliseconds: 2200);
  static const fade = Duration(milliseconds: 320);
  static const stillHold = Duration(milliseconds: 700);

  @override
  State<SplashIntro> createState() => _SplashIntroState();
}

class _SplashIntroState extends State<SplashIntro> with TickerProviderStateMixin {
  late final _intro = AnimationController(vsync: this, duration: SplashIntro.duration);
  late final _out = AnimationController(vsync: this, duration: SplashIntro.fade);
  Timer? _hold;
  bool _started = false;
  bool _still = false;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _intro.addStatusListener((s) {
      if (s == AnimationStatus.completed) _leave();
    });
    _out.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(() => _gone = true);
    });
    unawaited(
      widget.initialLink?.then<void>((link) {
        if (link != null) _leave();
      }, onError: (_) {}),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // «Уменьшить движение» в настройках телефона: сразу готовый логотип, без рисования.
    _still = MediaQuery.disableAnimationsOf(context);
    // Отсчёт — с первого показанного кадра, иначе начало рисования съест запуск.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _out.isAnimating) return;
      if (_still) {
        _hold = Timer(SplashIntro.stillHold, _leave);
      } else {
        _intro.forward();
      }
    });
  }

  void _leave() {
    if (mounted && !_gone && !_out.isAnimating) _out.forward();
  }

  @override
  void dispose() {
    _hold?.cancel();
    _intro.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Приложение всегда первый ребёнок Stack: после заставки его состояние не теряется.
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        if (!_gone)
          BlockSemantics(
            child: AnnotatedRegion(
              value: Ui.darkBars,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _leave, // касание пропускает заставку
                child: FadeTransition(
                  opacity: ReverseAnimation(_out),
                  child: RepaintBoundary(child: _SplashView(animation: _still ? kAlwaysCompleteAnimation : _intro)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SplashView extends StatelessWidget {
  const _SplashView({required this.animation});
  final Animation<double> animation;

  Animation<double> _part(double from, double to) =>
      animation.drive(CurveTween(curve: Interval(from, to, curve: const Cubic(.22, 1, .36, 1))));

  @override
  Widget build(BuildContext context) {
    final tag = _part(.68, .92);
    return Material(
      color: Brand.ink,
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Semantics(
                label: 'NAMO',
                image: true,
                child: CustomPaint(
                  size: const Size(214, 214 * NamoLogoPainter.height / NamoLogoPainter.width),
                  painter: NamoLogoPainter(animation),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 64,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: animation,
                  builder: (context, child) =>
                      Transform.scale(scaleX: _part(.62, .82).value, scaleY: 1, child: child),
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 18),
                FadeTransition(
                  opacity: tag,
                  child: SlideTransition(
                    position: tag.drive(Tween(begin: const Offset(0, .6), end: Offset.zero)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Блогеры и модели Таджикистана',
                        maxLines: 1,
                        style: BrandText.display(size: 15, weight: 600, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Вертикальный логотип в векторе, снят с assets/brand/logo-vertical-black.png.
/// Знак — две линии одной толщины, поэтому его можно «рисовать»; буквы — готовые контуры.
class NamoLogoPainter extends CustomPainter {
  NamoLogoPainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  static const width = 1197.0;
  static const height = 812.0;
  static const _origin = Offset(368, 559);
  static const _drawCurve = Cubic(.65, 0, .35, 1);
  static const _letterCurve = Cubic(.22, 1, .36, 1);

  static Radius _r(double r) => Radius.circular(r);

  /// Левая линия (N) и правая (M).
  static final _strokes = [
    Path()
      ..moveTo(570.8, 959)
      ..lineTo(570.8, 664.5)
      ..arcToPoint(const Offset(716.1, 635.2), radius: _r(75.5))
      ..lineTo(821, 884.2)
      ..arcToPoint(const Offset(968, 854.5), radius: _r(76.5), clockwise: false)
      ..lineTo(968, 663),
    Path()
      ..moveTo(896.8, 856)
      ..lineTo(896.8, 677)
      ..arcToPoint(const Offset(1073.3, 677), radius: _r(88.3))
      ..lineTo(1073.3, 875)
      ..arcToPoint(const Offset(1184.5, 875), radius: _r(55.6), clockwise: false)
      ..lineTo(1184.5, 677)
      ..arcToPoint(const Offset(1360.5, 677), radius: _r(88))
      ..lineTo(1360.5, 959),
  ].map((p) => p.computeMetrics().single).toList(growable: false);

  /// Всё, кроме трёх скруглённых уголков на концах линий.
  static final _markClip = Path.combine(
    PathOperation.difference,
    Path()..addRect(const Rect.fromLTRB(500, 500, 1440, 1000)),
    Path()
      ..moveTo(938, 661)
      ..lineTo(990, 661)
      ..arcToPoint(const Offset(939.7, 712), radius: _r(50), clockwise: false)
      ..lineTo(938, 712)
      ..close()
      ..moveTo(868, 858)
      ..lineTo(876, 858)
      ..arcToPoint(const Offset(925.5, 806), radius: _r(49), clockwise: false)
      ..lineTo(927, 806)
      ..lineTo(927, 858)
      ..close()
      ..moveTo(1330, 912)
      ..lineTo(1331.8, 912)
      ..arcToPoint(const Offset(1381, 961), radius: _r(49), clockwise: false)
      ..lineTo(1330, 961)
      ..close(),
  );

  static Path _poly(List<List<double>> contours) {
    final p = Path()..fillType = PathFillType.evenOdd;
    for (final c in contours) {
      p.addPolygon([for (var i = 0; i < c.length; i += 2) Offset(c[i], c[i + 1])], true);
    }
    return p;
  }

  static final _letters = [
    _poly([
      [368, 1107, 415, 1107, 553, 1279, 553, 1107, 603, 1107, 603, 1366, 560, 1366, 418, 1189, 418, 1366, 368, 1366],
    ]),
    _poly([
      [755, 1107, 810, 1107, 925, 1366, 869, 1366, 844, 1305, 720, 1305, 695, 1366, 640, 1366],
      [782, 1160, 738, 1262, 826, 1262],
    ]),
    _poly([
      [
        963, 1107, 1012, 1107, 1105, 1257, 1197, 1107, 1246, 1107, 1246, 1366, 1197, 1366, //
        1197, 1191, 1118, 1322, 1092, 1322, 1012, 1191, 1012, 1366, 963, 1366,
      ],
    ]),
    Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(const Rect.fromLTRB(1292, 1102, 1564, 1370))
      ..addOval(const Rect.fromLTRB(1344, 1146, 1512, 1326)),
  ];

  static double _at(double t, double from, double to, Curve curve) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    canvas
      ..save()
      ..scale(math.min(size.width / width, size.height / height))
      ..translate(-_origin.dx, -_origin.dy);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 57.4
      ..color = Colors.white;
    canvas
      ..save()
      ..clipPath(_markClip);
    final drawn = [_at(t, .02, .34, _drawCurve), _at(t, .23, .58, _drawCurve)];
    for (var i = 0; i < _strokes.length; i++) {
      if (drawn[i] > 0) canvas.drawPath(_strokes[i].extractPath(0, _strokes[i].length * drawn[i]), line);
    }
    canvas.restore();

    for (var i = 0; i < _letters.length; i++) {
      final from = .46 + i * .045;
      final v = _at(t, from, from + .22, _letterCurve);
      if (v == 0) continue;
      canvas
        ..save()
        ..translate(0, 70 * (1 - v))
        ..drawPath(_letters[i], Paint()..color = Colors.white.withValues(alpha: v))
        ..restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(NamoLogoPainter old) => old.animation != animation;
}
