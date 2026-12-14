import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../push/push_service.dart';
import '../web/link_policy.dart';
import '../web/native_bridge.dart';
import '../web/paid_features.dart';
import '../widgets/offline_view.dart';
import '../widgets/brand_loader.dart';
import '../widgets/keyboard_inset.dart';

/// Главный экран: сайт NAMO во весь экран.
class WebShell extends StatefulWidget {
  const WebShell({
    super.key,
    required this.initialUrl,
    required this.userAgentSuffix,
    this.incomingLinks,
  });

  final Uri initialUrl;
  final String userAgentSuffix;

  /// Ссылки namo.tj, по которым открыли приложение, пока оно запущено.
  final Stream<Uri>? incomingLinks;

  @override
  State<WebShell> createState() => _WebShellState();
}

class _WebShellState extends State<WebShell> with WidgetsBindingObserver {
  InAppWebViewController? _web;
  PullToRefreshController? _ptr;
  StreamSubscription<Uri>? _linkSub;
  StreamSubscription<ForegroundPush>? _pushSub;
  StreamSubscription<List<ConnectivityResult>>? _netSub;

  /// Прогресс загрузки меняется десятки раз за переход — держим его отдельно,
  /// чтобы перерисовывалась только полоска, а не весь экран с WebView.
  final ValueNotifier<double> _progress = ValueNotifier(0);
  bool _firstPaintDone = false;
  bool _loaderGone = false;
  bool _failed = false;
  Uri? _failedUrl;
  DateTime? _lastBackPress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ptr = PullToRefreshController(
      settings: PullToRefreshSettings(
        color: Brand.red,
        backgroundColor: Brand.studio,
      ),
      onRefresh: _reload,
    );
    _linkSub = widget.incomingLinks?.listen(_openIncoming);
    _pushSub = PushService.instance.onForegroundMessage.listen(
      _showForegroundPush,
    );
    _netSub = Connectivity().onConnectivityChanged.listen((r) {
      final online = r.any((e) => e != ConnectivityResult.none);
      if (online && _failed) _retry();
    });
    // Подстраховка: не держать заставку дольше 8 с, даже если сайт тормозит.
    Timer(const Duration(seconds: 8), _revealContent);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
    _pushSub?.cancel();
    _netSub?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final web = _web;
    if (web == null) return;
    if (state == AppLifecycleState.resumed) {
      if (Platform.isAndroid) web.resume();
      // Вход через бота: страница /login опрашивает сервер на focus и
      // visibilitychange. Сообщаем ей, что пользователь вернулся из Telegram.
      web.evaluateJavascript(
        source: '''
        try { window.dispatchEvent(new Event('focus')); } catch (e) {}
        try { document.dispatchEvent(new Event('visibilitychange')); } catch (e) {}
      ''',
      );
      unawaited(PushService.instance.syncWithSession());
    } else if (state == AppLifecycleState.paused) {
      if (Platform.isAndroid) web.pause();
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _saveCookies();
    }
  }

  /// Android WebView пишет cookie на диск с задержкой (~30 с). Если закрыть
  /// приложение смахиванием сразу после входа, сессия `tb` терялась и вход
  /// приходилось повторять. Сохраняем cookie сразу.
  void _saveCookies() {
    if (!Platform.isAndroid) return;
    unawaited(CookieManager.instance().flush().catchError((_) {}));
  }

  // ───────────────────────── навигация ─────────────────────────

  void _openIncoming(Uri uri) {
    if (!LinkPolicy.isInternal(uri)) return;
    if (LinkPolicy.classify(uri) == LinkTarget.block) {
      _toastUnavailable();
      return;
    }
    _web?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(uri)));
  }

  /// Без подсказок «оплатите на сайте / в боте»: магазины запрещают и их.
  void _toastUnavailable() => _toast('Эта страница недоступна в приложении');

  Future<void> _reload() async {
    final web = _web;
    if (web == null) return;
    if (_failed) {
      _retry();
    } else {
      await web.reload();
    }
  }

  void _retry() {
    final target = _failedUrl ?? widget.initialUrl;
    _progress.value = 0;
    setState(() => _failed = false);
    _web?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(target)));
  }

  Future<void> _handleBack() async {
    final web = _web;
    if (_failed) {
      setState(() => _failed = false);
      if (web != null && await web.canGoBack()) await web.goBack();
      return;
    }
    if (web != null && await _closeOverlay(web)) return;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
      return;
    }
    // Корень истории: двойное нажатие — выход.
    final now = DateTime.now();
    if (_lastBackPress == null ||
        now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
      _lastBackPress = now;
      _toast('Нажмите «Назад» ещё раз, чтобы выйти');
      return;
    }
    await SystemNavigator.pop();
  }

  /// «Назад» сначала закрывает открытое окно сайта, как Escape на компьютере:
  /// `dialog` (согласие, галерея фото), меню (#menu), панель фильтров.
  static const _closeOverlayJs = r'''
(function () {
  var dlg = Array.prototype.slice.call(document.querySelectorAll('dialog[open]')).pop();
  if (dlg) {
    var c = dlg.querySelector('[data-consent-close],[data-lb-close]');
    if (dlg.hasAttribute('data-consent-dialog') || !c) { dlg.close(); } else { c.click(); }
    return true;
  }
  var menu = document.getElementById('menu');
  var panel = document.querySelector('[aria-modal="true"]');
  if ((menu && !menu.hidden) || panel) {
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    return true;
  }
  return false;
})();
''';

  static bool _isBlank(WebUri? url) =>
      url == null || url.toString().isEmpty || url.toString() == 'about:blank';

  Future<bool> _closeOverlay(InAppWebViewController web) async {
    try {
      return await web.evaluateJavascript(source: _closeOverlayJs) == true;
    } catch (_) {
      return false;
    }
  }

  void _revealContent() {
    if (!mounted || _firstPaintDone) return;
    setState(() => _firstPaintDone = true);
  }

  void _showForegroundPush(ForegroundPush push) {
    if (!mounted) return;
    final text = [push.title, push.body].where((s) => s.isNotEmpty).join('\n');
    if (text.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: push.url == null
              ? null
              : SnackBarAction(
                  label: 'Открыть',
                  textColor: Colors.white,
                  onPressed: () => _openIncoming(push.url!),
                ),
        ),
      );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<NavigationActionPolicy> _shouldOverride(
    InAppWebViewController c,
    NavigationAction action,
  ) async {
    final url = action.request.url;
    if (url == null) return NavigationActionPolicy.ALLOW;
    final isWeb = url.scheme == 'http' || url.scheme == 'https';
    // Встроенные фреймы (3-D Secure банка, виджеты Instagram) не уводим наружу:
    // сам пользователь их не открывал.
    if (action.isForMainFrame == false) {
      return isWeb
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL;
    }
    var target = LinkPolicy.classify(url);
    // Уже ушли с сайта в оплату или вход Instagram: переходы внутри этого
    // процесса (страница банка 3-D Secure, вход через Facebook) остаются в
    // WebView, иначе возврат на /pay/done и /ig/callback потеряет сессию.
    if (target == LinkTarget.external &&
        isWeb &&
        !LinkPolicy.isTelegramHost(url.host.toLowerCase())) {
      final current = await c.getUrl();
      final onForeignFlow =
          current != null &&
          (current.scheme == 'http' || current.scheme == 'https') &&
          !LinkPolicy.isInternal(current);
      if (onForeignFlow) target = LinkTarget.inApp;
    }
    switch (target) {
      case LinkTarget.inApp:
        return NavigationActionPolicy.ALLOW;
      case LinkTarget.external:
        final ok = await NativeBridge.openExternal(url);
        if (!ok) _toast('Не удалось открыть ссылку');
        return NavigationActionPolicy.CANCEL;
      case LinkTarget.block:
        _toastUnavailable();
        return NavigationActionPolicy.CANCEL;
    }
  }

  /// target="_blank" и window.open: свои страницы — в этом же окне,
  /// чужие (Telegram, webrand.tj) — во внешнем приложении.
  Future<bool?> _onCreateWindow(
    InAppWebViewController c,
    CreateWindowAction action,
  ) async {
    final url = action.request.url;
    if (url == null ||
        url.toString().isEmpty ||
        url.toString() == 'about:blank') {
      return false;
    }
    final target = LinkPolicy.classify(url);
    if (target == LinkTarget.block) {
      _toastUnavailable();
    } else if (target == LinkTarget.inApp) {
      await c.loadUrl(urlRequest: URLRequest(url: url));
    } else {
      final ok = await NativeBridge.openExternal(url);
      if (!ok) _toast('Не удалось открыть ссылку');
    }
    return false;
  }

  // ───────────────────────── UI ─────────────────────────

  InAppWebViewSettings get _settings => InAppWebViewSettings(
    applicationNameForUserAgent: widget.userAgentSuffix,
    javaScriptEnabled: true,
    domStorageEnabled: true,
    databaseEnabled: true,
    cacheEnabled: true,
    thirdPartyCookiesEnabled: true,
    useShouldOverrideUrlLoading: true,
    useOnDownloadStart: true,
    supportMultipleWindows: true,
    javaScriptCanOpenWindowsAutomatically: true,
    mediaPlaybackRequiresUserGesture: true,
    allowsInlineMediaPlayback: true,
    allowsBackForwardNavigationGestures: true,
    allowsLinkPreview: false,
    supportZoom: false,
    builtInZoomControls: false,
    displayZoomControls: false,
    transparentBackground: false,
    // Android: системная страница ошибки остаётся под нашим офлайн-экраном.
    // С true плагин подменяет её на about:blank и засоряет историю «Назад».
    disableDefaultErrorPage: false,
    overScrollMode: OverScrollMode.NEVER,
    // Hybrid Composition: замер на TECNO LH7n (Mali, MediaTek) — при прокрутке
    // ~3% медленных кадров против 20–30% у Texture Layer. Цена HC: любой виджет
    // Flutter поверх WebView стоит отдельной поверхности, поэтому поверх сайта
    // в обычном режиме ничего не рисуем (полоска загрузки — над WebView, а не на нём).
    useHybridComposition: true,
    isInspectable: kDebugMode,
    safeBrowsingEnabled: true,
    // Сайт светлый (color-scheme: light) — не даём системе перекрашивать его.
    algorithmicDarkeningAllowed: false,
    isFraudulentWebsiteWarningEnabled: true,
    contentInsetAdjustmentBehavior:
        ScrollViewContentInsetAdjustmentBehavior.NEVER,
  );

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Brand.studio,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Brand.studio,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _handleBack();
        },
        child: Scaffold(
          backgroundColor: Brand.studio,
          // Клавиатуру и нижнюю панель учитывает KeyboardInset — одним
          // изменением размера, а не на каждом кадре анимации клавиатуры.
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            bottom: false,
            child: KeyboardInset(
              child: Column(
                children: [
                  // Полоска загрузки в своей строке над сайтом: место под неё есть всегда,
                  // поэтому её появление не создаёт слой поверх WebView и не сдвигает страницу.
                  SizedBox(
                    height: 2,
                    child: ValueListenableBuilder<double>(
                      valueListenable: _progress,
                      builder: (context, p, _) =>
                          (p >= 1 || !_firstPaintDone || _failed)
                          ? const SizedBox.expand()
                          : LinearProgressIndicator(
                              value: p == 0 ? null : p,
                              minHeight: 2,
                              color: Brand.red,
                              backgroundColor: Brand.studio,
                            ),
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        InAppWebView(
                          initialUrlRequest: URLRequest(
                            url: WebUri.uri(widget.initialUrl),
                          ),
                          initialSettings: _settings,
                          initialUserScripts: UnmodifiableListView([
                            NativeBridge.bootstrapScript,
                            if (AppConfig.hidePaidFeatures) PaidFeatures.script,
                          ]),
                          pullToRefreshController: _ptr,
                          onWebViewCreated: (c) {
                            _web = c;
                            NativeBridge.register(c);
                          },
                          shouldOverrideUrlLoading: _shouldOverride,
                          onCreateWindow: _onCreateWindow,
                          onLoadStart: (c, url) {
                            // После ошибки Android сам открывает about:blank
                            // (disableDefaultErrorPage) — офлайн-экран при этом не прячем.
                            if (_isBlank(url)) return;
                            if (_failed) setState(() => _failed = false);
                          },
                          onProgressChanged: (c, p) {
                            _progress.value = p / 100;
                            if (p >= 100) _ptr?.endRefreshing();
                            if (p >= 70) _revealContent();
                          },
                          onLoadStop: (c, url) async {
                            _ptr?.endRefreshing();
                            _revealContent();
                            // Пустая страница от прошлой ошибки осталась в истории:
                            // «Назад» на неё проскакивает дальше.
                            if (_isBlank(url) &&
                                !_failed &&
                                await c.canGoBack()) {
                              await c.goBack();
                            }
                            if (url != null && LinkPolicy.isInternal(url)) {
                              _saveCookies();
                              unawaited(PushService.instance.syncWithSession());
                            }
                          },
                          onReceivedError: (c, request, error) {
                            if (request.isForMainFrame != true) return;
                            if (error.type == WebResourceErrorType.CANCELLED) {
                              return;
                            }
                            // iOS: «Frame load interrupted» (102) после отмены перехода
                            // (скачивание PDF, ссылка в Telegram) и 204 (видео отдано
                            // плееру) — это не ошибка сети, сайт на месте.
                            if (Platform.isIOS &&
                                RegExp(r'WebKitErrorDomain, code=(102|204)\b')
                                    .hasMatch(error.description)) {
                              return;
                            }
                            _ptr?.endRefreshing();
                            setState(() {
                              _failed = true;
                              _failedUrl = request.url;
                            });
                            _revealContent();
                          },
                          onDownloadStarting: (c, req) {
                            // Качаем сами (с cookie сессии), системную загрузку не запускаем.
                            NativeBridge.download(req, onMessage: _toast);
                            return null;
                          },
                          onPermissionRequest: (c, req) async =>
                              PermissionResponse(
                                resources: req.resources,
                                action: PermissionResponseAction.DENY,
                              ),
                          onGeolocationPermissionsShowPrompt:
                              (c, origin) async =>
                                  GeolocationPermissionShowPromptResponse(
                                    origin: origin,
                                    allow: false,
                                    retain: false,
                                  ),
                          onRenderProcessGone: (c, detail) async {
                            // WebView упал (нехватка памяти) — перезагружаем страницу.
                            await c.reload();
                          },
                          onWebContentProcessDidTerminate: (c) => c.reload(),
                        ),
                        if (_failed)
                          Positioned.fill(child: OfflineView(onRetry: _retry)),
                        // После исчезновения заставка убирается из дерева совсем,
                        // чтобы над WebView не оставалось лишних слоёв.
                        if (!_loaderGone)
                          IgnorePointer(
                            ignoring: _firstPaintDone,
                            child: AnimatedOpacity(
                              opacity: _firstPaintDone ? 0 : 1,
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOut,
                              onEnd: () {
                                if (_firstPaintDone && mounted) {
                                  setState(() => _loaderGone = true);
                                }
                              },
                              child: const BrandLoader(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
