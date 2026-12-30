import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../page/site_page.dart';
import '../pay/pay_flow.dart';
import '../ui/kit.dart';
import 'login_screen.dart';
import '../ui/dialogs.dart';

/// Профиль: кабинет автора или бренда. Гостю — вход и «Создать анкету».
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Future<void> _open(String path, String title) async {
    await Nav.open(context, path, title: title);
    await Session.instance.refresh();
  }

  /// Сайт отправляет SMS и ведёт на ввод кода, потом — в настройки.
  Future<void> _confirmPhone() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SitePageScreen(url: SiteHttp.instance.resolve('/me/phone'), title: 'Подтвердите номер', post: true),
      ),
    );
    await Session.instance.refresh();
  }

  Future<void> _logout() async {
    final ok = await confirmDialog(
      context,
      icon: Icons.logout_rounded,
      title: 'Выйти из аккаунта?',
      text: 'Чтобы вернуться, понадобятся номер и пароль или вход через Telegram.',
      ok: 'Выйти',
      danger: true,
    );
    if (ok) await NamoApi.logout();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Brand.studio,
      child: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Session.instance,
          builder: (context, _) {
            final s = Session.instance;
            final me = s.me;
            return RefreshIndicator(
              color: Brand.red,
              onRefresh: s.refresh,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 40),
                children: [
                  PageTitle(
                    'Профиль',
                    action: me == null
                        ? null
                        : NotificationBell(
                            count: s.unreadNotes,
                            onPressed: () => _open('/me/notifications', 'Уведомления'),
                          ),
                  ),
                  if (!s.loaded)
                    const Padding(padding: EdgeInsets.only(top: 80), child: Loading())
                  else if (me == null)
                    _Guest(onLogin: () => LoginScreen.show(context), onOpen: _open)
                  else
                    _Cabinet(me: me, onOpen: _open, onLogout: _logout, onConfirmPhone: _confirmPhone),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Guest extends StatelessWidget {
  const _Guest({required this.onLogin, required this.onOpen});
  final VoidCallback onLogin;
  final Future<void> Function(String, String) onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Вы автор или бренд?', style: BrandText.display(size: 22, weight: 800, color: Colors.white)),
                const SizedBox(height: 6),
                Text(
                  'Автор размещает анкету — бренды находят его в каталоге. Бренд пишет авторам и размещает объявления.',
                  style: BrandText.body(size: 15, color: const Color(0xE6FFFFFF)),
                ),
                const SizedBox(height: 16),
                Btn('Войти', kind: BtnKind.white, onPressed: onLogin),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Item(
            icon: Icons.person_add_alt_1_outlined,
            title: 'Создать анкету автора',
            onTap: () => onOpen('/add', 'Анкета'),
          ),
          _Item(
            icon: Icons.campaign_outlined,
            title: 'Разместить объявление бренда',
            onTap: () => onOpen('/add/brand', 'Объявление'),
          ),
          _Item(icon: Icons.bookmark_border_rounded, title: 'Сохранённые', onTap: () => onOpen('/favorites', 'Сохранённые')),
          _Item(icon: Icons.emoji_events_outlined, title: 'Лучшие авторы', onTap: () => onOpen('/top', 'Лучшие авторы')),
          _Item(icon: Icons.storefront_outlined, title: 'Бренды', onTap: () => onOpen('/companies', 'Бренды')),
          _Item(icon: Icons.collections_bookmark_outlined, title: 'Подборки', onTap: () => onOpen('/podborki', 'Подборки')),
          _Item(icon: Icons.menu_book_outlined, title: 'Блог', onTap: () => onOpen('/blog', 'Блог')),
          _Item(icon: Icons.help_outline_rounded, title: 'Поддержка', onTap: () => onOpen('/support', 'Поддержка')),
          _Item(icon: Icons.description_outlined, title: 'Правила', onTap: () => onOpen('/rules', 'Правила')),
          _Item(
            icon: Icons.lock_outline_rounded,
            title: 'Политика конфиденциальности',
            onTap: () => onOpen('/privacy', 'Политика'),
          ),
        ],
      ),
    );
  }
}

class _Cabinet extends StatelessWidget {
  const _Cabinet({required this.me, required this.onOpen, required this.onLogout, required this.onConfirmPhone});
  final Me me;
  final Future<void> Function(String, String) onOpen;
  final VoidCallback onLogout;
  final VoidCallback onConfirmPhone;

  @override
  Widget build(BuildContext context) {
    final published = me.statusCode == 'published' || me.status.toLowerCase().contains('опублик');
    final needsAction = me.statusCode == 'unpaid' || me.statusCode == 'expired';
    final kpis = me.kpis.where((k) => k.value.isNotEmpty).take(2).toList();
    final tip = me.tips.isNotEmpty ? me.tips.first : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 92,
                  height: 112,
                  child: NetImage(me.photo ?? '', placeholder: initials(me.name.isEmpty ? 'N' : me.name)),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(me.name.isEmpty ? 'Ваш кабинет' : me.name, style: BrandText.display(size: 26, weight: 900)),
                    const SizedBox(height: 4),
                    Text(
                      me.isBrand
                          ? 'Бренд'
                          : me.isCreator
                          ? 'Автор'
                          : 'Аккаунт NAMO',
                      style: BrandText.body(size: 16),
                    ),
                    if (me.status.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      published
                          ? Tag(me.status)
                          : needsAction
                          ? Tag(me.status, color: Brand.red, bg: Ui.redSoft)
                          : Tag(me.status, color: Brand.ink2, bg: Brand.sheet),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          // Анкета с тем же номером уже есть в боте: подключить Telegram — и аккаунт станет один.
          if (me.botTwin)
            _HintCard(
              title: 'У вас уже есть анкета в боте NAMO?',
              text: 'В ней указан ваш номер. Подключите Telegram: анкета и чаты станут общими.',
              button: 'Подключить Telegram',
              icon: Icons.send_rounded,
              onTap: () => onOpen('/me/telegram', 'Один аккаунт'),
            ),
          if (me.phoneAsk.isNotEmpty)
            _HintCard(
              title: 'Подтвердите номер',
              text: me.phoneAsk,
              button: 'Получить код',
              icon: Icons.sms_outlined,
              onTap: onConfirmPhone,
            ),
          if (me.role == 'none')
            _RedCard(
              title: 'Кто вы в NAMO?',
              text: 'Выберите роль: автор размещает анкету, бренд ищет авторов и размещает объявления.',
              button: 'Выбрать',
              onTap: () => onOpen('/me', 'Кабинет'),
            )
          else if (needsAction || me.payProfile != null)
            _RedCard(
              title: me.payProfile?.title.isNotEmpty == true
                  ? me.payProfile!.title
                  : (me.statusCode == 'expired'
                        ? 'Анкета скрыта: срок закончился'
                        : 'Анкета одобрена: осталось выбрать срок'),
              text: me.payProfile?.hint.isNotEmpty == true
                  ? me.payProfile!.hint
                  : (me.statusCode == 'expired'
                        ? 'Продлите — анкета сразу появится снова.'
                        : '1, 3 или 12 месяцев. После оплаты анкета сразу появится в каталоге и в Telegram-канале.'),
              button: me.payProfile?.actionLabel.isNotEmpty == true
                  ? me.payProfile!.actionLabel
                  : (me.statusCode == 'expired' ? 'Продлить' : 'Выбрать срок'),
              onTap: () => onOpen(me.payProfile?.href ?? '/me/creator/profile', 'Моя анкета'),
            )
          else if (me.isCreator && !me.hasProfile)
            _RedCard(
              title: 'Создайте анкету',
              text: me.createHint.isNotEmpty ? me.createHint : 'По ней бренды найдут вас в каталоге.',
              button: 'Создать анкету',
              onTap: () => onOpen('/add', 'Анкета'),
            )
          else if (tip != null)
            _RedCard(
              title: tip.title,
              text: tip.hint.isEmpty ? 'Брендам проще выбрать, когда анкета заполнена.' : tip.hint,
              button: 'Дополнить анкету',
              onTap: () => onOpen(tip.href, 'Моя анкета'),
            )
          else if (me.isCreator && me.tipsNote.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(18)),
              child: Text(me.tipsNote, style: BrandText.body(size: 15, color: Brand.ink2)),
            )
          else if (me.isBrand)
            _RedCard(
              title: 'Найдите автора',
              text: 'Разместите объявление — подходящие авторы откликнутся сами.',
              button: 'Разместить объявление',
              onTap: () => onOpen('/add/brand', 'Объявление'),
            ),
          if (me.topOffer != null)
            ...[const SizedBox(height: 12), _TopCard(offer: me.topOffer!)]
          else if (me.payTop != null)
            ...[
              const SizedBox(height: 12),
              _TopCard(
                offer: TopOffer(
                  title: me.payTop!.title.isNotEmpty ? me.payTop!.title : me.payTop!.payTitle,
                  notes: [if (me.payTop!.note.isNotEmpty) me.payTop!.note],
                  actions: [me.payTop!],
                ),
              ),
            ],
          if (kpis.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                for (final k in kpis)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(k.value, style: BrandText.display(size: 30, weight: 900)),
                        Text(k.label.toLowerCase(), style: BrandText.body(size: 14, color: Brand.ink3)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          const Divider(height: 1, thickness: 1, color: Brand.line),
          if (me.isCreator) ...[
            _Item(
              icon: Icons.account_circle_outlined,
              title: 'Моя анкета',
              onTap: () => onOpen('/me/creator/profile', 'Моя анкета'),
            ),
            if (me.profileUrl != null)
              _Item(
                icon: Icons.visibility_outlined,
                title: 'Как видит бренд',
                onTap: () => Nav.open(context, me.profileUrl!),
              ),
            _Item(
              icon: Icons.event_available_outlined,
              title: 'Календарь занятости',
              onTap: () => onOpen('/me/creator/calendar', 'Календарь занятости'),
            ),
            _Item(
              icon: Icons.bar_chart_rounded,
              title: 'Статистика',
              onTap: () => onOpen('/me/creator/stats', 'Статистика'),
            ),
            _Item(
              icon: Icons.picture_as_pdf_outlined,
              title: 'Медиакит',
              onTap: () => onOpen('/me/creator/kit', 'Медиакит'),
            ),
          ],
          if (me.isBrand) ...[
            _Item(
              icon: Icons.workspace_premium_outlined,
              title: me.contactsLeft != null ? 'Подписка · контактов: ${me.contactsLeft}' : 'Подписка',
              onTap: () => onOpen('/me/brand/plan', 'Подписка'),
            ),
            _Item(
              icon: Icons.ads_click_outlined,
              title: 'Реклама',
              onTap: () => onOpen('/me/brand/promo', 'Реклама'),
            ),
            _Item(
              icon: Icons.campaign_outlined,
              title: 'Мои объявления',
              onTap: () => onOpen('/me/brand/requests', 'Мои объявления'),
            ),
            _Item(
              icon: Icons.add_circle_outline_rounded,
              title: 'Разместить объявление',
              onTap: () => onOpen('/add/brand', 'Объявление'),
            ),
            _Item(
              icon: Icons.list_alt_rounded,
              title: 'Списки избранного',
              onTap: () => onOpen('/me/brand/favorites', 'Списки избранного'),
            ),
            _Item(
              icon: Icons.business_outlined,
              title: 'Компания',
              onTap: () => onOpen('/me/brand/company', 'Компания'),
            ),
          ],
          _Item(
            icon: Icons.more_horiz_rounded,
            title: 'Настройки и помощь',
            onTap: () => onOpen('/me/settings', 'Настройки'),
          ),
          const SizedBox(height: 26),
          Text('Ещё', style: BrandText.display(size: 18, weight: 800)),
          const SizedBox(height: 4),
          _Item(icon: Icons.bookmark_border_rounded, title: 'Сохранённые', onTap: () => onOpen('/favorites', 'Сохранённые')),
          _Item(icon: Icons.emoji_events_outlined, title: 'Лучшие авторы', onTap: () => onOpen('/top', 'Лучшие авторы')),
          _Item(icon: Icons.storefront_outlined, title: 'Бренды', onTap: () => onOpen('/companies', 'Бренды')),
          _Item(icon: Icons.collections_bookmark_outlined, title: 'Подборки', onTap: () => onOpen('/podborki', 'Подборки')),
          _Item(icon: Icons.menu_book_outlined, title: 'Блог', onTap: () => onOpen('/blog', 'Блог')),
          _Item(icon: Icons.help_outline_rounded, title: 'Поддержка', onTap: () => onOpen('/support', 'Поддержка')),
          _Item(icon: Icons.logout_rounded, title: 'Выйти', onTap: onLogout, last: true),
        ],
      ),
    );
  }
}

/// Спокойная подсказка про аккаунт: подключить Telegram, подтвердить номер.
class _HintCard extends StatelessWidget {
  const _HintCard({required this.title, required this.text, required this.button, required this.icon, required this.onTap});
  final String title;
  final String text;
  final String button;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: BrandText.display(size: 18, weight: 800)),
          const SizedBox(height: 6),
          Text(text, style: BrandText.body(size: 15)),
          const SizedBox(height: 14),
          Btn(button, kind: BtnKind.dark, height: 46, icon: icon, onPressed: onTap),
        ],
      ),
    );
  }
}

class _RedCard extends StatelessWidget {
  const _RedCard({required this.title, required this.text, required this.button, required this.onTap});
  final String title;
  final String text;
  final String button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: BrandText.display(size: 21, weight: 800, color: Colors.white)),
          const SizedBox(height: 6),
          Text(text, style: BrandText.body(size: 15, color: const Color(0xE6FFFFFF))),
          const SizedBox(height: 16),
          Btn(button, kind: BtnKind.white, onPressed: onTap),
        ],
      ),
    );
  }
}

class _TopCard extends StatelessWidget {
  const _TopCard({required this.offer});
  final TopOffer offer;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Tag('ТОП', color: Colors.white, bg: Brand.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  offer.title.isNotEmpty ? offer.title : 'Поднимите анкету в ТОП',
                  style: BrandText.display(size: 17, weight: 800),
                ),
              ),
            ],
          ),
          for (final note in offer.notes) ...[
            const SizedBox(height: 8),
            Text(note, style: BrandText.body(size: 14)),
          ],
          for (var i = 0; i < offer.actions.length; i++) ...[
            SizedBox(height: i == 0 ? 12 : 8),
            Btn(
              offer.actions[i].label.isEmpty ? 'Поднять в ТОП' : offer.actions[i].label,
              kind: i == 0 ? BtnKind.red : BtnKind.outline,
              height: 46,
              onPressed: () async {
                await PayFlow.start(context, offer.actions[i]);
                await Session.instance.refresh();
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.icon, required this.title, required this.onTap, this.last = false});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 17),
        decoration: BoxDecoration(
          border: last ? null : const Border(bottom: BorderSide(color: Brand.line)),
        ),
        child: Row(
          children: [
            Icon(icon, color: Brand.ink, size: 24),
            const SizedBox(width: 14),
            Expanded(
              child: Text(title, style: BrandText.body(size: 17, color: Brand.ink, weight: 500)),
            ),
          ],
        ),
      ),
    );
  }
}
