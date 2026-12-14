import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'link_policy.dart';

/// Действия, которые сайт не может выполнить сам внутри WebView.
abstract final class NativeBridge {
  /// Скрипт, который выполняется на каждой странице раньше её собственных.
  /// - navigator.share → системное меню «Поделиться» (Android WebView его не умеет);
  /// - класс namo-app на `html`, чтобы сайт мог подстроить вёрстку под приложение;
  /// - без backdrop-filter: размытие под шапкой и кнопками карточек пересчитывается
  ///   на каждом кадре прокрутки и даёт фризы на слабых GPU (Mali). Фон у этих
  ///   элементов и так почти непрозрачный, вид почти не меняется.
  static UserScript get bootstrapScript => UserScript(
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        source: r'''
(function () {
  if (window.__namoApp) return;
  window.__namoApp = true;
  try { document.documentElement.classList.add('namo-app'); } catch (e) {}
  try {
    // CSP сайта (style-src 'self') запрещает <style>, а подключённые таблицы
    // (adoptedStyleSheets) — нет.
    var css = new CSSStyleSheet();
    css.replaceSync(
      '*,*::before,*::after{-webkit-backdrop-filter:none!important;backdrop-filter:none!important}' +
      '.bar{background:#fff!important}' +
      '.stick{background:rgb(255 255 255/.98)!important}');
    document.adoptedStyleSheets = document.adoptedStyleSheets.concat([css]);
  } catch (e) {}
  var bridge = function () { return window.flutter_inappwebview; };
  var nativeShare = function (data) {
    data = data || {};
    var b = bridge();
    if (!b || !b.callHandler) return Promise.reject(new Error('NotAllowedError'));
    return b.callHandler('namoShare', {
      title: data.title || '', text: data.text || '', url: data.url || ''
    }).then(function () {});
  };
  try {
    if (!navigator.share) {
      Object.defineProperty(navigator, 'share', { value: nativeShare, configurable: true });
      Object.defineProperty(navigator, 'canShare', { value: function () { return true; }, configurable: true });
    }
  } catch (e) {}
})();
''',
      );

  static void register(InAppWebViewController c) {
    c.addJavaScriptHandler(
      handlerName: 'namoShare',
      callback: (args) async {
        final data = args.isNotEmpty && args.first is Map
            ? Map<String, dynamic>.from(args.first as Map)
            : const <String, dynamic>{};
        final url = (data['url'] as String?) ?? '';
        final text = (data['text'] as String?) ?? '';
        final title = (data['title'] as String?) ?? '';
        final body = [text, url].where((s) => s.isNotEmpty).join('\n');
        if (body.isEmpty) return false;
        await SharePlus.instance.share(
          ShareParams(text: body, subject: title.isEmpty ? null : title),
        );
        return true;
      },
    );
  }

  /// Открыть ссылку во внешнем приложении (Telegram, браузер, почта…).
  static Future<bool> openExternal(Uri uri) async {
    final tg = LinkPolicy.telegramToNative(uri);
    if (tg != null) {
      if (await _launch(tg)) return true;
      return _launch(LinkPolicy.telegramWebFallback(tg));
    }
    if (uri.scheme == 'intent') return _launchAndroidIntent(uri);
    return _launch(uri);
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
      if (p.startsWith('S.browser_fallback_url=')) {
        fallback = Uri.decodeComponent(p.substring(23));
      }
    }
    if (scheme != null) {
      // intent://host/path → scheme://host/path (после «intent:» остаётся «//host…»).
      final target = Uri.parse('$scheme:${raw.substring(7, hashIdx)}');
      if (await _launch(target)) return true;
    }
    if (fallback != null) return openExternal(Uri.parse(fallback));
    return false;
  }

  /// Скачать файл с cookie текущей сессии и отдать в системное меню
  /// (сохранить / открыть / отправить). Нужен для /kit/{id}.pdf и выгрузок админки.
  static Future<void> download(
    DownloadStartRequest req, {
    required void Function(String message) onMessage,
  }) async {
    final url = req.url;
    final scheme = url.scheme;
    if (scheme != 'http' && scheme != 'https') {
      onMessage('Этот файл нельзя скачать в приложении');
      return;
    }
    if (!LinkPolicy.isInternal(url)) {
      await openExternal(url);
      return;
    }
    onMessage('Загружаем файл…');
    final client = HttpClient();
    try {
      final cookies = await CookieManager.instance().getCookies(url: url);
      final request = await client.getUrl(url);
      if (cookies.isNotEmpty) {
        request.headers.set(
          HttpHeaders.cookieHeader,
          cookies.map((c) => '${c.name}=${c.value}').join('; '),
        );
      }
      if (req.userAgent != null) {
        request.headers.set(HttpHeaders.userAgentHeader, req.userAgent!);
      }
      final response = await request.close();
      if (response.statusCode != 200) {
        onMessage('Не удалось скачать файл (${response.statusCode})');
        return;
      }
      final dir = await getTemporaryDirectory();
      final name = _fileName(req, response.headers);
      final file = File('${dir.path}${Platform.pathSeparator}$name');
      await response.pipe(file.openWrite());
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: req.mimeType)]),
      );
    } catch (e) {
      debugPrint('download failed: $e');
      onMessage('Не удалось скачать файл');
    } finally {
      client.close();
    }
  }

  static String _fileName(DownloadStartRequest req, HttpHeaders headers) {
    String? name = req.suggestedFilename;
    final cd = headers.value('content-disposition') ?? req.contentDisposition;
    if ((name == null || name.isEmpty) && cd != null) {
      final m = RegExp(r'''filename\*?=(?:UTF-8'')?"?([^";]+)"?''').firstMatch(cd);
      if (m != null) name = Uri.decodeComponent(m.group(1)!);
    }
    if (name == null || name.isEmpty) {
      final segs = req.url.pathSegments.where((s) => s.isNotEmpty);
      name = segs.isEmpty ? 'namo-file' : segs.last;
    }
    return name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  }
}
