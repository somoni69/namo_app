import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'api/namo_api.dart';
import 'api/site_http.dart';
import 'config.dart';
import 'push/push_service.dart';
import 'screens/home_shell.dart';
import 'ui/splash_intro.dart';
import 'web/link_policy.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);


  // Независимые шаги запуска идут параллельно: заставка держится меньше.
  final appLinks = AppLinks();
  final infoF = PackageInfo.fromPlatform();
  final initialF = appLinks.getInitialLink().then<Uri?>(
    (u) => u,
    onError: (_) => null,
  );
  final info = await infoF;
  final uaSuffix =
      '${AppConfig.userAgentTag}/${info.version} '
      '(${Platform.isIOS ? 'iOS' : 'Android'}; build ${info.buildNumber})';
  SiteHttp.instance.userAgentSuffix = uaSuffix;
  // Кто вошёл — узнаём в фоне: экраны покажутся сразу и обновятся сами.
  unawaited(Session.instance.init());

  // Firebase Cloud Messaging (push-уведомления). Возвращает ссылку, если приложение
  // открыли нажатием на уведомление. Первый экран Firebase не ждёт.
  final pushF = PushService.instance.init(userAgent: uaSuffix);
  unawaited(pushF.then((_) => PushService.instance.syncWithSession())); // токен — к текущему входу
  final initial = await initialF;

  // Приложение открыли по ссылке namo.tj/… или по нажатию на push.
  final link = initial != null && LinkPolicy.isInternal(initial) ? _toSite(initial) : null;
  final start = pushF.then<Uri?>((push) => push ?? link, onError: (_) => link);

  // Объединяем входящие deep links и нажатия на push-уведомления в один поток.
  var skipInitial = initial != null;
  final incomingController = StreamController<Uri>.broadcast();
  appLinks.uriLinkStream.listen((u) {
    if (skipInitial && u == initial) {
      skipInitial = false;
      return;
    }
    skipInitial = false;
    if (LinkPolicy.isInternal(u)) {
      incomingController.add(_toSite(u));
    } else if (u.scheme == 'namo' && u.path.length > 1) {
      // namo://app/me/chats/12 → страница приложения; namo://app/ — просто вернуться.
      incomingController.add(AppConfig.baseUri.replace(path: u.path, query: u.hasQuery ? u.query : null));
    }
  });
  PushService.instance.onNotificationTap.listen(incomingController.add);

  runApp(
    NamoApp(
      initialLink: start,
      incomingLinks: incomingController.stream,
    ),
  );
}

/// www.namo.tj / tntboard.net → основной адрес сайта.
Uri _toSite(Uri u) => u.replace(scheme: 'https', host: AppConfig.baseUri.host);

class NamoApp extends StatelessWidget {
  const NamoApp({
    super.key,
    required this.initialLink,
    required this.incomingLinks,
  });

  final Future<Uri?> initialLink;
  final Stream<Uri> incomingLinks;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NAMO',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Brand.red,
          primary: Brand.red,
          surface: Brand.studio,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: Brand.studio,
        // Экраны въезжают справа, предыдущий чуть уходит влево; назад — свайпом от левого края.
        // Одинаково на Android и iOS, фото из ленты при этом перелетает в анкету.
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: CupertinoPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          },
        ),
        fontFamily: 'LibreFranklin',
        fontFamilyFallback: const ['LibreFranklinLatin'],
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Brand.ink,
          contentTextStyle: TextStyle(color: Colors.white, fontSize: 15),
        ),
      ),
      // Заставка — поверх всех экранов: лента под ней уже загружается.
      builder: (context, child) => SplashIntro(initialLink: initialLink, child: child!),
      home: HomeShell(
        key: HomeShell.navKey,
        initialLink: initialLink,
        incomingLinks: incomingLinks,
      ),
    );
  }
}
