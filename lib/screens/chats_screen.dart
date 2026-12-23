import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../ui/kit.dart';
import 'chat_screen.dart';
import 'home_shell.dart';
import 'login_screen.dart';

/// Разговоры с брендами и авторами — те же, что в боте NAMO.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  List<ChatRow>? _rows;
  String? _error;
  bool _wasLoggedIn = false;
  int _lastUnread = 0;

  @override
  void initState() {
    super.initState();
    Session.instance.addListener(_onSession);
    _wasLoggedIn = Session.instance.loggedIn;
    _lastUnread = Session.instance.unread;
    _load();
  }

  @override
  void dispose() {
    Session.instance.removeListener(_onSession);
    super.dispose();
  }

  void _onSession() {
    final now = Session.instance.loggedIn;
    final unread = Session.instance.unread;
    if (now != _wasLoggedIn) {
      _wasLoggedIn = now;
      _lastUnread = unread;
      _load();
    } else if (now && unread != _lastUnread && mounted) {
      _lastUnread = unread;
      // пришло новое сообщение — список обновится тихо
      _load(quiet: true);
    }
  }

  Future<void> _load({bool quiet = false}) async {
    if (!Session.instance.loggedIn) {
      if (mounted) setState(() => _rows = null);
      return;
    }
    if (!quiet && mounted) setState(() => _error = null);
    try {
      final r = await NamoApi.chats();
      if (mounted) setState(() => _rows = r);
    } on NeedLogin {
      await Session.instance.refresh();
    } on SiteException catch (e) {
      if (mounted && !quiet) setState(() => _error = e.message);
    }
  }

  Future<void> _open(ChatRow r) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(id: r.id, row: r),
      ),
    );
    await Session.instance.refreshUnread();
    await _load(quiet: true);
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Brand.studio,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageTitle('Чат'),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (!Session.instance.loggedIn) {
      return _Hint(
        title: 'Переписка с брендами и авторами',
        text: 'Войдите — здесь будут все разговоры: и с сайта, и из бота NAMO. Номера и ссылки в переписке скрыты, её видит команда NAMO.',
        button: 'Войти',
        onTap: () => LoginScreen.show(context),
      );
    }
    final rows = _rows;
    if (rows == null) {
      return _error != null ? ErrorView(message: _error!, onRetry: _load) : const Loading();
    }
    if (rows.isEmpty) {
      final brand = Session.instance.me?.isBrand ?? false;
      return _Hint(
        title: 'Разговоров пока нет',
        text: brand
            ? 'Откройте анкету автора и нажмите «Связаться».'
            : 'Когда бренд напишет вам, разговор появится здесь.',
        button: brand ? 'Найти автора' : 'Смотреть объявления',
        onTap: () => HomeShell.go(brand ? 1 : 2),
      );
    }
    return RefreshIndicator(
      color: Brand.red,
      onRefresh: _load,
      child: ListView.separated(
        itemCount: rows.length,
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 86, color: Brand.line),
        itemBuilder: (context, i) {
          final r = rows[i];
          return InkWell(
            onTap: () => _open(r),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Ui.pad, vertical: 12),
              child: Row(
                children: [
                  ClipOval(
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: NetImage(r.photo ?? '', placeholder: initials(r.name)),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: r.name,
                                style: BrandText.body(size: 16.5, weight: 700, color: Brand.ink),
                              ),
                              TextSpan(
                                text: '  ${r.role}',
                                style: BrandText.body(size: 13, color: Brand.ink3),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          r.last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: BrandText.body(
                            size: 14.5,
                            color: r.unread > 0 ? Brand.ink : Brand.ink3,
                            weight: r.unread > 0 ? 600 : 400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(r.when, style: BrandText.body(size: 12.5, color: Brand.ink3)),
                      const SizedBox(height: 6),
                      if (r.unread > 0)
                        Container(
                          constraints: const BoxConstraints(minWidth: 22),
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(11)),
                          alignment: Alignment.center,
                          child: Text(
                            '${r.unread}',
                            style: BrandText.body(size: 12, weight: 800, color: Colors.white).copyWith(height: 1),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.title, required this.text, required this.button, required this.onTap});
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
          const Icon(Icons.forum_outlined, size: 44, color: Brand.ink3),
          const SizedBox(height: 14),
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
