import 'package:flutter_test/flutter_test.dart';
import 'package:namo_app/web/link_policy.dart';

LinkTarget c(String url) => LinkPolicy.classify(Uri.parse(url));

void main() {
  group('classify: внутри приложения', () {
    test('свои домены', () {
      expect(c('https://namo.tj/'), LinkTarget.inApp);
      expect(c('https://namo.tj/p/12?x=1'), LinkTarget.inApp);
      expect(c('https://www.namo.tj/catalog'), LinkTarget.inApp);
      expect(c('https://tntboard.net/login'), LinkTarget.inApp);
      expect(c('https://www.tntboard.net/'), LinkTarget.inApp);
      expect(c('HTTPS://NAMO.TJ/me'), LinkTarget.inApp);
    });

    test('оплата как на сайте: SmartPay и /pay/ открываются в приложении', () {
      expect(c('https://smartpay.tj/pay/abc'), LinkTarget.inApp);
      expect(c('https://checkout.smartpay.tj/invoice/123'), LinkTarget.inApp);
      expect(c('https://api.pay.smartpay.tj/x'), LinkTarget.inApp);
      expect(c('https://namo.tj/pay/tok123'), LinkTarget.inApp);
      expect(c('https://namo.tj/pay/done?k=top'), LinkTarget.inApp);
      expect(c('https://www.namo.tj/PAY/x'), LinkTarget.inApp);
      expect(c('https://tntboard.net/pay/x'), LinkTarget.inApp);
      expect(c('https://notsmartpay.tj/'), LinkTarget.external);
      expect(c('https://namo.tj/payments-info'), LinkTarget.inApp);
      expect(c('https://namo.tj/p/12'), LinkTarget.inApp);
      expect(c('https://example.com/pay/x'), LinkTarget.external);
    });

    test('OAuth Instagram', () {
      expect(c('https://www.instagram.com/oauth/authorize?client_id=1&redirect_uri=x'), LinkTarget.inApp);
      expect(c('https://api.instagram.com/oauth/authorize?client_id=1'), LinkTarget.inApp);
      expect(c('https://www.instagram.com/accounts/login/?next=%2Foauth%2Fauthorize'), LinkTarget.inApp);
    });

    test('профиль Instagram — в приложение Instagram', () {
      expect(c('https://instagram.com/somebody'), LinkTarget.external);
      expect(c('https://www.instagram.com/p/ABC123/'), LinkTarget.external);
    });

    test('служебные схемы', () {
      expect(c('about:blank'), LinkTarget.inApp);
      expect(c('blob:https://namo.tj/1b2c-3d'), LinkTarget.inApp);
      expect(c('data:text/plain,hi'), LinkTarget.inApp);
    });
  });

  group('classify: наружу', () {
    test('Telegram', () {
      expect(c('https://t.me/namotj_bot?start=x'), LinkTarget.external);
      expect(c('https://telegram.me/namotj_bot'), LinkTarget.external);
      expect(c('tg://resolve?domain=namotj_bot&start=login_abc'), LinkTarget.external);
    });

    test('прочие схемы', () {
      expect(c('mailto:hi@namo.tj'), LinkTarget.external);
      expect(c('tel:+992900000000'), LinkTarget.external);
      expect(c('intent://resolve?domain=x#Intent;scheme=tg;package=org.telegram.messenger;end'),
          LinkTarget.external);
    });

    test('чужие сайты', () {
      expect(c('https://webrand.tj'), LinkTarget.external);
      expect(c('https://www.tiktok.com/@nick'), LinkTarget.external);
    });
  });

  group('isInternal', () {
    test('только свои домены', () {
      expect(LinkPolicy.isInternal(Uri.parse('https://namo.tj/kit/1.pdf')), isTrue);
      expect(LinkPolicy.isInternal(Uri.parse('https://WWW.NAMO.TJ/')), isTrue);
      expect(LinkPolicy.isInternal(Uri.parse('https://tntboard.net/')), isTrue);
      expect(LinkPolicy.isInternal(Uri.parse('https://checkout.smartpay.tj/')), isFalse);
      expect(LinkPolicy.isInternal(Uri.parse('https://webrand.tj/')), isFalse);
      expect(LinkPolicy.isInternal(Uri.parse('about:blank')), isFalse);
    });
  });

  group('telegramToNative', () {
    Uri? n(String url) => LinkPolicy.telegramToNative(Uri.parse(url));

    test('бот со start', () {
      expect(n('https://telegram.me/namotj_bot?start=login_abc').toString(),
          'tg://resolve?domain=namotj_bot&start=login_abc');
      expect(n('https://t.me/namotj_bot?start=c_12_p0').toString(),
          'tg://resolve?domain=namotj_bot&start=c_12_p0');
    });

    test('канал и пост', () {
      expect(n('https://t.me/namotj').toString(), 'tg://resolve?domain=namotj');
      expect(n('https://t.me/namotj/42').toString(), 'tg://resolve?domain=namotj&post=42');
    });

    test('tg:// возвращается как есть', () {
      final tg = Uri.parse('tg://resolve?domain=namotj_bot');
      expect(LinkPolicy.telegramToNative(tg), tg);
    });

    test('приглашения и служебные пути остаются веб-ссылкой', () {
      expect(n('https://t.me/+AbCdEf123'), isNull);
      expect(n('https://t.me/joinchat/AbCdEf123'), isNull);
      expect(n('https://t.me/share/url?url=https://namo.tj'), isNull);
      expect(n('https://t.me/s/namotj'), isNull);
      expect(n('https://t.me/'), isNull);
    });

    test('не Telegram', () {
      expect(n('https://namo.tj/login'), isNull);
      expect(n('https://webrand.tj/'), isNull);
    });
  });

  group('telegramWebFallback', () {
    String f(String tg) => LinkPolicy.telegramWebFallback(Uri.parse(tg)).toString();

    test('бот со start', () {
      expect(f('tg://resolve?domain=namotj_bot&start=login_abc'),
          'https://telegram.me/namotj_bot?start=login_abc');
    });

    test('пост и канал', () {
      expect(f('tg://resolve?domain=namotj&post=42'), 'https://telegram.me/namotj/42');
      expect(f('tg://resolve?domain=namotj'), 'https://telegram.me/namotj');
    });

    test('без domain — сайт Telegram', () {
      expect(f('tg://msg?text=hi'), 'https://telegram.org/');
    });

    test('туда и обратно', () {
      final web = Uri.parse('https://telegram.me/namotj_bot?start=login_abc');
      final back = LinkPolicy.telegramWebFallback(LinkPolicy.telegramToNative(web)!);
      expect(back, web);
    });
  });
}
