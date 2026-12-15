# NAMO: App Review notes and store-policy risks

Part A is the text to paste into App Store Connect -> App Review Information -> Notes (and Play Console -> App access).
Part B is internal: risks and the exact site changes needed before submission. Site source: `talent-board-v2/site`.

---

## Part A. Notes for the reviewer (native app, December 2026, payments via SmartPay as is)

Paste into App Store Connect -> App Review Information. Fill the three `<...>` fields before sending.

Sign-In Information: tick "Sign-in required". Apple's form has only username/password fields,
and our reviewer login is a single code, so put `review` in User name, the brand code
`Be7TCVwXVHBCgRbI` in Password, and explain in Notes (below).

Contact Information: first/last name, phone, email of the person who answers Apple (<fill>).

Notes:

```
NAMO is a moderated marketplace in Tajikistan that connects brands with content creators
(bloggers, models, SMM specialists, hosts, photographers, makeup artists). The app is fully
native (Flutter), in Russian. Browsing the feed, search, creator profiles and brand requests
does not require an account.

HOW TO SIGN IN (no phone number or Telegram needed)
  1. Open the "Профиль" tab and tap "Войти".
  2. At the bottom of the sign-in screen tap "Вход для проверки".
  3. Enter the code from the Password field: Be7TCVwXVHBCgRbI (demo brand account).
     To see the creator side, sign out and use the code SUP0oR7UmaX2FECQ (demo creator account).
The demo accounts are isolated: messages and requests sent from them do not reach real users.

WHAT TO TRY
- "Лента": swipe creator cards, open a profile, save to favorites, "Пожаловаться на анкету".
- "Поиск": filters by category, city, price, verified stats.
- "Заявки": brand requests; creators reply to them.
- "Чат": conversations between brands and creators.
- "Профиль": own profile/request, notifications, settings, support, rules, privacy policy.

ACCOUNT DELETION
"Профиль" -> "Поддержка" -> "Удаление аккаунта". Also at https://namo.tj/delete-account.
The request is processed within <N> days.

USER-GENERATED CONTENT SAFETY
Every profile and brand request is pre-moderated before it is published. Users can report a
profile ("Пожаловаться на анкету") and report or close a chat; moderators review reports.
Rules: https://namo.tj/rules   Support: https://namo.tj/support

PAYMENTS
Two optional services are paid through SmartPay, a licensed payment processor in Tajikistan
(local bank cards and e-wallets in TJS); the payment page opens in Safari over the app:
  1. "Разговор": a brand pays 2 TJS to send the first message to a creator in order to
     arrange a paid photo/video shoot or advertising work. The work itself is agreed and
     paid between the brand and the creator outside the app; NAMO takes no commission.
  2. "Поднять в ТОП": a creator pays to show their profile at the top of the catalog for 7 days.
The demo accounts can open these screens; please do not complete a payment.

NATIVE FEATURES
Native screens and navigation (not a web view), push notifications (APNs via Firebase),
native photo picker and camera for profile photos, universal links for namo.tj, share sheet,
pull-to-refresh, offline handling.

Contact: Webrand, https://webrand.tj, <email>, <phone>.
```

Play Console -> App content -> **App access**: "All or some functionality is restricted" -> add the same instructions
(Name: "Reviewer access", username field: not used, password: the access code).

---

## Part B. Internal: what the site must do and why

### B1. Reviewer sign-in (blocker for Apple, strongly recommended for Google)

Today the only user sign-in is the Telegram bot code (`/login` -> `/login/check/{token}`, `site/app.py:4169-4296`) or
the Telegram Mini App (`/login/webapp`). Apple requires a working demo account (Guideline 2.1); reviewers usually have no
Telegram, and asking them to install it is a common rejection.

The existing **`DEMO` mode is not usable for this**: `DEMO=1` (`site/app.py:66`) is a whole-site switch with fake profiles,
the bot disconnected and login impossible (`/demo` page says "войти нельзя"). The app is hard-wired to `https://namo.tj`.

What to add on the site (small, contained):
1. Env `REVIEW_CODES` = `code1:uid1,code2:uid2` mapping long random codes (>= 12 chars) to two dedicated demo user IDs
   (use IDs that cannot be real Telegram users, e.g. negative numbers or a reserved range, so the bot never messages them).
2. On `login.html`, a small link "Вход для проверки" that reveals a code field; `POST /login/review` checks the code with
   `hmac.compare_digest`, rate-limits (add to `LIMITS` in `app.py:175`), calls `new_session(uid, ...)` + `set_session_cookie`.
   Show the link only when `REVIEW_CODES` is set (and optionally only to the `NamoApp/` User-Agent).
3. Seed the demo users: role brand with a company, a published demo creator profile (stock photos you own), one demo request.
4. Isolation: like the DEMO guard at `app.py:796`, make leads/contact requests/replies/favorites from demo IDs not reach the
   bot queue or real authors (or reach a test moderator chat only). Hide demo profiles from the public catalog.
5. Remove or rotate the codes after approval; keep them working during every review.

### B2. Guideline 4.2 (Minimum Functionality / repackaged website) - HIGH risk on iOS

The app is a WebView around namo.tj (`lib/screens/web_shell.dart`). Native value today: Telegram hand-off with auto-return,
deep links, share sheet, downloads with cookies, pull-to-refresh, offline screen, native splash. Apple regularly rejects
"website in a wrapper" apps under 4.2 / 4.2.2. Google Play is less strict (Webview spam policy applies only to apps that
are not owned by the site owner - you own namo.tj, so low risk on Play).

To reduce the risk before the first iOS submission, add at least two of:
- **Push notifications** (APNs/FCM): new brand requests for authors, replies/contacts for brands, moderation decisions. These
  are currently Telegram-only (`dash_settings.html` "Уведомления в Telegram"), so native push is a genuine app-only feature.
- **Native bottom tab bar** (Каталог, Заявки, Избранное, Кабинет) driving the WebView, plus a native "Избранное" badge.
- **Native photo picker/camera** with on-device compression for profile uploads (`/add/upload`).
- Biometric quick unlock of the session, offline caching of favorites.
Also: make sure the site hides "Скачайте приложение"-style banners and the site footer/header chrome that duplicates app UI
when `html.namo-app` is set, so the app does not look like Safari.

### B3. Guideline 4.8 (Login services) - MEDIUM risk on iOS

Telegram is a third-party login and the only way to create/sign in to an account. 4.8 requires an equivalent option that
limits data to name/email, lets the user hide email, and does not track (Sign in with Apple qualifies). Telegram sign-in
does not share email, and NAMO does not track, but it does share the Telegram ID/username, so a reviewer can still flag it.
Options: (a) argue that NAMO is built on Telegram (chats, moderation and notifications all run through the NAMO bot, so a
Telegram account is functionally required, similar to the 4.8 exception for clients of a specific third-party service);
(b) add Sign in with Apple that creates a web account and later links Telegram. Prepare (a) as a reply in Resolution Center;
budget (b) if rejected.

### B4. Guideline 3.1.1 / 3.1.3 (payments) and Google Play Payments policy - HIGH risk

What is sold today (all outside Apple IAP / Google Play Billing):

| Product | Where the purchase is initiated | Payment | Digital? |
|---|---|---|---|
| **"⭐ ТОП" profile promotion**, default 30 TJS for 7 days, half price for new profiles (`bot.py:17782-17880`, `price_top`, `top_days`) | Telegram bot ("Моя анкета" -> "⭐ Поднять в ТОП") -> link `https://namo.tj/pay/<token>` -> SmartPay page; return to `/pay/done?k=top` (`site/sitepay.py`) | SmartPay (cards, wallets) | Yes: in-catalog placement and "ТОП" badge, consumed inside the app |
| **Paid brand announcement** (publication of a brand request in the channel + broadcast to authors) | Web: `/me/brand/requests` button "Оплатить N сомони" -> `/pay/<token>` (`templates/dash_brand_requests.html:41,51`; data from `dash.py:687`) | SmartPay | Yes: digital listing/distribution |
| **Paid contact via moderator** / contact packs / credits (`app.py:2378-2420` `price_table`, `contact_offer`) | Bot sends payment details; web shows "Оплатите контакт: ... Реквизиты пришли вам в бот" (`dash.py:320-328` -> `dash_brand.html:14-19`), "К оплате: X TJS" (`dash_brand_requests.html:25`), "Контактов на счёте" (`dash_brand.html:19`), "Потрачено на контакты" (`dash_brand.html:32`) | Manual transfer + receipt screenshot | Yes: unlocking contact information |

All three are digital goods/services consumed in the app, so if they can be bought or are promoted from inside the app,
Apple requires IAP (3.1.1) and forbids buttons/links/calls to action to other purchase methods (outside the US storefront;
Tajikistan is not covered by the US anti-steering exception). Google Play requires Play Billing for digital goods and does
not offer alternative/user-choice billing in Tajikistan. None of this falls under the "physical goods / services consumed
outside the app" or "person-to-person services" exceptions: the creator's actual work (paid by the brand directly to the
creator, no commission) is fine; NAMO's own promotion/contact/listing fees are not.

**Recommendation: hide every paid flow in both app builds (iOS and Android) and say "no paid features" in review notes.**
Users keep paying in Telegram / on the website in a regular browser; the app neither links to nor mentions it.

How the site detects the app:
- User-Agent contains `NamoApp/<version> (iOS; build N)` or `NamoApp/<version> (Android; build N)` (`namo_app/lib/main.dart:28`).
  Detect server-side: `IN_APP = "NamoApp/" in ua`, `IN_IOS_APP = re.search(r"NamoApp/[\d.]+ \(iOS", ua)`. Expose as a
  template global in `render()` (`app.py:~1786`). Server-side is preferred: no flash of content, and routes can be blocked.
- `html.namo-app` class is added by the app via JS after load (`lib/web/native_bridge.dart:22`) - use only as a CSS backup.

Exact site changes (when `IN_APP`):
1. `site/templates/dash_brand_requests.html` line 25 (`К оплате ... Реквизиты пришли вам в бот`), line 41 (`Объявление прошло
   проверку. Оплатите N сомони ...`) and line 51 (button `Оплатить N сомони` -> `/pay/<token>`): do not render. Replace the
   status with a neutral "Ожидает публикации" without price, link or instructions.
2. `site/dash.py:320-328`: do not add the `kind: "pay"` / `"wait"` todo items ("Оплатите контакт", "Реквизиты пришли вам в
   бот", "Открыть бота"); `dash_brand.html:19` ("Контактов на счёте") and `:32` ("Потрачено на контакты"): hide.
3. `site/sitepay.py` `GET /pay/{token}` and `GET /pay/done`: for `IN_APP`, do not redirect to SmartPay; render a neutral
   page ("Эта страница недоступна в приложении") with no price, no link to the bot/website and no "pay elsewhere" hint.
   Keep `POST /pay/smartpay/hook` unchanged.
4. `site/templates/page_rules.html` lines 28-30 (contact "может быть платным", "Точную цену и условия бот показывает до
   оплаты", check/receipt rules): in the app show a shortened version without prices/payment instructions, or keep only the
   sentence "Размещение анкет и заявок, отклики и переписка ... бесплатны". `page_privacy.html` "Об оплате" bullet may stay
   (it is a disclosure, not a call to action).
5. Any place that offers "⭐ Поднять в ТОП" / "Продлить ТОП" on the web (today only in the bot; keep it that way). The "ТОП"
   badge on profiles (`profile.html:35`) and the `/top` page are fine: no purchase CTA.
6. Bot links into the app: Telegram messages from the bot contain `https://namo.tj/pay/<token>`; with Universal Links /
   App Links these open **in the app**. Add `"/pay/"` to `APP_LINK_EXCLUDE` (`site/app.py:2522`) so the AASA excludes it;
   on Android the manifest intent filter (`android/app/src/main/AndroidManifest.xml:36-42`) claims every path - restrict it to
   path prefixes (`/p/`, `/b/`, `/catalog`, `/podborki`, `/blog`, `/me`, `/requests`, `/top`, `/add`, `/`...) or handle
   `/pay/` in `LinkPolicy` by opening the system browser *only on Android*; the server-side block in item 3 covers both anyway.
7. App side (not site): remove `smartpay.tj` from `AppConfig.isPassThroughHost` (`lib/config.dart`) or at least for iOS, so a
   SmartPay page can never load inside the WebView.

If you later want to sell ТОП inside the app, it must be an auto-renewing or non-renewing IAP (Apple) and a Play Billing
product, with server-side receipt validation feeding the same `top` logic in the bot - a separate project.

### B5. User-generated content (Apple 1.2, Play UGC policy) - LOW risk, already mostly covered
Required: content filtering/moderation (every profile and request pre-moderated - yes), reporting (`Пожаловаться на
анкету` on profiles, report in chat - yes), blocking abusive users (author can complain and the brand can no longer write -
yes; brands blocking authors is not obvious - consider adding), published contact info (needs the `/support` page),
terms the user agrees to (consent checkbox + `/rules`). Make sure the "Пожаловаться" button is visible in the app UI on
profile pages and mention it in the notes (done in Part A).

### B6. Other checks before submission
- `support_url.txt` -> `https://namo.tj/support` must exist (see PRIVACY_FORMS.md section 4.5).
- Account deletion timeline and public deletion URL (PRIVACY_FORMS.md section 4).
- Set `APPLE_APP_ID=<TeamID>.tj.namo.app` and `ANDROID_SHA256=<Play App Signing SHA-256>` on the server, otherwise
  `/.well-known/*` return 404 and deep links will not verify.
- README of the site still mentions `tntboard.net` / `@tntboard_bot`; the app uses `@namotj_bot` (`lib/config.dart`). Verify
  the bot username before pasting the notes.
- Screenshots must show the app with demo/consented profiles only (no real minors - minors are never public anyway).

---

## Part C. Store metadata decisions

- **Primary category: Business (App Store `BUSINESS`, Play "Business").** The core job is B2B: brands find and hire creators,
  post paid-work requests, compare prices and verified stats. Business also keeps the app out of Play's Social-category
  Child Safety Standards obligations and sets reviewer expectations away from "social network".
- **Secondary category: Lifestyle (`LIFESTYLE`).** Creators, models, makeup artists and photographers are a lifestyle/fashion
  audience and search there. Social Networking was rejected: there is no feed or friend graph in the app and it attracts
  stricter UGC/social review.
- **Age:** 18+ target audience on Play; App Store rating 18+ (override if the questionnaire computes lower). Reasons in
  PRIVACY_FORMS.md section 3.
- **Name/title:** "NAMO — авторы для брендов" (25 chars) on both stores. Keywords (96/100 chars) do not repeat "авторы"
  from the name; "бренд" is kept because Apple matches word forms poorly in Russian. Verify the nav labels quoted in Part A
  ("Войти", "Кабинет", "Настройки") against the live site before pasting.
- Listing text does not mention ТОП, paid contacts or announcements (hidden in the app, see B4) and does not claim
  "everything is free": it states that profiles, replies and chat via the bot are free and there is no commission.
