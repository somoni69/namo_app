import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/site_http.dart';
import '../config.dart';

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
  });

  final String src;
  final BoxFit fit;
  final String placeholder;

  /// Картинка доступна только вошедшему (фото в чате): нужен заголовок Cookie.
  final bool auth;
  final String? cookie;
  final Alignment alignment;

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
          final w = c.maxWidth.isFinite ? (c.maxWidth * dpr).round() : null;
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
    return Image.network(
      url,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true,
      headers: {'User-Agent': SiteHttp.instance.userAgent, if (cookie != null && cookie!.isNotEmpty) 'Cookie': cookie!},
      frameBuilder: (context, child, frame, sync) {
        if (sync || frame != null) return child;
        return fallback;
      },
      errorBuilder: (context, error, stack) => fallback,
    );
  }
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '';
  if (parts.length == 1) return parts.first.characters.first.toUpperCase();
  return (parts[0].characters.first + parts[1].characters.first).toUpperCase();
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
    return TextButton(
      onPressed: busy ? null : onPressed,
      style: style,
      child: busy
          ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BrandText.display(size: 16, weight: 700, color: fg),
                  ),
                ),
              ],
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
      child: Material(
        color: Brand.studio,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(width: 46, height: 46, child: Icon(icon, size: 22, color: active ? Brand.red : Brand.ink)),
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
            child: Icon(
              on ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
              size: size * .55,
              color: on ? Brand.red : Brand.ink,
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
    return Material(
      color: selected ? Brand.ink : Brand.studio,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? Brand.ink : Brand.line, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: BrandText.body(
                  size: 15,
                  weight: selected ? 700 : 500,
                  color: selected ? Colors.white : Brand.ink,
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

/// Большой заголовок вкладки: «Поиск», «Заявки», «Профиль».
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
  const ErrorView({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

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
            Text(message, textAlign: TextAlign.center, style: BrandText.body(size: 16)),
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

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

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
