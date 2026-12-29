import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/site_http.dart';
import '../config.dart';
import 'notice.dart';

/// Цвета макетов, которых нет на сайте: зелёный «свободен / проверено».
abstract final class Ui {
  static const green = Color(0xFF1F6B47);
  static const greenSoft = Color(0xFFE6F0EA);
  static const redSoft = Color(0xFFFBE9EC);
  static const radius = 14.0;
  static const pad = 20.0;

  static const lightBars = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Brand.studio,
    systemNavigationBarIconBrightness: Brightness.dark,
  );

  static const darkBars = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0xFF0B0B0C),
    systemNavigationBarIconBrightness: Brightness.light,
  );
}

/// Картинка с сайта: адрес может быть относительным (/img/…).
class NetImage extends StatelessWidget {
  const NetImage(
    this.src, {
    super.key,
    this.fit = BoxFit.cover,
    this.placeholder = '',
    this.auth = false,
    this.cookie,
    this.alignment = Alignment.center,
    this.fullRes = false,
  });

  final String src;
  final BoxFit fit;
  final String placeholder;

  /// Картинка доступна только вошедшему (фото в чате): нужен заголовок Cookie.
  final bool auth;
  final String? cookie;
  final Alignment alignment;

  /// Не уменьшать при распаковке: экран с увеличением пальцами.
  final bool fullRes;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: Brand.sheet,
      alignment: Alignment.center,
      child: placeholder.isEmpty ? null : Text(placeholder, style: BrandText.display(size: 22, color: Brand.ink3)),
    );
    if (src.isEmpty) return fallback;
    final url = SiteHttp.instance.resolve(src).toString();
    final private = cookie != null && cookie!.isNotEmpty;
    if (!private) {
      // Публичные фото сайта: кэш на диске (сервер разрешает 7 дней) и декодирование
      // под размер на экране — не тянем и не распаковываем 1000 px ради карточки.
      return LayoutBuilder(
        builder: (context, c) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final w = !fullRes && c.maxWidth.isFinite ? (c.maxWidth * dpr).round() : null;
          return CachedNetworkImage(
            imageUrl: url,
            httpHeaders: {'User-Agent': SiteHttp.instance.userAgent},
            fit: fit,
            alignment: alignment,
            memCacheWidth: w,
            fadeInDuration: const Duration(milliseconds: 120),
            fadeOutDuration: Duration.zero,
            useOldImageOnUrlChange: true,
            placeholder: (_, _) => fallback,
            errorWidget: (_, _, _) => fallback,
          );
        },
      );
    }
    // Фото из чата доступны только вошедшему: на диск их не кладём.
    return LayoutBuilder(
      builder: (context, c) => Image.network(
        url,
        fit: fit,
        alignment: alignment,
        cacheWidth: !fullRes && c.maxWidth.isFinite && c.maxWidth > 0
            ? (c.maxWidth * MediaQuery.devicePixelRatioOf(context)).round()
            : null,
        gaplessPlayback: true,
        headers: {'User-Agent': SiteHttp.instance.userAgent, 'Cookie': cookie!},
        frameBuilder: (context, child, frame, sync) {
          if (sync || frame != null) return child;
          return fallback;
        },
        errorBuilder: (context, error, stack) => fallback,
      ),
    );
  }
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '';
  if (parts.length == 1) return parts.first.characters.first.toUpperCase();
  return (parts[0].characters.first + parts[1].characters.first).toUpperCase();
}

/// Крупное имя: переносится только по словам. Слово шире экрана или строк больше [maxLines] —
/// шрифт уменьшается (не мельче [minSize]), чтобы «Мухаммадюнус» не рвалось посередине.
class FitName extends StatelessWidget {
  const FitName(this.name, {super.key, required this.style, this.maxLines, this.minSize = 20});
  final String name;
  final TextStyle style;
  final int? maxLines;
  final double minSize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final base = DefaultTextStyle.of(context).style.merge(style);
        final scaler = MediaQuery.textScalerOf(context);
        final words = name.trim().split(RegExp(r'\s+'));
        final tp = TextPainter(textDirection: TextDirection.ltr, textScaler: scaler);
        bool fits(double size) {
          final s = base.copyWith(fontSize: size);
          for (final w in words) {
            tp
              ..text = TextSpan(text: w, style: s)
              ..maxLines = 1
              ..layout();
            if (tp.width > c.maxWidth) return false;
          }
          if (maxLines == null) return true;
          tp
            ..text = TextSpan(text: name, style: s)
            ..maxLines = maxLines
            ..layout(maxWidth: c.maxWidth);
          return !tp.didExceedMaxLines;
        }

        var size = style.fontSize!;
        while (size > minSize && !fits(size)) {
          size -= 1;
        }
        tp.dispose();
        return Text(
          name,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: style.copyWith(fontSize: size),
        );
      },
    );
  }
}

enum BtnKind { red, outline, white, dark }

class Btn extends StatelessWidget {
  const Btn(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = BtnKind.red,
    this.height = 52,
    this.busy = false,
    this.icon,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final BtnKind kind;
  final double height;
  final bool busy;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (kind) {
      BtnKind.red => (Brand.red, Colors.white, Brand.red),
      BtnKind.outline => (Brand.studio, Brand.ink, Brand.ink),
      BtnKind.white => (Brand.studio, Brand.ink, Brand.studio),
      BtnKind.dark => (Brand.ink, Colors.white, Brand.ink),
    };
    final style = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? bg.withValues(alpha: .5) : bg,
      ),
      foregroundColor: WidgetStatePropertyAll(fg),
      overlayColor: WidgetStatePropertyAll(fg.withValues(alpha: .08)),
      minimumSize: WidgetStatePropertyAll(Size(expand ? double.infinity : 0, height)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Ui.radius),
          side: BorderSide(color: border, width: kind == BtnKind.outline ? 1.4 : 0),
        ),
      ),
      elevation: const WidgetStatePropertyAll(0),
      textStyle: WidgetStatePropertyAll(BrandText.display(size: 16, weight: 700, color: fg)),
    );
    return Pressable(
      enabled: !busy && onPressed != null,
      scale: .97,
      child: TextButton(
      onPressed: busy ? null : onPressed,
      style: style,
      child: busy
          ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, maxLines: 1, style: BrandText.display(size: 16, weight: 700, color: fg)),
                  ),
                ),
              ],
            ),
      ),
    );
  }
}

/// Кнопка чуть «вдавливается» под пальцем и мягко возвращается — отклик на нажатие.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.enabled = true, this.scale = .96});
  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: widget.enabled ? (_) => _set(true) : null,
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 180),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Белая квадратная кнопка поверх фото (назад, сохранить, поделиться).
class GlassButton extends StatelessWidget {
  const GlassButton({super.key, required this.icon, required this.onTap, this.tooltip, this.active = false});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Pressable(
        scale: .92,
        child: Material(
          color: Brand.studio,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              width: 46,
              height: 46,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: Icon(icon, key: ValueKey(icon), size: 22, color: active ? Brand.red : Brand.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FavButton extends StatelessWidget {
  const FavButton({super.key, required this.on, required this.onTap, this.size = 38});
  final bool on;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: on,
      label: on ? 'Убрать из сохранённых' : 'Сохранить',
      child: Pressable(
        scale: .9,
        child: Material(
          color: Brand.studio,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: SizedBox(
              width: size,
              height: size,
              // Сохранили — закладка «прыгает» и краснеет.
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: Icon(
                  on ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  key: ValueKey(on),
                  size: size * .55,
                  color: on ? Brand.red : Brand.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.selected = false, this.onTap, this.trailing});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : Brand.ink;
    // Выбранный чип плавно темнеет, текст меняется без рывка ширины.
    return Pressable(
      enabled: onTap != null,
      scale: .94,
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? Brand.ink : Brand.studio,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? Brand.ink : Brand.line, width: 1.2),
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Длинное название переносится на вторую строку, а не вылезает за рамку.
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 200),
                    style: BrandText.body(size: 15, weight: selected ? 700 : 500, color: fg),
                    child: Text(label),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 4),
                  Icon(trailing, size: 16, color: selected ? Colors.white : Brand.ink2),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Появление снизу с проявлением — для карточек, которые только что пришли.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child, this.delay = Duration.zero, this.enabled = true});
  final Widget child;
  final Duration delay;
  final bool enabled;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: widget.enabled ? 0 : 1,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _t = Timer(widget.delay, () => mounted ? _c.forward() : null);
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _c.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: a.drive(Tween<Offset>(begin: const Offset(0, .06), end: Offset.zero)),
        child: widget.child,
      ),
    );
  }
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.color = Ui.green, this.bg = Ui.greenSoft, this.icon});
  final String label;
  final Color color;
  final Color bg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(label, style: BrandText.body(size: 13, weight: 700, color: color)),
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.top = 28});
  final String text;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: Text(text, style: BrandText.display(size: 19, weight: 800))),
          ?trailing,
        ],
      ),
    );
  }
}

/// Большой заголовок вкладки: «Поиск», «Объявления», «Профиль».
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ui.pad, 18, 10, 14),
      child: Row(
        children: [
          Expanded(child: Text(text, style: BrandText.display(size: 32, weight: 900))),
          ?action,
        ],
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, required this.onRetry, this.color = Brand.ink2});
  final String message;
  final VoidCallback onRetry;

  /// Цвет текста: на тёмной ленте — белый.
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, size: 40, color: Brand.ink3),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center, style: BrandText.body(size: 16, color: color)),
            const SizedBox(height: 18),
            Btn('Повторить', onPressed: onRetry, kind: BtnKind.outline, expand: false, height: 46),
          ],
        ),
      ),
    );
  }
}

class Loading extends StatelessWidget {
  const Loading({super.key, this.color = Brand.red});
  final Color color;
  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6, color: color)),
  );
}

/// Подпись красного счётчика (как на сайте: больше 9 → «9+»).
String formatBadgeCount(int count) => count > 9 ? '9+' : '$count';

/// Кнопка колокольчика «Уведомления» в шапке экранов с красным счётчиком непрочитанных.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key, required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = count > 0 ? 'Уведомления, новых: $count' : 'Уведомления';
    return Semantics(
      button: true,
      label: label,
      child: IconButton(
        tooltip: 'Уведомления',
        onPressed: onPressed,
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            const Icon(Icons.notifications_none_rounded, color: Brand.ink, size: 28),
            if (count > 0)
              Positioned(
                right: -6,
                top: -4,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: Brand.red,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Brand.studio, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    formatBadgeCount(count),
                    style: BrandText.body(size: 10.5, weight: 800, color: Colors.white).copyWith(height: 1),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Короткое сообщение снизу — тёмная «таблетка», см. [Notice.toast].
void toast(BuildContext context, String text) => Notice.toast(context, text);

/// Нижний лист выбора одного значения.
Future<String?> pickOne(
  BuildContext context, {
  required String title,
  required List<(String label, String value)> options,
  required String current,
}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Brand.studio,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Ui.pad, 0, Ui.pad, 8),
              child: Text(title, style: BrandText.display(size: 20, weight: 800)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: Ui.pad),
                      title: Text(
                        o.$1,
                        style: BrandText.body(size: 16, color: Brand.ink, weight: o.$2 == current ? 700 : 400),
                      ),
                      trailing: o.$2 == current ? const Icon(Icons.check_rounded, color: Brand.red) : null,
                      onTap: () => Navigator.pop(ctx, o.$2),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
