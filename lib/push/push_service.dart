import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../api/cookie_store.dart';
import '../config.dart';
import '../web/link_policy.dart';

/// Уведомление, пришедшее пока приложение открыто на экране.
class ForegroundPush {
  const ForegroundPush({required this.title, required this.body, this.url, this.type = ''});

  final String title;
  final String body;
  final Uri? url;

  /// `data.type` с сайта: chat — сообщение, deal — событие сделки («Договорились?», дата съёмки).
  final String type;
}

/// Интеграция Firebase Cloud Messaging:
/// - получение и обновление FCM-токена;
/// - регистрация токена на бэкенде (`POST /me/push/register`) после входа
///   и удаление (`POST /me/push/unregister`) после выхода;
/// - открытие `data.url` при нажатии на уведомление.
class PushService {
  PushService._();

  static final PushService instance = PushService._();

  final StreamController<Uri> _tapController =
      StreamController<Uri>.broadcast();
  final StreamController<ForegroundPush> _foregroundController =
      StreamController<ForegroundPush>.broadcast();

  /// Ссылки из уведомлений, по которым пользователь нажал (из фона).
  Stream<Uri> get onNotificationTap => _tapController.stream;

  /// Уведомления, пришедшие в активном приложении.
  Stream<ForegroundPush> get onForegroundMessage =>
      _foregroundController.stream;

  bool _initialized = false;
  bool _permissionRequested = false;
  bool _syncing = false;
  bool _resyncQueued = false;
  String? _queuedToken;
  String? _userAgent;
  String? _registeredToken;
  String? _registeredSession;

  /// Инициализация Firebase и подписок FCM.
  /// Возвращает стартовый URL, если приложение открыли нажатием на пуш
  /// из выгруженного состояния.
  Future<Uri?> init({required String userAgent}) async {
    _userAgent = userAgent;
    if (_initialized) return null;

    try {
      await Firebase.initializeApp();
      _initialized = true;
    } catch (e) {
      debugPrint('Firebase.initializeApp failed: $e');
      return null;
    }

    final messaging = FirebaseMessaging.instance;

    try {
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (e) {
      debugPrint('FCM foreground presentation setup failed: $e');
    }

    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final target = resolveNotificationUrl(message.data);
      if (target != null) _tapController.add(target);
    });

    FirebaseMessaging.onMessage.listen((message) {
      // iOS сам показывает баннер (setForegroundNotificationPresentationOptions),
      // а нажатие на него приходит в onMessageOpenedApp. Своя плашка была бы дублем.
      if (Platform.isIOS) return;
      final n = message.notification;
      final title = (n?.title ?? message.data['title']?.toString() ?? '')
          .trim();
      final body = (n?.body ?? message.data['body']?.toString() ?? '').trim();
      final url = resolveNotificationUrl(message.data);
      if (title.isEmpty && body.isEmpty) return;
      _foregroundController.add(
        ForegroundPush(title: title, body: body, url: url, type: '${message.data['type'] ?? ''}'),
      );
    });

    // Бэкенд отправляет пуши по классическому FCM token (HTTP v1 `message.token`),
    // а новый onRegistered в firebase_messaging 17 отдаёт FID (installation ID).
    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen((newToken) {
      _registeredToken = null;
      _registeredSession = null;
      syncWithSession(forcedToken: newToken);
    });

    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        return resolveNotificationUrl(initial.data);
      }
    } catch (e) {
      debugPrint('FCM getInitialMessage failed: $e');
    }

    return null;
  }

  /// Разрешены ли уведомления на телефоне (для строки «Уведомления» в профиле).
  Future<bool?> notificationsEnabled() async {
    if (!_initialized) return null;
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return null;
    }
  }

  /// Синхронизирует FCM-токен с текущей cookie-сессией `tb`:
  /// - если пользователь вошёл (`tb` есть) → `POST /me/push/register`;
  /// - если вышел (`tb` пропала после регистрации) → `POST /me/push/unregister`.
  Future<void> syncWithSession({String? forcedToken}) async {
    if (!_initialized) return;
    if (_syncing) {
      // Не теряем вызов (например, новый токен из onTokenRefresh): повторим после текущего.
      _resyncQueued = true;
      _queuedToken = forcedToken ?? _queuedToken;
      return;
    }
    _syncing = true;
    try {
      final sessionValue = await CookieStore.instance.value('tb');

      if (sessionValue == null || sessionValue.isEmpty) {
        if (_registeredToken != null) {
          final oldToken = _registeredToken!;
          _registeredToken = null;
          _registeredSession = null;
          await _postJson('/me/push/unregister', {'token': oldToken});
        }
        return;
      }

      if (!_permissionRequested) {
        _permissionRequested = true;
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        if (settings.authorizationStatus == AuthorizationStatus.denied) {
          return;
        }
      }

      // ignore: deprecated_member_use
      final token = forcedToken ?? await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;

      if (_registeredToken == token && _registeredSession == sessionValue) {
        return;
      }

      final cookieHeader = await CookieStore.instance.header();
      final ok = await _postJson('/me/push/register', {
        'token': token,
        'platform': Platform.isIOS ? 'ios' : 'android',
      }, cookieHeader: cookieHeader);
      if (ok) {
        _registeredToken = token;
        _registeredSession = sessionValue;
      }
    } catch (e) {
      debugPrint('FCM syncWithSession failed: $e');
    } finally {
      _syncing = false;
      if (_resyncQueued) {
        _resyncQueued = false;
        final next = _queuedToken;
        _queuedToken = null;
        unawaited(syncWithSession(forcedToken: next));
      }
    }
  }

  Future<bool> _postJson(
    String path,
    Map<String, dynamic> payload, {
    String? cookieHeader,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = AppConfig.baseUri.resolve(path);
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      if (cookieHeader != null && cookieHeader.isNotEmpty) {
        req.headers.set(HttpHeaders.cookieHeader, cookieHeader);
      }
      if (_userAgent != null && _userAgent!.isNotEmpty) {
        req.headers.set(HttpHeaders.userAgentHeader, _userAgent!);
      }
      req.write(jsonEncode(payload));
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('FCM POST $path failed: $e');
      return false;
    } finally {
      client.close();
    }
  }

  /// Разбирает `data['url']` из push-уведомления в безопасный внутренний URL.
  /// Принимает относительный путь (`/me/brand`) или полный URL `https://namo.tj/...`.
  /// Чужие домены и заблокированные пути (`/pay/...`) отбрасываются.
  static Uri? resolveNotificationUrl(Map<String, dynamic> data) {
    final raw = data['url']?.toString().trim();
    if (raw == null || raw.isEmpty) return null;

    final Uri parsed;
    try {
      parsed = raw.startsWith('/')
          ? AppConfig.baseUri.resolve(raw)
          : Uri.parse(raw);
    } catch (_) {
      return null;
    }

    if (!parsed.hasScheme ||
        (parsed.scheme != 'https' && parsed.scheme != 'http')) {
      return null;
    }
    if (!LinkPolicy.isInternal(parsed)) return null;

    return parsed.replace(scheme: 'https', host: AppConfig.baseUri.host);
  }
}
