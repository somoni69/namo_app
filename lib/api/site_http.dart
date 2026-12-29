import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';


import '../config.dart';
import 'cookie_store.dart';

/// Ответ сайта: конечный адрес (после переадресаций), код, заголовки, тело.
class SiteResponse {
  SiteResponse(this.url, this.status, this.headers, this.body);

  final Uri url;
  final int status;
  final Map<String, String> headers;
  final String body;

  bool get ok => status >= 200 && status < 300;

  Map<String, dynamic> get json {
    try {
      final v = jsonDecode(body);
      return v is Map<String, dynamic> ? v : const {};
    } catch (_) {
      return const {};
    }
  }
}

class SiteException implements Exception {
  SiteException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// HTTP-клиент сайта NAMO для нативных экранов.
///
/// Cookie (сессия `tb`) хранит CookieStore в закрытой папке приложения.
class SiteHttp {
  SiteHttp._();
  static final SiteHttp instance = SiteHttp._();

  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 30);

  /// Добавка к User-Agent: `NamoApp/1.0.0 (Android; build 1)`. Задаёт main().
  String userAgentSuffix = AppConfig.userAgentTag;

  Uri get base => AppConfig.baseUri;

  String get userAgent =>
      'Mozilla/5.0 (${Platform.isIOS ? 'iPhone; CPU iPhone OS like Mac OS X' : 'Linux; Android'}) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Mobile $userAgentSuffix';

  Uri resolve(String pathOrUrl) => base.resolve(pathOrUrl);

  /// Адрес нашего сайта (namo.tj, www, старый tntboard.net).
  static bool isSite(Uri u) =>
      (u.scheme == 'https' || u.scheme == 'http') && AppConfig.internalHosts.contains(u.host.toLowerCase());

  /// Заголовок Cookie для своих картинок, которые требуют входа (фото в чате).
  Future<String> cookieHeader() => CookieStore.instance.header();

  /// Вошёл проверяющий Apple или Google: сайт отправляет его запросы в отдельный демо-мир
  /// (site/reviewgate.py, cookie tb_demo). Там выдуманные авторы и бесплатная «оплата», а Telegram нет.
  Future<bool> inDemo() async => (await CookieStore.instance.value('tb_demo'))?.isNotEmpty == true;

  Future<bool> hasSession() async => (await CookieStore.instance.value('tb'))?.isNotEmpty == true;

  Future<SiteResponse> get(String path, {Map<String, String>? query, bool json = false}) {
    var uri = resolve(path);
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    return _send('GET', uri, json: json);
  }

  Future<SiteResponse> post(
    String path,
    Map<String, String> form, {
    bool json = true,
    Duration timeout = const Duration(seconds: 25),
  }) => _send('POST', resolve(path), body: _Body.form(form.entries.toList()), json: json, timeout: timeout);

  /// Форма с повторяющимися полями (`staged=a&staged=b`), как отправляет браузер.
  Future<SiteResponse> postFields(
    String path,
    List<MapEntry<String, String>> fields, {
    bool json = false,
    Duration timeout = const Duration(seconds: 25),
  }) => _send('POST', resolve(path), body: _Body.form(fields), json: json, timeout: timeout);

  /// Форма multipart/form-data: поля и файлы (поле, имя файла, байты, тип).
  Future<SiteResponse> multipart(
    String path,
    List<MapEntry<String, String>> fields,
    List<({String field, String name, List<int> bytes, String type})> files, {
    bool json = false,
  }) {
    final boundary = '----namo${DateTime.now().microsecondsSinceEpoch}';
    final out = BytesBuilder();
    void line(String s) => out.add(utf8.encode('$s\r\n'));
    for (final e in fields) {
      line('--$boundary');
      line('Content-Disposition: form-data; name="${e.key}"');
      line('');
      line(e.value);
    }
    for (final f in files) {
      line('--$boundary');
      line('Content-Disposition: form-data; name="${f.field}"; filename="${f.name.replaceAll('"', '')}"');
      line('Content-Type: ${f.type}');
      line('');
      out.add(f.bytes);
      out.add(utf8.encode('\r\n'));
    }
    line('--$boundary--');
    return _send(
      'POST',
      resolve(path),
      body: _Body(out.takeBytes(), ContentType('multipart', 'form-data', parameters: {'boundary': boundary})),
      json: json,
      timeout: const Duration(seconds: 120),
    );
  }

  /// Один файл формой multipart/form-data (загрузка фото анкеты).
  Future<SiteResponse> upload(
    String path, {
    required String field,
    required String fileName,
    required List<int> bytes,
    required String contentType,
    Map<String, String> fields = const {},
  }) {
    final boundary = '----namo${DateTime.now().microsecondsSinceEpoch}';
    final out = BytesBuilder();
    void line(String s) => out.add(utf8.encode('$s\r\n'));
    fields.forEach((k, v) {
      line('--$boundary');
      line('Content-Disposition: form-data; name="$k"');
      line('');
      line(v);
    });
    line('--$boundary');
    line('Content-Disposition: form-data; name="$field"; filename="${fileName.replaceAll('"', '')}"');
    line('Content-Type: $contentType');
    line('');
    out.add(bytes);
    out.add(utf8.encode('\r\n--$boundary--\r\n'));
    return _send(
      'POST',
      resolve(path),
      body: _Body(out.takeBytes(), ContentType('multipart', 'form-data', parameters: {'boundary': boundary})),
      json: true,
      timeout: const Duration(seconds: 120),
    );
  }

  Future<SiteResponse> _send(
    String method,
    Uri uri, {
    _Body? body,
    bool json = false,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    var current = uri;
    var verb = method;
    for (var hop = 0; hop < 6; hop++) {
      final res = await _net(() async {
        final req = await _client.openUrl(verb, current);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
        req.headers.set(HttpHeaders.acceptHeader, json ? 'application/json' : 'text/html,*/*');
        req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru');
        final cookies = await cookieHeader();
        if (cookies.isNotEmpty) req.headers.set(HttpHeaders.cookieHeader, cookies);
        if (verb == 'POST') {
          // Сайт принимает формы только со своего адреса (same_origin).
          req.headers.set('Origin', '${base.scheme}://${base.host}');
          req.headers.set(HttpHeaders.refererHeader, base.toString());
          final b = body ?? _Body.form(const []);
          req.headers.contentType = b.type;
          req.contentLength = b.bytes.length;
          req.add(b.bytes);
        }
        return req.close().timeout(timeout);
      });
      await _store(current, res.cookies);
      if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (loc == null) break;
        final next = current.resolve(loc);
        // Ведёт за пределы сайта (Telegram, SmartPay, Instagram): дальше не идём, адрес вернём экрану.
        if (!(next.scheme == 'https' || next.scheme == 'http') || !AppConfig.internalHosts.contains(next.host.toLowerCase())) {
          return SiteResponse(next, res.statusCode, const {}, '');
        }
        current = next;
        if (res.statusCode == 303 || ((res.statusCode == 301 || res.statusCode == 302) && verb == 'POST')) {
          verb = 'GET';
          body = null;
        }
        continue;
      }
      // Связь может оборваться и посреди ответа: без срока экран ждал бы вечно.
      final text = await _net(() => res.transform(utf8.decoder).join().timeout(timeout));
      final headers = <String, String>{};
      res.headers.forEach((k, v) => headers[k.toLowerCase()] = v.join(','));
      if (res.statusCode == 429) {
        throw SiteException('Слишком много попыток. Подождите минуту.');
      }
      return SiteResponse(current, res.statusCode, headers, text);
    }
    throw SiteException('Слишком много переадресаций.');
  }

  /// Сетевые сбои — понятным текстом для экрана.
  static Future<T> _net<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on TimeoutException {
      throw SiteException('Сайт долго не отвечает. Попробуйте ещё раз.');
    } on SocketException {
      throw SiteException('Нет связи с интернетом.');
    } on HandshakeException {
      throw SiteException('Не удалось установить защищённое соединение.');
    } on HttpException {
      throw SiteException('Нет связи с сайтом. Попробуйте ещё раз.');
    }
  }

  Future<void> _store(Uri from, List<Cookie> cookies) => CookieStore.instance.store(cookies);
}

class _Body {
  _Body(this.bytes, this.type);

  factory _Body.form(List<MapEntry<String, String>> fields) {
    final q = fields
        .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return _Body(utf8.encode(q), ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8'));
  }

  final List<int> bytes;
  final ContentType type;
}
