import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namo_app/api/cookie_store.dart';

/// Сайт понарошку: что пришло и что ответить. Адрес в ответе — куда переадресовать.
typedef Reply = ({int status, String body, String? to});
final asked = <String>[];
late Reply Function(String method, Uri url, Map<String, String> form) site;

class _Overrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client();
}

class _Client implements HttpClient {
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _Request(method, url);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Headers implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Request implements HttpClientRequest {
  _Request(this.method, this.url);
  @override
  final String method;
  final Uri url;
  final _body = <int>[];
  @override
  final HttpHeaders headers = _Headers();
  @override
  void add(List<int> data) => _body.addAll(data);
  @override
  Future<HttpClientResponse> close() async {
    final form = Uri.splitQueryString(utf8.decode(_body));
    asked.add('$method ${url.path}');
    return _Response(site(method, url, form));
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _ReplyHeaders extends _Headers {
  _ReplyHeaders(this.to);
  final String? to;
  @override
  String? value(String name) => name == HttpHeaders.locationHeader ? to : null;
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.reply);
  final Reply reply;
  @override
  int get statusCode => reply.status;
  @override
  bool get isRedirect => reply.to != null;
  @override
  List<Cookie> get cookies => const [];
  @override
  HttpHeaders get headers => _ReplyHeaders(reply.to);
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode(reply.body)).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Ответы сайта приходят в настоящем времени, кадры — в ненастоящем: чередуем.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Reply ok(String body) => (status: 200, body: body, to: null);

/// Подменить сайт в тестах файла. Файл cookie читаем до testWidgets: внутри время ненастоящее.
void useFakeSite() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = _Overrides();
    await CookieStore.instance.header();
  });
  setUp(asked.clear);
}
