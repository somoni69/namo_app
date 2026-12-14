# План выпуска NAMO (`tj.namo.app`) в App Store (инструкция для агента на macOS)

Документ составлен для автономного выполнения агентом на macOS с Xcode. Все пути указаны относительно корня репозитория `namo_app`.

---

## 0. Текущее состояние проекта (факты)

- **Bundle ID:** `tj.namo.app` (уже прописан в `ios/Runner.xcodeproj/project.pbxproj`, `IPHONEOS_DEPLOYMENT_TARGET = 15.0`).
- **Версия:** `pubspec.yaml` → `1.0.0+1` (для первой загрузки в App Store Connect можно оставить `1.0.0+1`; при повторных загрузках увеличивать build number).
- **Платные функции скрыты:** `AppConfig.hidePaidFeatures = true` (`lib/config.dart`), `/pay/*` и `*.smartpay.tj` заблокированы.
- **Firebase Cloud Messaging (FCM):**
  - Проект Firebase: **`namo-50852`** (Google Analytics выключена).
  - iOS App ID в Firebase: `1:417857920088:ios:31e631e7e1119edc5efe2d`.
  - Конфиг уже лежит на диске: `ios/Runner/GoogleService-Info.plist` — **НО ещё не добавлен в `project.pbxproj`**.
  - Dart-интеграция готова (`lib/push/push_service.dart`, `firebase_core: ^5.2.0`, `firebase_messaging: ^17.1.0`), `flutter analyze` = 0, `flutter test` = 22/22.
- **iOS-файлы, которые уже готовы на диске:**
  - `ios/Runner/Info.plist`: `ITSAppUsesNonExemptEncryption = false`, `FlutterDeepLinkingEnabled = false`, `UIBackgroundModes = [remote-notification]`, русские описания камеры/микрофона/фото, только портретная ориентация для iPhone.
  - `ios/Runner/PrivacyInfo.xcprivacy`: privacy manifest готов.
  - `ios/Runner/Runner.entitlements`: содержит `aps-environment = production` и `com.apple.developer.associated-domains` (`applinks:namo.tj`, `applinks:www.namo.tj`) — **НО ещё не привязан в `project.pbxproj` через `CODE_SIGN_ENTITLEMENTS`**.
- **Живые URL на сайте (уже отдают `200 OK`):**
  - Политика конфиденциальности: `https://namo.tj/privacy`
  - Удаление аккаунта: `https://namo.tj/delete-account`
  - Поддержка: `https://namo.tj/support`
  - Правила: `https://namo.tj/rules`
- **Демо-коды для ревьюера Apple (уже работают на проде `namo.tj`):**
  - Кабинет бренда: `Be7TCVwXVHBCgRbI`
  - Кабинет автора: `SUP0oR7UmaX2FECQ`
  - Где вводить: страница входа → ссылка **«Вход для проверки»** под кнопкой Telegram.

---

## 1. Проверка окружения на macOS

Выполни в терминале:
```bash
flutter doctor -v
xcodebuild -version
pod --version   # если проект использует CocoaPods; если SwiftPM — проверить SPM
flutter pub get
```
Убедись, что версия Flutter ≥ `3.50.1` (Dart `^3.14.0`, как в `pubspec.yaml`), а Xcode актуален для Firebase Apple SDK 13.

---

## 2. Доработка Xcode-проекта (`ios/Runner.xcodeproj/project.pbxproj`)

Сделай **две обязательные правки** в Xcode-проекте (через `xcodeproj` Ruby gem / скрипт или в Xcode UI, не ломая формат `project.pbxproj`):

1. **Подключить `ios/Runner/GoogleService-Info.plist` в бандл `Runner`:**
   - Добавить файл в группу `Runner` и в фазу **Copy Bundle Resources** таргета `Runner`.
   - Без этого `Firebase.initializeApp()` упадёт при старте на iOS.
2. **Подключить `ios/Runner/Runner.entitlements`:**
   - Установить `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;` во всех трёх build-конфигурациях таргета `Runner` (`Debug`, `Profile`, `Release`).
   - В `Debug`-профиле Xcode автоматически подставит `development` для `aps-environment` при наличии Automatic Signing, либо использовать `production` только для Release/App Store.
3. **Проверить `ios/Runner/AppDelegate.swift`:**
   - Убедиться, что нет конфликтов с `firebase_messaging` 17.1.0 (в 17.x `UIScene` и `UNUserNotificationCenter` поддерживаются из коробки; при необходимости проверить сборку и запуск на симуляторе).
4. **Проверить `DEVELOPMENT_TEAM` и подпись:**
   - Указать `DEVELOPMENT_TEAM` аккаунта Apple Developer (спросить у пользователя Team ID, если не выбран в Xcode) и включить `Automatic Signing` (или подготовить Distribution Certificate + App Store Provisioning Profile с capabilities **Push Notifications** и **Associated Domains**).

---

## 3. Настройка Apple Developer Portal + Firebase APNs

1. **App ID (`tj.namo.app`)** в [Apple Developer → Identifiers](https://developer.apple.com/account/resources/identifiers/list):
   - Создать (или открыть существующий) App ID `tj.namo.app`.
   - Включить capabilities:
     - **Push Notifications**
     - **Associated Domains**
2. **APNs Auth Key (`.p8`)** для доставки push-уведомлений на iOS:
   - В Apple Developer → **Keys** → создать ключ с включённым **Apple Push Notifications service (APNs)** → скачать `.p8`, записать **Key ID** и **Team ID**.
   - Загрузить `.p8` + Key ID + Team ID в Firebase Console:
     `https://console.firebase.google.com/project/namo-50852/settings/cloudmessaging` → раздел **Apple app configuration** (`NAMO iOS`, `tj.namo.app`) → **APNs Authentication Key**.
3. **Передать Team ID бэкендщику** для Universal Links (`https://namo.tj/.well-known/apple-app-site-association`):
   - Переменная на Railway: `APPLE_APP_ID=<TeamID>.tj.namo.app`.

---

## 4. Локальная проверка сборки и запуска

```bash
flutter analyze
flutter test
```
Затем проверить реальную iOS-сборку (симулятор + архив):
```bash
# Проверка компиляции и старта на iOS-симуляторе
flutter build ios --simulator --debug

# Проверка релизного архива .ipa (требуется активная подпись Apple Developer)
flutter build ipa --release
```
**Обязательная smoke-проверка на симуляторе / реальном iPhone:**
- [ ] Приложение стартует без крэша (`Firebase.initializeApp()` успешен).
- [ ] Главная `https://namo.tj` открывается, скролл и pull-to-refresh работают.
- [ ] Вход через демо-код `Be7TCVwXVHBCgRbI` («Вход для проверки») открывает кабинет бренда; нет кнопок/цен оплаты (`hidePaidFeatures = true`).
- [ ] Страница `/me/settings` → «Удаление аккаунта» доступна.
- [ ] На реальном iPhone: после входа появляется системный запрос на push-уведомления и уходит `POST /me/push/register` с `platform: "ios"`.

---

## 5. Создание приложения и загрузка в App Store Connect

1. В [App Store Connect](https://appstoreconnect.apple.com) создать новое приложение:
   - **Platform:** iOS
   - **Name:** `NAMO — авторы для брендов` (из `store/fastlane/metadata/ios/ru/name.txt`)
   - **Primary Language:** Russian (`ru`)
   - **Bundle ID:** `tj.namo.app`
   - **SKU:** `tj.namo.app`
2. Загрузить собранный `build/ios/ipa/namo_app.ipa` в TestFlight:
   - Через `xcrun altool --upload-app` / **Transporter** / `xcodebuild -exportArchive` / Xcode Organizer (или через Codemagic workflow `ios-release` в `codemagic.yaml`).
3. **Заполнить карточку приложения** строго из `store/fastlane/metadata/ios/ru/`:
   - `name.txt`, `subtitle.txt`, `promotional_text.txt`, `description.txt`, `keywords.txt`, `release_notes.txt`
   - `support_url.txt` → `https://namo.tj/support`
   - `marketing_url.txt` → `https://namo.tj`
   - `privacy_url.txt` → `https://namo.tj/privacy`
   - Категория: **Business** (дополнительная: Social Networking или пусто).
   - Цена: **Бесплатно (Free)**, доступность: все страны.
4. **Загрузить скриншоты** из `store/fastlane/screenshots/ru/`:
   - 6.9" Display: `1_iphone69_1.png` … `6_iphone69_6.png`
   - 6.5" Display: `1_iphone65_1.png` … `6_iphone65_6.png`
5. **Заполнить App Privacy** строго по `store/PRIVACY_FORMS.md` (раздел 2):
   - Tracking: **No**.
   - Data Linked to You: Name, Phone Number, Other User Contact Info, User ID, Photos or Videos, Other User Content, Customer Support, Purchase History, Other Data Types + **добавить `Device ID` (App Functionality)** для FCM push-токена.
   - Data Not Linked to You: Product Interaction (Analytics).
6. **Возрастной рейтинг (Age Rating):** по `store/PRIVACY_FORMS.md` (раздел 3) — **18+** (User-Generated Content = Yes).
7. **App Review Information → Notes:**
   - Взять шаблон из `store/REVIEW_NOTES.md` (Part A) и подставить реальные коды:
     - Brand demo code: `Be7TCVwXVHBCgRbI`
     - Creator demo code: `SUP0oR7UmaX2FECQ`
   - Упомянуть нативные функции: **native APNs/FCM push notifications**, Universal Links, native share sheet, PDF media kit downloads with session cookies, Telegram hand-off with auto-return, pull-to-refresh, offline screen.
   - Срок удаления аккаунта: сверить с текстом на `https://namo.tj/delete-account`.
   - Указать актуальные контакты разработчика (email + телефон).
8. **Выбрать билд из TestFlight** и нажать **Add for Review → Submit to App Review**.

---

## 6. Чек-лист готовности (Definition of Done)

- [ ] `ios/Runner/GoogleService-Info.plist` добавлен в `project.pbxproj` (Copy Bundle Resources).
- [ ] `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements` прописан в `project.pbxproj`.
- [ ] APNs Auth Key (`.p8`) загружен в Firebase (`namo-50852`).
- [ ] `flutter analyze` (0 ошибок), `flutter test` (все зелёные), `flutter build ipa --release` успешен.
- [ ] Билд загружен в App Store Connect, карточка, скриншоты, App Privacy, Age Rating (18+) и Review Notes с демо-кодами заполнены.
- [ ] Версия отправлена на **App Review** (и `APPLE_APP_ID` передан бэкендщику).
