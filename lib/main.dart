import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'config.dart';
import 'push/push_service.dart';
import 'screens/web_shell.dart';
import 'web/link_policy.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  if (Platform.isAndroid && kDebugMode) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(true);
  }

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

  // Firebase Cloud Messaging (push-уведомления). Возвращает ссылку, если
  // приложение открыли нажатием на уведомление.
  final pushInitial = await PushService.instance.init(userAgent: uaSuffix);
  final initial = await initialF;

  // Приложение открыли по ссылке namo.tj/… или по нажатию на push.
  Uri start = pushInitial ?? AppConfig.baseUri;
  if (pushInitial == null &&
      initial != null &&
      LinkPolicy.isInternal(initial) &&
      LinkPolicy.classify(initial) != LinkTarget.block) {
    start = _toSite(initial);
  }

  // Объединяем входящие deep links и нажатия на push-уведомления в один поток.
  var skipInitial = initial != null;
  final incomingController = StreamController<Uri>.broadcast();
  appLinks.uriLinkStream.listen((u) {
    if (skipInitial && u == initial) {
      skipInitial = false;
      return;
    }
    skipInitial = false;
    if (LinkPolicy.isInternal(u)) incomingController.add(_toSite(u));
  });
  PushService.instance.onNotificationTap.listen(incomingController.add);

  runApp(
    NamoApp(
      initialUrl: start,
      userAgentSuffix: uaSuffix,
      incomingLinks: incomingController.stream,
    ),
  );
}

/// www.namo.tj / tntboard.net → основной адрес сайта.
Uri _toSite(Uri u) => u.replace(scheme: 'https', host: AppConfig.baseUri.host);

class NamoApp extends StatelessWidget {
  const NamoApp({
    super.key,
    required this.initialUrl,
    required this.userAgentSuffix,
    required this.incomingLinks,
  });

  final Uri initialUrl;
  final String userAgentSuffix;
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
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Brand.ink,
          contentTextStyle: TextStyle(color: Colors.white, fontSize: 15),
        ),
      ),
      home: WebShell(
        initialUrl: initialUrl,
        userAgentSuffix: userAgentSuffix,
        incomingLinks: incomingLinks,
      ),
    );
  }
}
