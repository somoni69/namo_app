import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/site_http.dart';
import 'link_policy.dart';

/// Всё, что уходит за пределы приложения: Telegram, браузер, почта, файлы.
abstract final class External {
  /// Открыть ссылку во внешнем приложении (Telegram, браузер, почта…).
  static Future<bool> open(Uri uri) async {
    final tg = LinkPolicy.telegramToNative(uri);
    if (tg != null) {
      if (await _launch(tg)) return true;
      return _launch(LinkPolicy.telegramWebFallback(tg));
    }
    if (uri.scheme == 'intent') return _launchAndroidIntent(uri);
    return _launch(uri);
  }

  /// Страница в браузере поверх приложения (Custom Tabs / SFSafariViewController).
  /// Это системный браузер, а не WebView: так открывается оплата SmartPay.
  static Future<bool> openInBrowser(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    } catch (_) {
      return _launch(uri);
    }
  }

  /// Вернуть приложение на экран поверх браузера (после оплаты SmartPay).
  /// iOS: закрываем SFSafariViewController. Android: открываем свою ссылку namo://app/ —
  /// приложение (singleTask) выходит наверх и закрывает вкладку браузера над собой.
  static Future<void> returnToApp() async {
    try {
      if (Platform.isIOS) {
        await closeInAppWebView();
      } else {
        await launchUrl(Uri.parse('namo://app/'), mode: LaunchMode.externalNonBrowserApplication);
      }
    } catch (_) {
      // не дали — человек вернётся сам, приложение продолжит с того же места
    }
  }

  static Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('launch failed $uri: $e');
      return false;
    }
  }

  /// intent://…#Intent;scheme=…;S.browser_fallback_url=…;end
  static Future<bool> _launchAndroidIntent(Uri uri) async {
    final raw = uri.toString();
    final hashIdx = raw.indexOf('#Intent;');
    if (hashIdx < 0) return false;
    final params = raw.substring(hashIdx + 8).split(';');
    String? scheme;
    String? fallback;
    for (final p in params) {
      if (p.startsWith('scheme=')) scheme = p.substring(7);
      if (p.startsWith('S.browser_fallback_url=')) fallback = Uri.decodeComponent(p.substring(23));
    }
    if (scheme != null) {
      final target = Uri.parse('$scheme:${raw.substring(7, hashIdx)}');
      if (await _launch(target)) return true;
    }
    if (fallback != null) return open(Uri.parse(fallback));
    return false;
  }

  /// Скачать файл сайта с cookie сессии (медиакит PDF) и отдать в системное меню:
  /// сохранить, открыть, отправить.
  static Future<String?> downloadAndShare(Uri uri) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, SiteHttp.instance.userAgent);
      final cookie = await SiteHttp.instance.cookieHeader();
      if (cookie.isNotEmpty) req.headers.set(HttpHeaders.cookieHeader, cookie);
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>();
        return 'Файл не скачался (${res.statusCode}).';
      }
      final dir = await getTemporaryDirectory();
      var name = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : 'namo-file';
      final cd = res.headers.value('content-disposition') ?? '';
      final m = RegExp(r'filename\*?=(?:UTF-8\x27\x27)?"?([^";]+)"?').firstMatch(cd);
      if (m != null) name = Uri.decodeComponent(m.group(1)!);
      final file = File('${dir.path}/${name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}');
      await res.pipe(file.openWrite());
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
      return null;
    } catch (_) {
      return 'Файл не скачался. Проверьте интернет.';
    } finally {
      client.close();
    }
  }
}
