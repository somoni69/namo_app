import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/cookie_store.dart';
import 'package:namo_app/api/namo_api.dart';
import 'package:namo_app/nav.dart';
import 'package:namo_app/screens/chat_screen.dart';
import 'package:namo_app/screens/login_screen.dart';

void main() {
  test('демо-мир проверяющих: вход и выход видны по cookie сайта, списки обновляются', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final s = Session.instance;
    await s.refresh();
    expect((s.demo, s.world), (false, 0));

    await CookieStore.instance.store([Cookie.fromSetCookieValue('tb_demo=1.abc; Path=/; Max-Age=2592000; HttpOnly; SameSite=lax; Secure')]);
    await s.refresh();
    expect((s.demo, s.world), (true, 1));
    await s.refresh();
    expect(s.world, 1);

    // Выход и вход в свой аккаунт: сайт гасит cookie.
    await CookieStore.instance.store([Cookie.fromSetCookieValue('tb_demo=; Path=/; Max-Age=0; HttpOnly; SameSite=lax; Secure')]);
    await s.refresh();
    expect((s.demo, s.world), (false, 2));
  });

  test('namo.tj/app внутри приложения — лента', () {
    expect(Nav.tabFor(Uri.parse('https://namo.tj/app')), 0);
  });

  testWidgets('чат без входа: сначала экран входа, без ошибок построения', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(id: 1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
