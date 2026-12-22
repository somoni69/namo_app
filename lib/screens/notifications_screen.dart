import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart' show SiteException;
import '../config.dart';
import '../nav.dart';
import '../ui/kit.dart';
import 'login_screen.dart';

const _bgCanvas = Color(0xFFF7F6F4);

const _monthsRu = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

/// Форматирует подпись даты и времени над карточкой уведомления:
/// «Сегодня, 17 декабря · 10:30», «Вчера, 16 декабря · 18:45», «15 декабря 2026 · 14:20».
/// Если сервер отдал только дату без времени, выводится только человекочитаемая дата.
String formatNotificationStamp(String date, String time, {DateTime? now}) {
  final d = date.trim();
  final t = time.trim();
  final dateLabel = _formatDateLabel(d, now ?? DateTime.now());
  if (dateLabel.isNotEmpty && t.isNotEmpty) return '$dateLabel · $t';
  if (dateLabel.isNotEmpty) return dateLabel;
  return t;
}

String _formatDateLabel(String raw, DateTime now) {
  final m = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(raw);
  if (m == null) return raw;
  final day = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final year = int.parse(m.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return raw;

  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(year, month, day);
  final diff = today.difference(target).inDays;
  final monthName = _monthsRu[month - 1];

  if (diff == 0) return 'Сегодня, $day $monthName';
  if (diff == 1) return 'Вчера, $day $monthName';
  return '$day $monthName $year';
}

/// Уведомления кабинета: лента событий карточками. Настройки — отдельный экран в профиле.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.loader});

  final Future<List<NotificationItem>> Function()? loader;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<NotificationItem>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final load = widget.loader ?? NamoApi.notifications;
      final r = await load();
      if (mounted) setState(() => _items = r);
      // Открытие /me/notifications ставит cookie nseen на сервере — сразу сбрасываем бейдж уведомлений.
      if (widget.loader == null) unawaited(Session.instance.refreshUnread());
    } on NeedLogin {
      if (!mounted) return;
      if (await LoginScreen.show(context, reason: 'Войдите, чтобы видеть уведомления') && mounted) {
        await _load();
      } else if (mounted) {
        Navigator.of(context).maybePop();
      }
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: _bgCanvas,
      appBar: AppBar(
        backgroundColor: _bgCanvas,
        surfaceTintColor: _bgCanvas,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'Назад',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text('Уведомления', style: BrandText.display(size: 22, weight: 800)),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: items == null
            ? (_error != null
                  ? ErrorView(key: const ValueKey('err'), message: _error!, onRetry: _load)
                  : const Loading(key: ValueKey('wait')))
            : RefreshIndicator(
                key: const ValueKey('list'),
                color: Brand.red,
                onRefresh: _load,
                child: items.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [_Empty()],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(Ui.pad, 10, Ui.pad, 40),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 16),
                        itemBuilder: (context, i) => Appear(
                          delay: Duration(milliseconds: 40 * i.clamp(0, 8)),
                          child: _NotificationTile(n: items[i]),
                        ),
                      ),
              ),
      ),
    );
  }
}

/// Значок события — по смыслу текста (сайт присылает эмодзи, у нас свои иконки).
(IconData, Color, Color) _iconFor(String text) {
  final t = text.toLowerCase();
  if (t.contains('не прошл') || t.contains('отклон') || t.contains('не передан')) {
    return (Icons.error_outline_rounded, Brand.red, Ui.redSoft);
  }
  if (t.contains('оплатите') ||
      t.contains('ждёт оплаты') ||
      t.contains('срок закончился') ||
      t.contains('скоро закончится')) {
    return (Icons.payments_outlined, Brand.red, Ui.redSoft);
  }
  if (t.contains('опубликован')) return (Icons.check_circle_outline_rounded, Ui.green, Ui.greenSoft);
  if (t.contains('сообщ') || t.contains('чат') || t.contains('написал')) {
    return (Icons.forum_outlined, Brand.ink, Brand.sheet);
  }
  if (t.contains('отклик')) return (Icons.waving_hand_outlined, Brand.ink, Brand.sheet);
  if (t.contains('контакт')) return (Icons.mail_outline_rounded, Brand.ink, Brand.sheet);
  if (t.contains('запрос') || t.contains('договор')) return (Icons.handshake_outlined, Brand.ink, Brand.sheet);
  if (t.contains('отзыв')) return (Icons.star_outline_rounded, Brand.ink, Brand.sheet);
  if (t.contains('топ')) return (Icons.trending_up_rounded, Brand.red, Ui.redSoft);
  return (Icons.notifications_none_rounded, Brand.ink, Brand.sheet);
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.n});
  final NotificationItem n;

  @override
  Widget build(BuildContext context) {
    // «Анкета опубликована. Ваша анкета на сайте…» — первая фраза заголовком, остальное ниже.
    final dot = n.text.indexOf('. ');
    final title = dot > 0 && dot < 60 ? n.text.substring(0, dot) : n.text;
    final rest = dot > 0 && dot < 60 ? n.text.substring(dot + 2).trim() : '';
    final (icon, fg, bg) = _iconFor(n.text);
    final stamp = formatNotificationStamp(n.date, n.time);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stamp.isNotEmpty || n.isNew)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
            child: Row(
              children: [
                if (stamp.isNotEmpty) ...[
                  const Icon(Icons.schedule_rounded, size: 13.5, color: Brand.ink3),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      stamp,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BrandText.body(size: 12.5, weight: 600, color: Brand.ink3).copyWith(height: 1.2),
                    ),
                  ),
                ] else
                  const Spacer(),
                if (n.isNew)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Ui.redSoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(color: Brand.red, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Новое',
                          style: BrandText.body(size: 11.5, weight: 700, color: Brand.red).copyWith(height: 1.1),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Pressable(
          scale: .985,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0B0B0B0C),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: n.isNew ? const Color(0xFFFFFCFC) : Brand.studio,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: n.href.isEmpty ? null : () => Nav.open(context, n.href),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: n.isNew ? const Color(0xFFF1C6CE) : const Color(0xFFEBE9E5),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: fg.withValues(alpha: 0.14)),
                        ),
                        child: Icon(icon, color: fg, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: BrandText.display(size: 16, weight: 800, color: Brand.ink).copyWith(height: 1.25),
                            ),
                            if (rest.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                rest,
                                style: BrandText.body(size: 14.5, color: Brand.ink2).copyWith(height: 1.4),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (n.href.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(color: Brand.sheet, shape: BoxShape.circle),
                          alignment: Alignment.center,
                          child: const Icon(Icons.chevron_right_rounded, size: 18, color: Brand.ink2),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 100, 32, 32),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: Brand.studio,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFEBE9E5)),
              boxShadow: const [
                BoxShadow(color: Color(0x0A0B0B0C), blurRadius: 12, offset: Offset(0, 4)),
              ],
            ),
            child: const Icon(Icons.notifications_none_rounded, size: 32, color: Brand.ink2),
          ),
          const SizedBox(height: 18),
          Text('Уведомлений пока нет', style: BrandText.display(size: 20, weight: 800)),
          const SizedBox(height: 8),
          Text(
            'Здесь появятся решения модератора, запросы и отзывы.',
            textAlign: TextAlign.center,
            style: BrandText.body(size: 15, color: Brand.ink3),
          ),
        ],
      ),
    );
  }
}
