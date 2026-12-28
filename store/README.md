# Выпуск NAMO в Google Play и App Store

Всё для карточек магазинов лежит здесь в формате fastlane:
- `fastlane/metadata/android/ru-RU/`: тексты, иконка 512, feature graphic 1024×500, 8 скриншотов;
- `fastlane/metadata/ios/`: тексты, категории, ссылки;
- `fastlane/screenshots/ru/`: скриншоты iPhone 6.9" (1320×2868) и 6.5" (1284×2778). iPad не нужен: приложение только для iPhone;
- `screens_src/`: снимки нативного приложения и сборка макетов: `python store/screens_src/build.py`.

Ответы для анкет приватности и возрастного рейтинга: [PRIVACY_FORMS.md](PRIVACY_FORMS.md). Заметки для проверки Apple и разбор рисков: [REVIEW_NOTES.md](REVIEW_NOTES.md).

## 0. Что сделать до отправки (блокеры)

Пункты 2–4 — для разработчика сайта, подробное ТЗ: [../docs/TZ-web-backend.md](../docs/TZ-web-backend.md).

| # | Что | Почему |
|---|---|---|
| 1 | ✅ **Сделано в приложении.** Платные функции скрыты: ТОП, оплата объявлений, платные контакты. `/pay/…` и SmartPay заблокированы (`lib/web/link_policy.dart`), тексты и кнопки оплаты убраны (`lib/web/paid_features.dart`). Если на сайте появятся новые платные места — дописать их в `paid_features.dart` | App Store 3.1.1 и правила платежей Google Play: цифровые услуги внутри приложения продаются только через их биллинг |
| 2 | Вход для проверяющих: код или ссылка, которые входят в отдельный демо-аккаунт | Вход возможен только через Telegram, а у проверяющего Apple его может не быть. Без входа приложение отклонят (2.1) |
| 3 | Публичная страница удаления аккаунта, например `/delete-account`: как удалить и в какой срок | Google Play требует ссылку на удаление аккаунта. Запрос в самом приложении уже есть: `/me/settings` → `/me/delete` |
| 4 | Страница поддержки `https://namo.tj/support` (сейчас 404) или другой адрес в `support_url.txt` | Обязательное поле App Store |
| 5 | Согласие авторов, чьи фото есть на скриншотах (Манижа, Саодат, Камила, Mannosh, Руслан, Дододжанов Максуд и две анкеты в нижнем ряду каталога), или замена скриншотов | Права на изображения |

Риск отказа Apple по правилу 4.2 («сайт в обёртке») высокий. Подробности и что поможет (push-уведомления, нативная нижняя навигация) — в REVIEW_NOTES.md.

## 1. Ключи и ссылки

1. Создать ключ загрузки Android (пароль вводите сами):
   ```powershell
   powershell -ExecutionPolicy Bypass -File tool\create_upload_key.ps1
   ```
   Сохраните `android/namo-upload.jks` и пароль в надёжном месте: без них не выпустить обновление.
2. На сайте (переменные Railway), затем проверить `https://namo.tj/.well-known/assetlinks.json`:
   - `ANDROID_SHA256`: SHA-256 ключа загрузки, который выведет скрипт;
   - после первой загрузки в Play добавить через запятую SHA-256 ключа подписи Google Play (Play Console → Целостность приложения → Подпись приложения).
3. Для iOS:
   - `APPLE_APP_ID=<TeamID>.tj.namo.app` на сайте;
   - в Xcode/Codemagic включить Associated Domains: файл `ios/Runner/Runner.entitlements` готов, подключить его через `CODE_SIGN_ENTITLEMENTS`.

## 2. Google Play

```powershell
flutter build appbundle --release
```

Файл: `build\app\outputs\bundle\release\app-release.aab`. Нужен `android/key.properties`: без него сборка подписывается debug-ключом, и Play её не примет.

Порядок в Play Console:
1. Создать приложение (язык по умолчанию русский, бесплатное).
2. Включить Play App Signing.
3. Загрузить AAB во «Внутреннее тестирование».
4. Заполнить карточку из `fastlane/metadata/android/ru-RU`.
5. Заполнить Data safety, рейтинг и целевую аудиторию 18+ по PRIVACY_FORMS.md.
6. Указать политику конфиденциальности `https://namo.tj/privacy` и ссылку на удаление аккаунта.
7. Новый личный аккаунт разработчика должен провести закрытый тест: 12 тестировщиков в течение 14 дней. Только потом откроется продакшен.

Автозагрузка: `fastlane supply --aab ... --metadata_path store/fastlane/metadata/android`.

## 3. App Store (без Mac)

iOS собирается в облаке Codemagic по [codemagic.yaml](../codemagic.yaml), workflow `ios-release` → TestFlight. Нужно:
1. Аккаунт Apple Developer ($99/год). В App Store Connect создать приложение с Bundle ID `tj.namo.app`.
2. Создать ключ App Store Connect API и подключить его в Codemagic как `NAMO_ASC`. Сертификаты и профиль Codemagic создаст сам.
3. Запустить `ios-release`, проверить сборку в TestFlight.
4. Заполнить карточку из `fastlane/metadata/ios/ru` и скриншоты из `fastlane/screenshots/ru`.
5. Заполнить App Privacy по PRIVACY_FORMS.md и вставить заметки для проверки из REVIEW_NOTES.md.

В проекте уже есть: только iPhone и портретная ориентация, `ITSAppUsesNonExemptEncryption = false`, манифест `PrivacyInfo.xcprivacy`, описания доступа к камере и фото на русском, иконка без альфа-канала.

## 4. Версии

Версия задаётся в `pubspec.yaml`, строка `version: 1.0.0+1` (имя+номер сборки). Номер сборки увеличивайте при каждой загрузке. Codemagic делает это сам.
