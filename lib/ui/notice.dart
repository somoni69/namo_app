import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';

/// Вид всплывающего уведомления: от него значок слева.
enum NoticeKind { namo, chat, success, error }

/// Красивые всплывающие сообщения поверх любого экрана:
/// - [Notice.show] — карточка сверху (push, пришедший при открытом приложении);
/// - [Notice.toast] — короткая тёмная «таблетка» снизу («Сохранено», ошибки сети).
///
/// Показывается одно сообщение каждого вида: новое заменяет прежнее.
abstract final class Notice {
  static OverlayEntry? _top;
  static GlobalKey<_TopNoticeState>? _topKey;
  static OverlayEntry? _bottom;

  /// Карточка сверху: съезжает из-под статус-бара, сама скрывается через 5 с,
  /// смахивается вверх, нажатие открывает [onTap].
  static void show(
    BuildContext context, {
    required String title,
    String body = '',
    NoticeKind kind = NoticeKind.namo,
    String? action,
    VoidCallback? onTap,
    Duration duration = const Duration(seconds: 5),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _removeTop();
    final key = GlobalKey<_TopNoticeState>();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TopNotice(
        key: key,
        title: title,
        body: body,
        kind: kind,
        action: action,
        onTap: onTap,
        duration: duration,
        onGone: () {
          if (identical(_top, entry)) {
            _top = null;
            _topKey = null;
          }
          entry.remove();
        },
      ),
    );
    _top = entry;
    _topKey = key;
    overlay.insert(entry);
    HapticFeedback.lightImpact();
  }

  /// Короткое сообщение снизу, над нижним меню; через 2,5 с проявляется обратно.
  static void toast(BuildContext context, String text, {bool error = false}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || text.trim().isEmpty) return;
    _removeBottom();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Toast(
        text: text,
        error: error,
        onGone: () {
          if (identical(_bottom, entry)) {
            _bottom = null;
          }
          entry.remove();
        },
      ),
    );
    _bottom = entry;
    overlay.insert(entry);
  }

  static void _removeTop() {
    final e = _top;
    _top = null;
    _topKey = null;
    e?.remove();
  }

  static void _removeBottom() {
    final e = _bottom;
    _bottom = null;
    e?.remove();
  }

  /// Спрятать карточку сверху (например, открыли этот же чат).
  static void hide() => _topKey?.currentState?.dismiss();
}

class _TopNotice extends StatefulWidget {
  const _TopNotice({
    super.key,
    required this.title,
    required this.body,
    required this.kind,
    required this.action,
    required this.onTap,
    required this.duration,
    required this.onGone,
  });

  final String title;
  final String body;
  final NoticeKind kind;
  final String? action;
  final VoidCallback? onTap;
  final Duration duration;
  final VoidCallback onGone;

  @override
  State<_TopNotice> createState() => _TopNoticeState();
}

class _TopNoticeState extends State<_TopNotice> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 240),
  );
  Timer? _timer;

  /// Смещение пальцем вверх (смахнуть) — в пикселях, только вверх.
  double _drag = 0;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _timer = Timer(widget.duration, dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> dismiss() async {
    if (_gone) return;
    _gone = true;
    _timer?.cancel();
    if (mounted) await _c.reverse();
    widget.onGone();
  }

  void _tap() {
    HapticFeedback.selectionClick();
    widget.onTap?.call();
    dismiss();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final slide = CurvedAnimation(parent: _c, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
    return Positioned(
      left: 12,
      right: 12,
      top: top + 8,
      child: AnimatedBuilder(
        animation: slide,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, (slide.value - 1) * (120 + top) + _drag),
          child: Opacity(opacity: _c.value.clamp(0, 1), child: child),
        ),
        child: GestureDetector(
          onTap: _tap,
          onVerticalDragStart: (_) => _timer?.cancel(),
          onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(-200, 12)),
          onVerticalDragEnd: (d) {
            if (_drag < -30 || (d.primaryVelocity ?? 0) < -300) {
              dismiss();
            } else {
              setState(() => _drag = 0);
              _timer = Timer(widget.duration, dismiss);
            }
          },
          child: Semantics(
            liveRegion: true,
            button: widget.onTap != null,
            label: [widget.title, widget.body].where((s) => s.isNotEmpty).join('. '),
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                // Фон в той же рамке, что и тень: тень ложится под карточку, а не поверх неё.
                decoration: BoxDecoration(
                  color: Brand.studio,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Brand.line),
                  boxShadow: const [
                    BoxShadow(color: Color(0x26000000), blurRadius: 28, offset: Offset(0, 10)),
                    BoxShadow(color: Color(0x0F000000), blurRadius: 4, offset: Offset(0, 1)),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Badge(kind: widget.kind),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.title.isEmpty ? 'NAMO' : widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BrandText.display(size: 16, weight: 800),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('сейчас', style: BrandText.body(size: 12.5, color: Brand.ink3)),
                            ],
                          ),
                          if (widget.body.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              widget.body,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: BrandText.body(size: 14.5, color: Brand.ink2).copyWith(height: 1.3),
                            ),
                          ],
                          if (widget.onTap != null && widget.action != null) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(widget.action!, style: BrandText.body(size: 14, weight: 700, color: Brand.red)),
                                const SizedBox(width: 2),
                                const Icon(Icons.arrow_forward_rounded, size: 16, color: Brand.red),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.kind});
  final NoticeKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, icon) = switch (kind) {
      NoticeKind.namo => (Brand.red, null),
      NoticeKind.chat => (Brand.ink, Icons.chat_bubble_rounded),
      NoticeKind.success => (const Color(0xFF1F6B47), Icons.check_rounded),
      NoticeKind.error => (Brand.red, Icons.error_outline_rounded),
    };
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      alignment: Alignment.center,
      child: icon == null
          ? Padding(
              padding: const EdgeInsets.all(8),
              child: Image.asset('assets/brand/mark-mono.png', color: Colors.white, fit: BoxFit.contain),
            )
          : Icon(icon, color: Colors.white, size: 22),
    );
  }
}

class _Toast extends StatefulWidget {
  const _Toast({required this.text, required this.error, required this.onGone});
  final String text;
  final bool error;
  final VoidCallback onGone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 200),
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _c.forward();
    final long = widget.text.length > 60;
    _timer = Timer(Duration(milliseconds: long ? 4000 : 2600), dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> dismiss() async {
    _timer?.cancel();
    if (mounted) await _c.reverse();
    widget.onGone();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // Над нижним меню (≈ 80) и над клавиатурой, если она открыта.
    final bottom = (mq.viewInsets.bottom > 0 ? mq.viewInsets.bottom : mq.padding.bottom + 80) + 12;
    final a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom,
      child: FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, .4), end: Offset.zero).animate(a),
          child: ScaleTransition(
            scale: Tween<double>(begin: .94, end: 1).animate(a),
            child: Center(
              child: GestureDetector(
                onTap: dismiss,
                child: Semantics(
                  liveRegion: true,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: Brand.ink,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 20, offset: Offset(0, 8))],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.error) ...[
                            const Icon(Icons.error_outline_rounded, color: Color(0xFFFF8A9B), size: 20),
                            const SizedBox(width: 10),
                          ],
                          Flexible(
                            child: Text(
                              widget.text,
                              textAlign: TextAlign.center,
                              style: BrandText.body(size: 15, weight: 500, color: Colors.white).copyWith(height: 1.3),
                            ),
                          ),
                        ],
                      ),
                    ),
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
