import 'package:material_ui/material_ui.dart';

import 'api/site_http.dart';
import 'page/site_page.dart';
import 'pay/pay_flow.dart';
import 'screens/add_kind_screen.dart';
import 'screens/author_screen.dart';
import 'screens/calendar_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/compare_screen.dart';
import 'screens/first_message_screen.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/my_profile_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/saved_screen.dart';
import 'screens/support_screen.dart';
import 'ui/kit.dart';
import 'web/external.dart';
import 'web/link_policy.dart';

/// Куда ведёт адрес: нативный экран, вкладка, нативная страница сайта
/// или внешнее приложение. WebView в приложении нет.
abstract final class Nav {
  static Uri _abs(String target) => SiteHttp.instance.resolve(target);

  /// Отдельный нативный экран для адреса namo.tj, если он есть.
  static Widget? nativeFor(Uri u) {
    if (!LinkPolicy.isInternal(u)) return null;
    final path = u.path;
    final p = RegExp(r'^/p/(\d+)/?$').firstMatch(path);
    if (p != null) return AuthorScreen(id: p.group(1)!);
    final c = RegExp(r'^/me/chats/(\d+)/?$').firstMatch(path);
    if (c != null) return ChatScreen(id: int.parse(c.group(1)!), proposeDay: u.queryParameters['day']);
    final n = RegExp(r'^/chat/new/(\d+)/?$').firstMatch(path);
    if (n != null) return FirstMessageScreen(subId: n.group(1)!, pk: u.queryParameters['pk'], day: u.queryParameters['day']);
    // Правка своей анкеты: страница кабинета и форма сайта /add/<вид>?edit=<id>.
    if (path == '/me/creator/profile' ||
        (RegExp(r'^/add/(model|blogger|smm|pro)$').hasMatch(path) && u.queryParameters['edit'] != null)) {
      return MyProfileScreen(query: u.queryParameters);
    }
    if (path == '/favorites') return const SavedScreen();
    if (path == '/compare' || path == '/compare/') {
      return CompareScreen(
        ids: u.queryParameters['ids'] ?? '',
        initialCards: u.queryParameters['view'] == 'cards',
      );
    }
    if (path == '/add' || path == '/add/') return AddKindScreen(reply: u.queryParameters['reply']);
    if (path == '/support') return const SupportScreen();
    if (path == '/me/creator/calendar') return const CalendarScreen();
    if (path == '/me/notifications') return const NotificationsScreen();
    return null;
  }

  /// Вкладка нижнего меню для адреса: /catalog → Поиск, /requests → Объявления…
  static int? tabFor(Uri u) {
    if (!LinkPolicy.isInternal(u)) return null;
    return switch (u.path) {
      '/' || '' || '/app' => 0, // /app — «скачать приложение»: мы уже в нём
      '/catalog' => 1,
      '/requests' => 2,
      '/me/chats' => 3,
      '/me' || '/me/creator' || '/me/brand' => 4,
      _ => null,
    };
  }

  /// Открыть адрес сайта (относительный или полный) или внешнюю ссылку.
  static Future<void> open(BuildContext context, String target, {String? title}) async {
    final u = _abs(target);
    if (!SiteHttp.isSite(u)) {
      final ok = await External.open(u);
      if (!ok && context.mounted) toast(context, 'Не удалось открыть ссылку');
      return;
    }
    final path = u.path;
    // Оплата по ссылке (из уведомления или бота): SmartPay в браузере, приложение ждёт ответа сайта.
    final pay = RegExp(r'^/pay/([A-Za-z0-9_-]{20,64})(/go)?$').firstMatch(path);
    if (pay != null) {
      await PayFlow.openToken(context, pay.group(1)!);
      return;
    }
    if (path.endsWith('.pdf') || path.endsWith('.csv')) {
      toast(context, 'Скачиваем файл…');
      final err = await External.downloadAndShare(u);
      if (err != null && context.mounted) toast(context, err);
      return;
    }
    // Instagram подтверждает подключение в браузере, где открыт сайт: без WebView — только в браузере.
    if (path.startsWith('/ig/')) {
      await External.openInBrowser(u);
      return;
    }
    final screen = nativeFor(u);
    if (screen != null) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
      return;
    }
    final tab = tabFor(u);
    if (tab != null && HomeShell.go(tab, popToRoot: context)) return;
    if (path == '/login') {
      await LoginScreen.show(context);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SitePageScreen(url: u, title: title)),
    );
  }
}
