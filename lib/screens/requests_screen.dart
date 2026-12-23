import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../ui/kit.dart';
import '../ui/request_card.dart';
import 'login_screen.dart';

/// Объявления брендов (/requests) и отклики автора. Откликнуться — бесплатно.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  int _tab = 0;

  /// «Все» и «Мои отклики» листаются вбок — пальцем или нажатием на переключатель.
  final _pages = PageController();

  void _go(int i) {
    setState(() => _tab = i);
    _pages.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  List<BrandRequest>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await NamoApi.requests();
      if (mounted) setState(() => _items = r);
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _reply(BrandRequest r) async {
    if (!Session.instance.loggedIn) {
      final ok = await LoginScreen.show(context, reason: 'Чтобы откликнуться, войдите. Бренд увидит вашу анкету.');
      if (!ok || !mounted) return;
    }
    await Nav.open(context, r.replyUrl, title: 'Отклик: ${r.brand}');
    await Session.instance.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Brand.studio,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageTitle(
              'Объявления',
              action: ListenableBuilder(
                listenable: Session.instance,
                builder: (context, _) => NotificationBell(
                  count: Session.instance.unreadNotes,
                  onPressed: () async {
                    if (await LoginScreen.show(context) && context.mounted) {
                      await Nav.open(context, '/me/notifications', title: 'Уведомления');
                      unawaited(Session.instance.refreshUnread());
                    }
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
              child: _Segmented(labels: const ['Все', 'Мои отклики'], controller: _pages, index: _tab, onChanged: _go),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => setState(() => _tab = i),
                children: [
                  _KeepAlive(child: _all()),
                  _KeepAlive(
                    child: ListenableBuilder(listenable: Session.instance, builder: (context, _) => _mine()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _all() {
    final items = _items;
    if (items == null) {
      return _error != null ? ErrorView(message: _error!, onRetry: _load) : const Loading();
    }
    return RefreshIndicator(
      color: Brand.red,
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(Ui.pad, 14, Ui.pad, 40),
        itemCount: items.length + 1,
        separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : const Divider(height: 36, color: Brand.line),
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                items.isEmpty
                    ? 'Открытых объявлений сейчас нет. Загляните позже.'
                    : 'Выберите объявление и откликнитесь: бренд увидит вашу анкету. Отклик бесплатный, нужна только анкета в каталоге.',
                style: BrandText.body(size: 14.5, color: Brand.ink3),
              ),
            );
          }
          final r = items[i - 1];
          return RequestCard(r: r, onReply: () => _reply(r));
        },
      ),
    );
  }

  Widget _mine() {
    final me = Session.instance.me;
    if (me == null) {
      return _Empty(
        title: 'Ваши отклики',
        text: 'Войдите, чтобы видеть, на какие объявления вы откликнулись и что ответил бренд.',
        button: 'Войти',
        onTap: () => LoginScreen.show(context),
      );
    }
    if (me.replies.isEmpty) {
      return _Empty(
        title: 'Откликов пока нет',
        text: me.isBrand
            ? 'Отклики авторов на ваши объявления — в разделе «Мои объявления».'
            : 'Откликайтесь на объявления во вкладке «Все» — бренд увидит вашу анкету.',
        button: me.isBrand ? 'Мои объявления' : 'Смотреть объявления',
        onTap: () => me.isBrand ? Nav.open(context, '/me/brand/requests', title: 'Мои объявления') : _go(0),
      );
    }
    return RefreshIndicator(
      color: Brand.red,
      onRefresh: Session.instance.refresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(Ui.pad, 18, Ui.pad, 40),
        itemCount: me.replies.length,
        separatorBuilder: (_, _) => const Divider(height: 28, color: Brand.line),
        itemBuilder: (context, i) {
          final r = me.replies[i];
          final good = r.code == 'picked' || r.code == 'published';
          final closed = r.code == 'removed';
          return InkWell(
            onTap: () => Nav.open(context, r.href),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(r.title, style: BrandText.display(size: 18, weight: 800))),
                    Text(r.date, style: BrandText.body(size: 13, color: Brand.ink3)),
                  ],
                ),
                if (r.what.isNotEmpty) ...[const SizedBox(height: 4), Text(r.what, style: BrandText.body(size: 15))],
                if (r.status.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        good
                            ? Icons.check_rounded
                            : (closed ? Icons.info_outline_rounded : Icons.schedule_rounded),
                        size: 18,
                        color: good ? Ui.green : Brand.ink3,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          r.status,
                          style: BrandText.body(
                            size: 14.5,
                            weight: 700,
                            color: good ? Ui.green : (closed ? Brand.ink3 : Brand.ink2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.labels, required this.controller, required this.index, required this.onChanged});
  final List<String> labels;
  final PageController controller;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(Ui.radius)),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth / labels.length;
          return Stack(
            children: [
              // Белая плашка едет за страницей — и при нажатии, и при свайпе пальцем.
              AnimatedBuilder(
                animation: controller,
                builder: (context, child) {
                  final page = controller.hasClients && controller.position.haveDimensions
                      ? (controller.page ?? index.toDouble())
                      : index.toDouble();
                  return Positioned(
                    left: page.clamp(0, labels.length - 1) * w,
                    top: 0,
                    bottom: 0,
                    width: w,
                    child: child!,
                  );
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Brand.studio,
                    borderRadius: BorderRadius.circular(Ui.radius - 3),
                    boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 1))],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(i),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: BrandText.body(size: 16, weight: i == index ? 700 : 500, color: Brand.ink),
                            child: Text(labels[i]),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Список не пересоздаётся при перелистывании: прокрутка и данные остаются на месте.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.text, required this.button, required this.onTap});
  final String title;
  final String text;
  final String button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(title, textAlign: TextAlign.center, style: BrandText.display(size: 22, weight: 800)),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: BrandText.body(size: 15)),
          const SizedBox(height: 20),
          Btn(button, onPressed: onTap, expand: false, height: 48),
        ],
      ),
    );
  }
}
