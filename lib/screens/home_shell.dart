import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/namo_api.dart';
import '../config.dart';
import '../nav.dart';
import '../push/push_service.dart';
import '../ui/kit.dart';
import 'chats_screen.dart';
import 'feed_screen.dart';
import 'profile_screen.dart';
import 'requests_screen.dart';
import 'search_screen.dart';

/// Главный экран: пять вкладок из макета.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.initialLink, this.incomingLinks});

  /// Приложение открыли по ссылке namo.tj или нажатием на push.
  final Uri? initialLink;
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

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;
  final _built = <int>{0};
  StreamSubscription<Uri>? _links;
  StreamSubscription<ForegroundPush>? _push;
  DateTime? _lastBack;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _links = widget.incomingLinks?.listen(_openLink);
    _push = PushService.instance.onForegroundMessage.listen(_onPush);
    final first = widget.initialLink;
    if (first != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openLink(first));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _links?.cancel();
    _push?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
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
    final text = [p.title, p.body].where((s) => s.isNotEmpty).join('\n');
    if (text.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: p.url == null
              ? null
              : SnackBarAction(label: 'Открыть', textColor: Colors.white, onPressed: () => _openLink(p.url!)),
        ),
      );
  }

  void _select(int i) {
    if (!mounted) return;
    if (i == _tab) {
      HapticFeedback.selectionClick();
      return;
    }
    setState(() {
      _tab = i;
      _built.add(i);
    });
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
      const FeedScreen(),
      const SearchScreen(),
      const RequestsScreen(),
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
          body: IndexedStack(
            index: _tab,
            children: [
              for (var i = 0; i < pages.length; i++)
                _built.contains(i) ? TickerMode(enabled: i == _tab, child: pages[i]) : const SizedBox.shrink(),
            ],
          ),
          bottomNavigationBar: ListenableBuilder(
            listenable: Session.instance,
            builder: (context, _) =>
                _BottomBar(index: _tab, dark: dark, unread: Session.instance.unread, onTap: _select),
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.dark, required this.unread, required this.onTap});

  final int index;
  final bool dark;
  final int unread;
  final ValueChanged<int> onTap;

  static const _items = [
    (Icons.crop_portrait_rounded, Icons.crop_portrait_rounded, 'Лента'),
    (Icons.search_rounded, Icons.search_rounded, 'Поиск'),
    (Icons.description_outlined, Icons.description_rounded, 'Заявки'),
    (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'Чат'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Профиль'),
  ];

  @override
  Widget build(BuildContext context) {
    final bg = dark ? Brand.ink : Brand.studio;
    final idle = dark ? const Color(0xFF8E8E93) : Brand.ink3;
    final on = dark ? Colors.white : Brand.red;
    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: dark ? const Color(0xFF222224) : Brand.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    label: _items[i].$3 + (i == 3 && unread > 0 ? ', новых: $unread' : ''),
                    excludeSemantics: true,
                    child: InkResponse(
                      onTap: () => onTap(i),
                      radius: 36,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(i == index ? _items[i].$2 : _items[i].$1, size: 26, color: i == index ? on : idle),
                              if (i == 3 && unread > 0)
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
                                      border: Border.all(color: bg, width: 1.5),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      unread > 99 ? '99+' : '$unread',
                                      style: BrandText.body(
                                        size: 10.5,
                                        weight: 800,
                                        color: Colors.white,
                                      ).copyWith(height: 1),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _items[i].$3,
                            style: BrandText.body(
                              size: 12,
                              weight: i == index ? 700 : 500,
                              color: i == index ? on : idle,
                            ).copyWith(height: 1.1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
