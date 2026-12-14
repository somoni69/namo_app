# NAMO — мобильное приложение

Flutter-приложение (Android и iOS), которое открывает сайт **https://namo.tj** (проект `talent-board-v2`) в WebView.
Логика, страницы и дизайн живут на сайте. Приложение даёт нативную оболочку: иконку, сплэш, вход через Telegram, загрузку файлов, «Поделиться», кнопку «Назад», офлайн-экран и открытие ссылок namo.tj в приложении.

## Запуск

```powershell
flutter pub get
```

```powershell
flutter run
```

Другой адрес сайта, например стенд Railway:

```powershell
flutter run --dart-define=NAMO_BASE_URL=https://talent-board-production.up.railway.app
```

## Сборка

```powershell
flutter build apk --release
```

```powershell
flutter build appbundle --release
```

Для iOS: `flutter build ipa` на macOS с Xcode.

### Подпись Android

Создайте `android/key.properties` (он уже в .gitignore):

```
storePassword=...
keyPassword=...
keyAlias=namo
storeFile=../namo-release.jks
```

Если файла нет, release-сборка подписывается debug-ключом. Такая сборка годится для тестов, но не для Google Play.

APK по архитектурам (меньше размер): `flutter build apk --release --split-per-abi`.

**Важно:** `flutter_inappwebview` стоит на `6.2.0-beta.3`. Стабильная 6.1.5 не собирается с AGP 9. Перейдите на стабильную 6.2.x, когда она выйдет.

## Как устроено

| Файл | Что делает |
|---|---|
| `lib/config.dart` | адрес сайта, свои хосты, цвета и шрифты бренда (из `site/static/site.css`) |
| `lib/web/link_policy.dart` | решает, открыть ссылку внутри приложения или снаружи |
| `lib/web/native_bridge.dart` | открывает внешние ссылки, переписывает Telegram на `tg://`, «Поделиться», скачивание файлов с cookie сессии |
| `lib/screens/web_shell.dart` | WebView, прогресс, pull-to-refresh, «Назад», офлайн-экран, жизненный цикл |
| `lib/main.dart` | старт, User-Agent, входящие ссылки (`app_links`) |

**Ссылки.**
- Внутри приложения открываются `namo.tj`, `www.namo.tj` и `tntboard.net`, а также `*.smartpay.tj` (оплата) и `instagram.com` (OAuth, чтобы вернуться на `/ig/callback` с той же сессией).
- Ссылки на Telegram (`telegram.me`, `t.me`, `tg://`) открываются в самом Telegram. Если он не установлен, ссылка откроется в браузере.
- Всё остальное открывается во внешнем браузере. Добавить хост в приложение можно в `AppConfig`.

**Вход.**
1. Пользователь нажимает «Войти через Telegram», и открывается бот.
2. Когда он возвращается в приложение, оболочка шлёт странице события `focus` и `visibilitychange`. По ним `/login` сразу проверяет код.

Cookie `tb` и localStorage (избранное, черновики анкет) сохраняются между запусками.

**Метки для сайта.** По ним сайт может узнать приложение и подстроиться под него:
- User-Agent заканчивается на `NamoApp/<версия> (Android|iOS; build N)`;
- на `<html>` стоит класс `namo-app`.

Пример CSS на сайте: `.namo-app .get-app { display: none }`.

## Что сделать на стороне сайта

1. **Android App Links.** Положите `https://namo.tj/.well-known/assetlinks.json` с package `tj.namo.app` и SHA-256 отпечатком release-ключа:
   ```powershell
   keytool -list -v -keystore android\namo-release.jks -alias namo
   ```
2. **iOS Universal Links.**
   - Положите `https://namo.tj/.well-known/apple-app-site-association` с `appID` = `<TeamID>.tj.namo.app`.
   - В Xcode включите Associated Domains. Файл `ios/Runner/Runner.entitlements` уже готов, его нужно подключить через `CODE_SIGN_ENTITLEMENTS`.
3. **Вход в админку по passkey.** WebAuthn внутри WebView работает ненадёжно, поэтому админке лучше пользоваться браузером.

## Иконка и сплэш

Исходники лежат в `assets/brand/` и вырезаны из `branding/namo` в `talent-board-v2`. Перегенерировать:

```powershell
dart run flutter_launcher_icons
```

```powershell
dart run flutter_native_splash:create
```

Шрифты Montserrat и Libre Franklin (OFL) в `assets/fonts/` сконвертированы из `site/static/fonts`.

## Платные функции скрыты

App Store (правило 3.1.1) и Google Play разрешают продавать цифровые услуги внутри приложения только через свои платёжные системы и запрещают ссылки на оплату в другом месте. Поэтому в приложении (`AppConfig.hidePaidFeatures = true`):
- `/pay/…` и `*.smartpay.tj` не открываются ни внутри приложения, ни в браузере; пользователь видит «Эта страница недоступна в приложении» (`lib/web/link_policy.dart`);
- скрипт `lib/web/paid_features.dart` убирает со страниц кнопки и тексты оплаты: кабинет бренда, правила. Страницы `/me…` и `/rules` показываются после очистки, чтобы цена не мелькнула.

В боте и в обычном браузере оплата работает как раньше. Появится новое платное место на сайте — допишите его в `paid_features.dart`.

## Выпуск в магазины

Чек-лист, тексты, скриншоты и анкеты приватности: [store/README.md](store/README.md). Облачная сборка iOS и Android: [codemagic.yaml](codemagic.yaml). Ключ загрузки Android: `tool/create_upload_key.ps1`.
