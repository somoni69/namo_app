import 'package:flutter/painting.dart';

/// Настройки приложения. Адрес сайта можно переопределить при сборке:
///   flutter run --dart-define=NAMO_BASE_URL=https://talent-board-production.up.railway.app
abstract final class AppConfig {
  static const String baseUrl = String.fromEnvironment(
    'NAMO_BASE_URL',
    defaultValue: 'https://namo.tj',
  );

  static Uri get baseUri => Uri.parse(baseUrl);

  /// Имя бота (как на сайте, BOT_USERNAME).
  static const String botUsername = 'namotj_bot';

  /// Хосты, которые открываются внутри приложения.
  /// Остальное (Telegram, webrand.tj и т.д.) уходит во внешние приложения.
  static Set<String> get internalHosts => {
        baseUri.host,
        'namo.tj',
        'www.namo.tj',
        'tntboard.net',
        'www.tntboard.net',
      };

  /// Платные функции сайта (ТОП, оплата объявлений, платные контакты) в приложении
  /// скрыты: App Store (3.1.1) и Google Play требуют продавать цифровые услуги
  /// только через их биллинг и запрещают ссылки на оплату в другом месте.
  /// В боте и в обычном браузере оплата работает как раньше.
  static const bool hidePaidFeatures = true;

  /// Платёжный шлюз сайта.
  static bool isPaymentHost(String host) =>
      host == 'smartpay.tj' || host.endsWith('.smartpay.tj');

  /// Метка в User-Agent, по ней сайт сможет узнать приложение
  /// (например, скрыть кнопку «скачать приложение»).
  /// Не добавлять слов bot/okhttp/headless — сайт посчитает визит роботом.
  static const String userAgentTag = 'NamoApp';
}

/// Цвета бренда (site/static/site.css).
abstract final class Brand {
  static const Color studio = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF0B0B0C);
  static const Color ink2 = Color(0xFF4B4B4E);
  static const Color ink3 = Color(0xFF6C6C70);
  static const Color sheet = Color(0xFFF2F1EF);
  static const Color line = Color(0xFFE2E0DC);
  static const Color red = Color(0xFFB5122F);
  static const Color redPress = Color(0xFF930D25);
  static const Color mark = Color(0xFF141414);
}

/// Типографика сайта: Montserrat для заголовков, Libre Franklin для текста.
abstract final class BrandText {
  static TextStyle display({double size = 28, double weight = 800, Color color = Brand.ink}) =>
      TextStyle(
        fontFamily: 'Montserrat',
        fontFamilyFallback: const ['MontserratLatin'],
        fontSize: size,
        fontWeight: _w(weight),
        fontVariations: [FontVariation('wght', weight)],
        height: 1.1,
        letterSpacing: -0.02 * size,
        color: color,
      );

  static TextStyle body({double size = 16, double weight = 400, Color color = Brand.ink2}) =>
      TextStyle(
        fontFamily: 'LibreFranklin',
        fontFamilyFallback: const ['LibreFranklinLatin'],
        fontSize: size,
        fontWeight: _w(weight),
        fontVariations: [FontVariation('wght', weight)],
        height: 1.45,
        color: color,
      );

  static FontWeight _w(double w) =>
      FontWeight.values[((w / 100).round() - 1).clamp(0, 8)];
}
