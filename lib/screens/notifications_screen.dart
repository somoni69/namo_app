import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart' show SiteException;
import '../config.dart';
import '../nav.dart';
import '../ui/kit.dart';
import 'login_screen.dart';

/// Уведомления кабинета: лента событий карточками. Настройки — отдельный экран в профиле.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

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
      final r = await NamoApi.notifications();
      if (mounted) setState(() => _items = r);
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
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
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
                        padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 40),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, i) => Appear(
                          delay: Duration(milliseconds: 40 * i.clamp(0, 8)),
                          child: _Card(n: items[i]),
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
  if (t.contains('опубликован')) return (Icons.check_circle_outline_rounded, Ui.green, Ui.greenSoft);
  if (t.contains('сообщ') || t.contains('чат') || t.contains('написал')) {
    return (Icons.chat_bubble_outline_rounded, Brand.ink, Brand.sheet);
  }
  if (t.contains('отклик')) return (Icons.waving_hand_outlined, Brand.ink, Brand.sheet);
  if (t.contains('контакт')) return (Icons.mail_outline_rounded, Brand.ink, Brand.sheet);
  if (t.contains('запрос') || t.contains('договор')) return (Icons.handshake_outlined, Brand.ink, Brand.sheet);
  if (t.contains('отзыв')) return (Icons.star_outline_rounded, Brand.ink, Brand.sheet);
  if (t.contains('топ')) return (Icons.trending_up_rounded, Brand.red, Ui.redSoft);
  return (Icons.notifications_none_rounded, Brand.ink, Brand.sheet);
}

class _Card extends StatelessWidget {
  const _Card({required this.n});
  final NotificationItem n;

  @override
  Widget build(BuildContext context) {
    // «Анкета опубликована. Ваша анкета на сайте…» — первая фраза заголовком, остальное ниже.
    final dot = n.text.indexOf('. ');
    final title = dot > 0 && dot < 60 ? n.text.substring(0, dot) : n.text;
    final rest = dot > 0 && dot < 60 ? n.text.substring(dot + 2).trim() : '';
    final (icon, fg, bg) = _iconFor(n.text);
    return Pressable(
      scale: .98,
      child: Material(
        color: n.isNew ? const Color(0xFFFFF7F8) : Brand.studio,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: n.href.isEmpty ? null : () => Nav.open(context, n.href),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: n.isNew ? const Color(0xFFF3C9D1) : Brand.line),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: fg, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(title, style: BrandText.display(size: 15.5, weight: 800).copyWith(height: 1.25)),
                          ),
                          if (n.isNew)
                            Container(
                              margin: const EdgeInsets.only(left: 8, top: 5),
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(color: Brand.red, shape: BoxShape.circle),
                            ),
                        ],
                      ),
                      if (rest.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(rest, style: BrandText.body(size: 14.5, color: Brand.ink2).copyWith(height: 1.3)),
                      ],
                      if (n.date.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(n.date, style: BrandText.body(size: 13, color: Brand.ink3)),
                      ],
                    ],
                  ),
                ),
                if (n.href.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 9),
                    child: Icon(Icons.chevron_right_rounded, color: Brand.ink3),
                  ),
              ],
            ),
          ),
        ),
      ),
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
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(20)),
            child: const Icon(Icons.notifications_none_rounded, size: 32, color: Brand.ink2),
          ),
          const SizedBox(height: 16),
          Text('Уведомлений пока нет', style: BrandText.display(size: 20, weight: 800)),
          const SizedBox(height: 8),
          Text(
            'Здесь появятся решения модератора, запросы и отзывы.',
            textAlign: TextAlign.center,
            style: BrandText.body(size: 15),
          ),
        ],
      ),
    );
  }
}
