import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/api/namo_api.dart';
import 'package:namo_app/screens/chat_screen.dart';

void main() {
  testWidgets('чат закрыли до ответа сайта: опрос не остаётся работать', (tester) async {
    // Хранилище cookie отвечает с задержкой — первый запрос чата гарантированно не успевает.
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      return null;
    });
    Session.instance.me = Me(
      role: 'brand',
      name: 'Тест',
      status: '',
      statusCode: '',
      photo: null,
      profileUrl: null,
      kpis: const [],
      tips: const [],
      replies: const [],
      payTop: null,
      hasProfile: false,
    );
    addTearDown(() => Session.instance.me = null);

    await tester.pumpWidget(const MaterialApp(home: ChatScreen(id: 1)));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 30));
    // Незакрытый Timer.periodic после dispose тест сам считает ошибкой.
  });
}
