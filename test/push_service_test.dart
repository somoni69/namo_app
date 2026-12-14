import 'package:flutter_test/flutter_test.dart';
import 'package:namo_app/push/push_service.dart';

void main() {
  group('PushService.resolveNotificationUrl', () {
    test('разбирает относительный путь в URL сайта', () {
      final uri = PushService.resolveNotificationUrl({'url': '/me/brand/requests'});
      expect(uri, Uri.parse('https://namo.tj/me/brand/requests'));
    });

    test('принимает полный URL своего домена и нормализует хост', () {
      final uri = PushService.resolveNotificationUrl({
        'url': 'https://www.namo.tj/me/creator?tab=replies',
      });
      expect(uri, Uri.parse('https://namo.tj/me/creator?tab=replies'));
    });

    test('отбрасывает чужие домены и опасные схемы', () {
      expect(PushService.resolveNotificationUrl({'url': 'https://evil.com/phish'}), isNull);
      expect(PushService.resolveNotificationUrl({'url': 'javascript:alert(1)'}), isNull);
      expect(PushService.resolveNotificationUrl({'url': ''}), isNull);
      expect(PushService.resolveNotificationUrl({}), isNull);
    });

    test('отбрасывает заблокированные платёжные пути', () {
      expect(PushService.resolveNotificationUrl({'url': '/pay/abc123'}), isNull);
      expect(
        PushService.resolveNotificationUrl({'url': 'https://namo.tj/pay/top'}),
        isNull,
      );
    });
  });
}
