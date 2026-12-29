import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/api/namo_api.dart';
import 'package:namo_app/screens/chat_screen.dart';

void main() {
  // Отдельный файл: хранилище cookie одно на процесс, и запросы чата должны жить во времени этого теста.
  testWidgets('меню чата: «Продолжить в Telegram» есть у всех, кроме проверяющего в демо-мире', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async {
        await Future<void>.delayed(const Duration(seconds: 5));
        return null;
      },
    );
    Session.instance.me = Me(
      role: 'brand', name: 'Тест', status: '', statusCode: '', photo: null, profileUrl: null, //
      kpis: const [], tips: const [], replies: const [], payTop: null, hasProfile: false,
    );
    addTearDown(() {
      Session.instance.demo = false;
      Session.instance.me = null;
    });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(id: 1)));
    for (final demo in [false, true]) {
      Session.instance.demo = demo;
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Завершить разговор'), findsOneWidget);
      expect(find.text('Продолжить в Telegram'), demo ? findsNothing : findsOneWidget);
      await tester.tapAt(const Offset(5, 590)); // закрываем меню
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 60));
  });
}
