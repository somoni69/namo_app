# NAMO: privacy forms for Google Play and App Store

Derived from the site source (`talent-board-v2`): `site/templates/page_privacy.html` (https://namo.tj/privacy),
`page_rules.html`, `form_schema.json` (questions of `/add/*`), `web_form.html` + `webreq.py` (guest forms),
`app.py` (cookies, sessions, events), `igweb.py` / `ig.py` (Instagram), `dash.py` (`/me/settings`, `/me/delete`),
`sitepay.py` (SmartPay). Re-check this file whenever the form or the privacy page changes.

The app itself (Flutter shell, `tj.namo.app`) adds **no SDKs** for analytics, ads, crash reporting or push. Everything
below is collected by the website loaded in the WebView. If you add Firebase (push/Crashlytics), update both forms.

## 0. Facts these answers rely on

| What | Where in the site | Notes |
|---|---|---|
| Telegram user ID, first/last name, @username | login via bot code (`/login`, `/login/check/{token}`), Mini App (`/login/webapp`) | the account key. No email, no password |
| Author profile answers | `form_schema.json`: gender, age, name, city, Instagram/TikTok/YouTube/Telegram links and follower counts, audience age/gender, prices/packages, about, portfolio links, reach screenshot; models: body parameters (`params`, only 18+) | public part shown in catalog after moderation; age shown only for models 18+ |
| Brand request answers | camp, name, product, wanted kind, city, format, budget, need_n, audience, deadline | published after moderation |
| Photos / videos | `/add/upload` (up to 6 photos on the guest form; portfolio photos/videos via bot); EXIF and location stripped | uploads refused until age >= 18 is confirmed (`/add/age`) |
| Phone number, WhatsApp flag, Telegram nick, name | guest forms `web_form.html` (contact an author / brand request / author profile / reply) | **required** on guest forms; never published; shared only with separate consent |
| Contact-request and reply texts, reviews, complaints | `webreq.py`, bot | moderators see them in a closed CRM |
| Payment records: amount, status, receipt screenshot | bot + `/me/brand`, `/me/brand/requests`; SmartPay page for online payment | card data is entered on smartpay.tj, never on NAMO |
| Instagram (optional, read-only) | `/ig/connect` OAuth: account name, followers, media count, post insights, aggregated audience (country, city, age, gender) | token encrypted on server; disconnect deletes; Meta data-deletion callback `/ig/data-deletion` |
| Sessions | `sessions` table: device type + browser name (from User-Agent), date, shortened IP code | shown to the user in `/me/settings` |
| Anonymous counters | `events` table: profile views / "Связаться" clicks, visitor = short hash without IP | not linked to account |
| Cookies | `tb` (session), login nonce, `tb_src` (referral source, 30 days), `side` (home page choice), consent cookie (1 year), `nseen` (notifications), `/sent` flash cookie, Instagram OAuth state | all first-party, httpOnly. **No advertising cookies, no third-party trackers** |
| Local storage | guest favorites, compare list, profile draft | stays on the device |
| Retention | guest form data 12 months; backups 14 days on server (+ moderator copy in Telegram) | stated on /privacy |
| Deletion | logged in: `/me/settings` -> "Удаление аккаунта" -> "Запросить удаление" (`POST /me/delete`), moderator executes in `/admin/deletions`; guests: write to support in the bot with the phone number; Instagram: disconnect or Meta callback | see section 4 for gaps |

---

## 1. Google Play: Data safety

**Overview questions**

- Does your app collect or share any of the required user data types? **Yes**
- Is all of the user data collected by your app encrypted in transit? **Yes** (HTTPS only, `namo.tj`, HSTS-style secure cookies)
- Do you provide a way for users to request that their data is deleted? **Yes** (in-app request in Settings + web URL, see section 4)
- Independent security review: No (optional).

**About "shared"**: Play does not count as "sharing" a transfer the user initiates or explicitly consents to with a clear
expectation (e.g. a brand asks for a contact and the author/owner consented; an author publishes a public profile).
NAMO does not sell or transfer data to third parties for their own purposes. SmartPay receives card data directly on its own
page, not from the app. Therefore answer **Shared: No** for every type, and keep the explanation in the privacy policy.
If you prefer the conservative reading, mark *Name, Phone number, Other info, Photos* as Shared = Yes, purpose "App functionality".

| Play category -> data type | Collected | Shared | Processed ephemerally | Required / optional | Purposes |
|---|---|---|---|---|---|
| Personal info -> **Name** | Yes | No | No | Required (Telegram name; guest forms) | App functionality, Account management |
| Personal info -> **Phone number** | Yes | No | No | Optional for logged-in users; required on guest forms (no-login) | App functionality (moderator passes contact only with consent), Fraud prevention |
| Personal info -> **User IDs** | Yes (Telegram ID, @username) | No | No | Required | Account management, App functionality, Fraud prevention/security |
| Personal info -> **Other info** (age, gender, city, body parameters of models, social links and follower counts, prices, brand company details, Instagram account stats and aggregated audience) | Yes | No | No | Optional (only users who create a profile/request; Instagram only if connected) | App functionality |
| Personal info -> Email, Address, Race, Political/religious, Sexual orientation | No | | | | |
| Financial info -> **Purchase history** (amount/status of contact and announcement payments, receipt screenshot) | Yes | No | No | Optional (only payers) | App functionality, Account management |
| Financial info -> Credit/debit card, other financial | **No** (entered on smartpay.tj; users asked to hide card number on receipts) | | | | |
| Photos and videos -> **Photos** | Yes | No | No | Optional | App functionality |
| Photos and videos -> **Videos** | Yes (portfolio via bot, served at `/vid/...`) | No | No | Optional | App functionality |
| Messages -> **Other in-app messages** (texts of contact requests, replies, complaints, reviews submitted through site forms) | Yes | No | No | Optional | App functionality, Fraud prevention/security |
| App activity -> **App interactions** (profile views, "Связаться" clicks) | Yes | No | No | Required (automatic) | Analytics. Not linked to the account (hashed visitor) |
| App activity -> **Other user-generated content** (profile texts, brand requests, reviews) | Yes | No | No | Optional | App functionality |
| App activity -> Search history, Installed apps | No | | | | |
| Location (precise / approximate) | **No** (city is typed by the user and declared under Other info; IP only as a non-reversible short code for anti-spam) | | | | |
| Contacts, Calendar, Audio, Files, Health & fitness, Web browsing | No | | | | |
| App info and performance (crash logs, diagnostics) | No (no SDK). Change to Yes if Crashlytics/Sentry is added | | | | |
| Device or other IDs | No (only device type/browser name is stored for the "Where you are logged in" list; no advertising ID, no Android ID) | | | | |

**Data deletion URL (Play Console -> App content -> Data deletion / Account deletion):** see section 4. Until the site adds a
dedicated page, use `https://namo.tj/privacy` and add an anchor (`id="udalenie"`) to the "Как изменить или удалить данные"
heading so the URL is `https://namo.tj/privacy#udalenie`.

---

## 2. App Store: App Privacy ("nutrition label")

- Do you or your third-party partners collect data from this app? **Yes**
- **Tracking: No.** No data is combined with third-party data for advertising or shared with data brokers. No IDFA, so no
  App Tracking Transparency prompt is needed. (Do not add any ads/attribution SDK without revisiting this.)

### Data Linked to You

| Apple data type | Purposes | Notes |
|---|---|---|
| Contact Info -> **Name** | App Functionality | Telegram name, author/brand name |
| Contact Info -> **Phone Number** | App Functionality | consent-based sharing with counterpart |
| Contact Info -> **Other User Contact Info** | App Functionality | Telegram @username, social profile links, WhatsApp flag |
| Identifiers -> **User ID** | App Functionality | Telegram user ID |
| User Content -> **Photos or Videos** | App Functionality | portfolio, receipts |
| User Content -> **Other User Content** | App Functionality | profile and request texts, reviews, complaints |
| User Content -> **Customer Support** | App Functionality | messages to support in the bot (outside the app, declare anyway, conservative) |
| Purchases -> **Purchase History** | App Functionality | contact / announcement payments made outside the app (see REVIEW_NOTES 3.1.1) |
| Other Data -> **Other Data Types** | App Functionality | age, gender, city, model body parameters, follower counts, prices, Instagram insights and aggregated audience |

### Data Not Linked to You

| Apple data type | Purposes | Notes |
|---|---|---|
| Usage Data -> **Product Interaction** | Analytics | anonymous profile-view and click counters (hashed visitor, no IP) |

### Not collected
Health & Fitness, Financial Info (payment info, credit info), Location (precise and coarse), Sensitive Info, Contacts,
Browsing History, Search History, Diagnostics, Email Address, Physical Address, Device ID, Advertising Data, Emails or Text Messages.

Notes:
- "Sensitive Info" in Apple terms (racial/ethnic, sexual orientation, pregnancy, disability, religion, union, political,
  genetic, biometric) is not collected. Model body parameters are declared as Other Data.
- Passkeys (`site/passkeys.py`) are used only for the admin panel; the biometric never leaves the device -> not "biometric data".

---

## 3. Age rating and target audience

### Facts from the site
- Rules (`/rules`) and README: authors from 12 years may apply **only in the Telegram bot with parental consent and a moderator call**; minors' profiles are visible only to the moderator, never on the site or in the catalog.
- Web forms: questions with `when == "age_under_18"` are dropped from the site form (`app.py:2744`); `/add/age` refuses photo uploads until age >= 18 is confirmed and flags the user as a minor (`flag_minor`); "Авторам младше 18 лет форма на сайте не принимает анкету" (privacy page).
- Explicit / offensive content is forbidden by the rules; each profile is pre-moderated; "Пожаловаться на анкету" exists on profiles; authors can complain about / block a brand in the bot chat.

### Recommendation: target 18+ for the app
The app shows the public catalog (incl. model photos and parameters), lets adults contact each other and publish profiles; the minors flow lives in the Telegram bot with parental consent and is invisible on the site. Targeting the app at adults keeps it out of Google Families policy and the child-directed rules.

**Google Play -> Target audience and content:** age groups **18 and over** only. "Could your app unintentionally appeal to children?" -> No. Not in Designed for Families.

**IARC questionnaire (Play).** App type: "Utility, Productivity, Communication, or Other" (matches Play category Business; "Social" also acceptable). Answers:
- Violence, fear, sexuality, nudity, crude humour, profanity, drugs/alcohol/tobacco, gambling: **No** (rules forbid explicit content; model photos are fashion/portfolio, pre-moderated).
- Does the app allow users to interact or exchange content with other users? **Yes** (profiles, requests, replies; chat is via Telegram bot).
- Does the app share user-provided personal information with third parties/other users? **Yes** (public profile; contacts shared with consent).
- Does the app share the user's current physical location? **No**.
- Does the app allow purchases of digital goods? **No**, provided the payment flow is hidden in the app build (see REVIEW_NOTES). If you keep it, answer Yes.
- Unrestricted internet access / web browser? **No** (WebView restricted to namo.tj; other links open externally).
- Expected result: roughly PEGI 12 / ESRB Teen / USK 12 with "Users Interact" + "Shares Info". That is fine: the IARC rating and the target audience are separate.

**Google Play Child Safety Standards policy** applies to Social and Dating category apps. If you choose Play category
**Business** it does not formally apply, but because of UGC + models it is cheap insurance to publish a "Стандарты безопасности детей" section (no CSAE content, reporting via "Пожаловаться" and the bot, compliance with Tajik law, contact person) on the site and fill the Play declaration anyway.

**App Store age rating (2025+ questionnaire with 13+/16+/18+):**
- User-Generated Content: **Yes**. Messaging and Chat: **No** inside the app (chat happens in Telegram), but answer **Yes** if reviewers can reach the bot chat flow from the app (conservative).
- Advertising: No. Gambling, contests, violence, sexual content/nudity, mature themes, medical, alcohol/tobacco/drugs, profanity: **None**.
- Unrestricted Web Access: **No**.
- Age assurance / parental controls: No in-app.
- If the computed rating is below 18+, set the age rating override to **18+** to match the Play target audience and the site rule "photos only from 18".

---

## 4. Account deletion (blocking for both stores)

### What exists
- **In-app initiation exists**: `/me/settings` -> section "Удаление аккаунта" -> "Запросить удаление" (`POST /me/delete`, `site/dash.py:883`). The request can be cancelled. A moderator executes it in `/admin/deletions` (`dash.py:990-1053`): profiles, requests, channel posts and personal data are wiped (`wipe_queue`, bot job `deluser:`), payment records stay anonymised, only Telegram ID + date remain (documented on /privacy).
- Instagram: disconnect in `/me/instagram`, Meta deauthorize/data-deletion callbacks with a status page `/ig/deletion`.
- Guests (no account): "напишите в поддержку в боте или модератору, назовите номер телефона".

### Gaps the site must fix before submission
1. **Public deletion URL for Google Play** (must work without installing the app and without logging in). Add `https://namo.tj/delete-account`
   (add `"delete-account": "Удаление аккаунта"` to `PAGES` in `site/app.py:5072` and a `templates/page_delete-account.html`, or a dedicated route) that states: the app/developer name (NAMO, Webrand); the steps (Войти -> Кабинет -> Настройки -> "Удаление аккаунта" -> "Запросить удаление", or write to @namotj_bot); what is deleted (profiles, requests, posts, photos/videos, contacts, Instagram data, sessions); what is kept and for how long (anonymous payment records; Telegram ID + date of deletion/blocking/minor flag; backups up to 14 days); the processing time.
   Until then, at minimum add `id="udalenie"` to the deletion heading on `/privacy`.
2. **State the processing time** in `dash_settings.html` and on /privacy (e.g. "в течение 7 дней"). Apple 5.1.1(v) accepts a reviewed deletion only if the user is told what happens and when; an unbounded "модератор удалит" is a rejection risk. Better: auto-execute requests not handled within N days, or let the user confirm deletion directly and only keep moderator review for edge cases (blocked users, minors).
3. **Make the button reachable in 2 taps** from the app: settings is at `/me/settings`; make sure the cabinet nav shows "Настройки" on mobile width and mention the path in REVIEW_NOTES (already done).
4. **Play "Data deletion" (optional data without account deletion)**: describe on the same page how to delete a single profile ("Мои анкеты" in the bot) and Instagram data (disconnect), and how guests delete a form submission (support + phone).
5. **Support URL**: `store/fastlane/metadata/ios/ru/support_url.txt` points to `https://namo.tj/support`, which **does not exist yet** (`/{page}` returns 404 for unknown pages). Add a `support` page with the bot contact (@namotj_bot), the `SUPPORT_CONTACT` handle, working hours (9:00-21:00, from bot.py), Webrand contacts, and links to /rules, /privacy, /delete-account. Or change the txt to an existing URL before upload.
6. Optional but recommended: add `/pay/` to `APP_LINK_EXCLUDE` (`site/app.py:2522`) - see REVIEW_NOTES.
