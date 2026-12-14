import '../config.dart';

enum LinkTarget { inApp, external, block }

/// Решает, где открыть адрес: в WebView или во внешнем приложении.
abstract final class LinkPolicy {
  static const _webSchemes = {'http', 'https'};
  static const _passiveSchemes = {'about', 'data', 'blob', 'javascript'};

  static LinkTarget classify(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (_passiveSchemes.contains(scheme)) return LinkTarget.inApp;
    if (!_webSchemes.contains(scheme)) return LinkTarget.external; // tg:, mailto:, tel:, intent: …

    final host = uri.host.toLowerCase();
    // Оплата не открывается ни в приложении, ни во внешнем браузере:
    // уводить пользователя платить в другое место магазины тоже запрещают.
    if (AppConfig.hidePaidFeatures && isPayment(uri)) return LinkTarget.block;
    if (isTelegramHost(host)) return LinkTarget.external;
    if (AppConfig.internalHosts.contains(host)) return LinkTarget.inApp;
    if (isInstagramAuth(uri)) return LinkTarget.inApp;
    return LinkTarget.external;
  }

  static const _instagramHosts = {
    'instagram.com',
    'www.instagram.com',
    'api.instagram.com',
    'm.instagram.com',
  };

  /// Вход и разрешение доступа Instagram (/oauth/authorize, /accounts/login…):
  /// проходят в WebView, чтобы вернуться на /ig/callback с сессией сайта.
  /// Остальные адреса Instagram (профили авторов) — в приложение Instagram.
  static bool isInstagramAuth(Uri uri) {
    if (!_instagramHosts.contains(uri.host.toLowerCase())) return false;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty);
    if (segments.isEmpty) return false;
    return const {'oauth', 'accounts', 'challenge', 'consent', 'auth_platform', 'two_factor'}
        .contains(segments.first.toLowerCase());
  }

  /// Страницы оплаты: /pay/… на нашем сайте и платёжный шлюз SmartPay.
  static bool isPayment(Uri uri) {
    final host = uri.host.toLowerCase();
    if (AppConfig.isPaymentHost(host)) return true;
    if (!AppConfig.internalHosts.contains(host)) return false;
    final path = uri.path.toLowerCase();
    return path == '/pay' || path.startsWith('/pay/');
  }

  static bool isInternal(Uri uri) =>
      AppConfig.internalHosts.contains(uri.host.toLowerCase());

  static bool isTelegramHost(String host) =>
      host == 't.me' ||
      host == 'telegram.me' ||
      host == 'www.t.me' ||
      host == 'www.telegram.me' ||
      host == 'telegram.dog';

  /// `https://telegram.me/BOT?start=X` → `tg://resolve?domain=BOT&start=X`.
  /// t.me блокируют некоторые провайдеры Таджикистана, а tg:// открывает
  /// Telegram напрямую. Возвращает null, если ссылку не перевести.
  static Uri? telegramToNative(Uri uri) {
    if (uri.scheme == 'tg') return uri;
    if (!isTelegramHost(uri.host.toLowerCase())) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    final first = segments.first;
    // Приглашения (+hash, joinchat), share и веб-лента /s/ — оставляем веб-ссылке.
    if (first.startsWith('+') || const {'joinchat', 'share', 's', 'addstickers'}.contains(first)) {
      return null;
    }
    final params = <String, String>{'domain': first};
    if (segments.length > 1 && int.tryParse(segments[1]) != null) {
      params['post'] = segments[1];
    }
    for (final key in const ['start', 'startapp', 'startgroup', 'text']) {
      final v = uri.queryParameters[key];
      if (v != null) params[key] = v;
    }
    return Uri(scheme: 'tg', host: 'resolve', queryParameters: params);
  }

  /// Для tg:// — веб-запасной вариант, если Telegram не установлен.
  static Uri telegramWebFallback(Uri tg) {
    final q = tg.queryParameters;
    final domain = q['domain'];
    if (domain == null) return Uri.parse('https://telegram.org/');
    final rest = Map<String, String>.from(q)..remove('domain');
    final post = rest.remove('post');
    return Uri(
      scheme: 'https',
      host: 'telegram.me',
      path: post == null ? '/$domain' : '/$domain/$post',
      queryParameters: rest.isEmpty ? null : rest,
    );
  }
}
