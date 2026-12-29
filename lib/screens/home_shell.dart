import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/namo_api.dart';
import '../config.dart';
import '../nav.dart';
import '../push/push_service.dart';
import '../ui/kit.dart';
import '../ui/notice.dart';
import 'chats_screen.dart';
import 'feed_screen.dart';
import 'profile_screen.dart';
import 'requests_screen.dart';
import 'search_screen.dart';

/// Главный экран: пять вкладок из макета.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.initialLink, this.incomingLinks});

  /// Приложение открыли по ссылке namo.tj или нажатием на push.
  /// Ответ приходит чуть позже первого кадра: Firebase запускается в фоне.
  final Future<Uri?>? initialLink;
  final Stream<Uri>? incomingLinks;

  static final _key = GlobalKey<_HomeShellState>();
  static GlobalKey get navKey => _key;

  /// Переключить вкладку (и закрыть открытые поверх экраны). false — главного экрана нет.
  static bool go(int tab, {BuildContext? popToRoot}) {
    final s = _key.currentState;
    if (s == null) return false;
    if (popToRoot != null) Navigator.of(popToRoot).popUntil((r) => r.isFirst);
    s._select(tab);
    return true;
  }

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _tab = 0;

  /// Смена вкладки: новая вкладка быстро проявляется и чуть приподнимается, без рывка.
  late final _tabIn = AnimationController(vsync: this, duration: const Duration(milliseconds: 220), value: 1);
  final _built = <int>{0};
  var _feed = GlobalKey<FeedScreenState>();
  int _world = Session.instance.world;
  StreamSubscription<Uri>? _links;
  StreamSubscription<ForegroundPush>? _push;
  DateTime? _lastBack;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Session.instance.addListener(_onSession);
    _links = widget.incomingLinks?.listen(_openLink);
    _push = PushService.instance.onForegroundMessage.listen(_onPush);
    unawaited(_openInitial());
  }

  /// Вошёл или вышел проверяющий: в демо-мире другие авторы и объявления, прежние списки не откроются.
  void _onSession() {
    if (!mounted || _world == Session.instance.world) return;
    setState(() {
      _world = Session.instance.world;
      _feed = GlobalKey<FeedScreenState>();
    });
  }

  Future<void> _openInitial() async {
    final link = await widget.initialLink;
    if (link == null) return;
    // Кабинет и чаты: сначала узнаём, вошёл ли человек, иначе вошедшему показали бы форму входа.
    if (link.path.startsWith('/me')) {
      await Session.instance.ready.timeout(const Duration(seconds: 6), onTimeout: () {});
    }
    await WidgetsBinding.instance.endOfFrame;
    _openLink(link);
  }

  @override
  void dispose() {
    _tabIn.dispose();
    WidgetsBinding.instance.removeObserver(this);
    Session.instance.removeListener(_onSession);
    _links?.cancel();
    _push?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) Session.instance.setActive(false);
    if (state == AppLifecycleState.resumed) {
      Session.instance.setActive(true);
      unawaited(Session.instance.refreshUnread());
      unawaited(PushService.instance.syncWithSession());
    }
  }

  void _openLink(Uri u) {
    if (!mounted) return;
    final path = u.path;
    if (path.isEmpty || path == '/') return;
    Nav.open(context, u.toString());
  }

  void _onPush(ForegroundPush p) {
    if (!mounted) return;
    unawaited(Session.instance.refreshUnread());
    if (p.title.isEmpty && p.body.isEmpty) return;
    final url = p.url;
    final inChat = url != null && url.path.startsWith('/me/chats');
    // Сделка (deal) тоже ведёт в чат, но на неё не «отвечают», а открывают и подтверждают.
    final chat = inChat && p.type != 'deal';
    Notice.show(
      context,
      title: p.title,
      body: p.body,
      kind: chat ? NoticeKind.chat : NoticeKind.namo,
      action: url == null ? null : (chat ? 'Ответить' : 'Открыть'),
      onTap: url == null ? null : () => _openLink(url),
    );
  }

  void _select(int i) {
    if (!mounted) return;
    if (i == _tab) {
      HapticFeedback.selectionClick();
      if (i == 0) _feed.currentState?.toTop();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _tab = i;
      _built.add(i);
    });
    _tabIn.forward(from: 0);
    if (i == 3 || i == 4) unawaited(Session.instance.refreshUnread());
  }

  void _back() {
    if (_tab != 0) {
      _select(0);
      return;
    }
    final now = DateTime.now();
    if (_lastBack == null || now.difference(_lastBack!) > const Duration(seconds: 2)) {
      _lastBack = now;
      toast(context, 'Нажмите «Назад» ещё раз, чтобы выйти');
      return;
    }
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final dark = _tab == 0;
    final pages = <Widget>[
      FeedScreen(key: _feed),
      SearchScreen(key: ValueKey('search$_world')),
      RequestsScreen(key: ValueKey('requests$_world')),
      const ChatsScreen(),
      const ProfileScreen(),
    ];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? Ui.darkBars : Ui.lightBars,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: dark ? Brand.ink : Brand.studio,
          body: _TabFade(
            animation: _tabIn,
            child: IndexedStack(
              index: _tab,
              children: [
                for (var i = 0; i < pages.length; i++)
                  _built.contains(i) ? TickerMode(enabled: i == _tab, child: pages[i]) : const SizedBox.shrink(),
              ],
            ),
          ),
          bottomNavigationBar: ListenableBuilder(
            listenable: Session.instance,
            builder: (context, _) => _BottomBar(
              index: _tab,
              dark: dark,
              unread: Session.instance.unread,
              unreadNotes: Session.instance.unreadNotes,
              onTap: _select,
            ),
          ),
        ),
      ),
    );
  }
}

class _TabFade extends StatelessWidget {
  const _TabFade({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // drive, а не CurvedAnimation: та при каждой перерисовке оставляла бы слушателя на контроллере.
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: curved.drive(Tween<double>(begin: .2, end: 1)),
      child: SlideTransition(
        position: curved.drive(Tween<Offset>(begin: const Offset(0, .012), end: Offset.zero)),
        child: child,
      ),
    );
  }
}

/// Нижнее меню «expanding label»: у вкладок только иконки, выбранная раскрывается в плашку с подписью.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.index,
    required this.dark,
    required this.unread,
    required this.unreadNotes,
    required this.onTap,
  });

  final int index;
  final bool dark;
  final int unread;
  final int unreadNotes;
  final ValueChanged<int> onTap;

  /// Иконки по смыслу вкладок: контур в покое, заливка у выбранной.
  static const _items = [
    (Icons.amp_stories_outlined, Icons.amp_stories_rounded, 'Лента'), // листаемые анкеты авторов
    (Icons.person_search_outlined, Icons.person_search_rounded, 'Поиск'), // поиск авторов в каталоге
    (Icons.fact_check_outlined, Icons.fact_check_rounded, 'Объявления'), // список заданий от брендов
    (Icons.forum_outlined, Icons.forum_rounded, 'Чат'), // переписка бренда и автора
    (Icons.account_circle_outlined, Icons.account_circle_rounded, 'Профиль'),
  ];

  @override
  Widget build(BuildContext context) {
    final bg = dark ? Brand.ink : Brand.studio;
    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: dark ? const Color(0xFF222224) : Brand.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < _items.length; i++)
                  // Выбранной вкладке — всё свободное место: длинная подпись («Объявления») на узком
                  // экране или с крупным шрифтом уменьшится, а не вылезет за край.
                  Flexible(
                    flex: i == index ? 1 : 0,
                    child: _Tab(
                      icon: i == index ? _items[i].$2 : _items[i].$1,
                      label: _items[i].$3,
                      selected: i == index,
                      dark: dark,
                      // Цифры раздельно без двойного счёта (как в шапке сайта):
                      // на «Чате» — только сообщения, на «Профиле» — только уведомления.
                      badge: i == 3 ? unread : (i == 4 ? unreadNotes : 0),
                      badgeNoun: i == 3 ? 'новых сообщений' : 'новых уведомлений',
                      bg: bg,
                      onTap: () => onTap(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.dark,
    required this.badge,
    required this.badgeNoun,
    required this.bg,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool dark;
  final int badge;
  final String badgeNoun;
  final Color bg;
  final VoidCallback onTap;

  static const _time = Duration(milliseconds: 280);

  @override
  Widget build(BuildContext context) {
    final idle = dark ? const Color(0xFF8E8E93) : Brand.ink3;
    final on = dark ? Colors.white : Brand.red;
    final pill = dark ? const Color(0x24FFFFFF) : Ui.redSoft;
    return Semantics(
      selected: selected,
      button: true,
      label: label + (badge > 0 ? ', $badgeNoun: $badge' : ''),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: _time,
          curve: Curves.easeOutCubic,
          height: 44,
          padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 380 ? (selected ? 12 : 9) : (selected ? 16 : 14)),
          decoration: BoxDecoration(
            color: selected ? pill : pill.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: selected ? on : idle),
                    duration: _time,
                    builder: (context, c, _) => Icon(icon, size: 26, color: c),
                  ),
                  if (badge > 0)
                    Positioned(
                      right: -9,
                      top: -6,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 18),
                        height: 18,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: Brand.red,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: selected ? pill : bg, width: 1.5),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          formatBadgeCount(badge),
                          style: BrandText.body(size: 10.5, weight: 800, color: Colors.white).copyWith(height: 1),
                        ),
                      ),
                    ),
                ],
              ),
              // Подпись выезжает вместе с плашкой и проявляется.
              Flexible(child: ClipRect(
                child: AnimatedSize(
                  duration: _time,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.centerLeft,
                  child: AnimatedOpacity(
                    duration: _time,
                    opacity: selected ? 1 : 0,
                    child: selected
                        ? Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                softWrap: false,
                                style: BrandText.body(size: 14, weight: 700, color: on).copyWith(height: 1.1),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              )),
            ],
          ),
        ),
      ),
    );
  }
}
