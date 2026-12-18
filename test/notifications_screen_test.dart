import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/screens/notifications_screen.dart';
import 'package:namo_app/ui/kit.dart';

void main() {
  group('formatBadgeCount', () {
    test('показывает число до 9 и 9+ начиная с 10', () {
      expect(formatBadgeCount(1), '1');
      expect(formatBadgeCount(9), '9');
      expect(formatBadgeCount(10), '9+');
      expect(formatBadgeCount(42), '9+');
    });
  });

  testWidgets('NotificationBell скрывает бейдж при 0 и показывает 9+ при >9', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NotificationBell(count: 0, onPressed: () {}))));
    expect(find.text('0'), findsNothing);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NotificationBell(count: 3, onPressed: () {}))));
    expect(find.text('3'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NotificationBell(count: 12, onPressed: () {}))));
    expect(find.text('9+'), findsOneWidget);
  });

  group('formatNotificationStamp', () {
    final now = DateTime(2026, 12, 17, 10, 30);

    test('форматирует сегодня и вчера с временем', () {
      expect(formatNotificationStamp('17.12.2026', '10:15', now: now), 'Сегодня, 17 декабря · 10:15');
      expect(formatNotificationStamp('16.12.2026', '18:40', now: now), 'Вчера, 16 декабря · 18:40');
    });

    test('форматирует более старую дату с годом и временем или без времени', () {
      expect(formatNotificationStamp('15.12.2026', '14:20', now: now), '15 декабря 2026 · 14:20');
      expect(formatNotificationStamp('15.12.2026', '', now: now), '15 декабря 2026');
    });
  });

  testWidgets('дата и время отображаются над карточкой уведомления', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsScreen(
          loader: () async => const [
            NotificationItem(
              text: 'Анкета опубликована. Изменения уже на сайте и в канале NAMO.',
              date: '15.12.2026',
              time: '14:20',
              href: '/p/5',
              isNew: true,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stampFinder = find.text('15 декабря 2026 · 14:20');
    final titleFinder = find.text('Анкета опубликована');
    expect(stampFinder, findsOneWidget);
    expect(titleFinder, findsOneWidget);
    expect(find.text('Новое'), findsOneWidget);

    // Метка времени/даты физически выше заголовка самой карточки.
    expect(tester.getTopLeft(stampFinder).dy, lessThan(tester.getTopLeft(titleFinder).dy));
  });
}
