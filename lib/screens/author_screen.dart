import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../pay/pay_flow.dart';
import '../ui/author_tile.dart';
import '../ui/day_calendar.dart';
import '../ui/kit.dart';
import 'login_screen.dart';

/// Анкета автора: фото сверху, параметры, портфолио, что проверено, похожие
/// и «Связаться» внизу (с оплатой разговора, как на сайте).
class AuthorScreen extends StatefulWidget {
  const AuthorScreen({super.key, required this.id, this.preview});

  final String id;

  /// Карточка из списка — показываем её фото, пока грузится анкета.
  final AuthorCard? preview;

  @override
  State<AuthorScreen> createState() => _AuthorScreenState();
}

class _AuthorScreenState extends State<AuthorScreen> {
  AuthorProfile? _p;
  ProfileClosedException? _closed;
  String? _error;

  /// Номер фото — отдельно от состояния: листание не перестраивает всю анкету.
  final _photo = ValueNotifier(0);
  final _scroll = ScrollController();

  /// Прокрутили ниже фото: под кнопками появляется белая полоса с именем.
  final _solid = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final mq = MediaQuery.of(context);
      _solid.value = _scroll.offset > mq.size.height * .44 - mq.padding.top - 64;
    });
    // Лента уже загрузила анкету заранее — показываем её сразу, без заготовки.
    _p = NamoApi.cachedProfile(widget.id);
    if (_p == null) _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _solid.dispose();
    _photo.dispose();
    super.dispose();
  }

  Future<void> _load({bool fresh = false}) async {
    setState(() {
      _error = null;
      _closed = null;
    });
    try {
      final p = await NamoApi.profile(widget.id, fresh: fresh);
      if (mounted) setState(() => _p = p);
    } on ProfileClosedException catch (e) {
      if (mounted) setState(() => _closed = e);
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  String get _url => SiteHttp.instance.resolve('/p/${_p?.id ?? widget.id}').toString();

  void _share() {
    final name = _p?.name ?? widget.preview?.name ?? 'Автор';
    SharePlus.instance.share(ShareParams(text: '$name — NAMO\n$_url', subject: '$name — NAMO'));
  }

  void _openMedia(int i) {
    final p = _p;
    if (p == null || i >= p.media.length) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _MediaViewer(media: p.media, start: i, title: p.name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final top = MediaQuery.of(context).padding.top;
    final heroH = MediaQuery.of(context).size.height * .44;
    final media = p?.media ?? [if (widget.preview != null) MediaItem(image: widget.preview!.tallPhoto)];
    final id = p?.id ?? widget.id;

    return ValueListenableBuilder<bool>(
      valueListenable: _solid,
      builder: (context, solid, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (solid ? Ui.lightBars : Ui.darkBars).copyWith(
          systemNavigationBarColor: Brand.studio,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: Brand.studio,
        body: Stack(
          children: [
            CustomScrollView(
              controller: _scroll,
              slivers: [
                // Фото и карточка в одном блоке: карточка со скруглением заходит на фото, как в макете
                // (отдельными блоками скролл рисует фото поверх карточки).
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: heroH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(
                              color: Brand.ink,
                              child: media.isEmpty
                                  ? const SizedBox()
                                  : PageView.builder(
                                      itemCount: media.length,
                                      onPageChanged: (i) => _photo.value = i,
                                      itemBuilder: (context, i) {
                                        final m = media[i];
                                        final img = NetImage(
                                          m.image,
                                          placeholder: initials(p?.name ?? ''),
                                          alignment: const Alignment(0, -.3),
                                        );
                                        return GestureDetector(
                                          onTap: () => _openMedia(i),
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              i == 0 ? Hero(tag: 'author-$id', child: img) : img,
                                              if (m.isVideo)
                                                const Center(
                                                  child: Icon(
                                                    Icons.play_circle_fill_rounded,
                                                    color: Colors.white,
                                                    size: 64,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                            ),
                            if (media.length > 1)
                              Positioned(
                                right: 16,
                                bottom: 40,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0x99000000),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: ValueListenableBuilder<int>(
                                    valueListenable: _photo,
                                    builder: (context, i, _) => Text(
                                      '${i + 1} из ${media.length}',
                                      style: BrandText.body(size: 13, weight: 600, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Transform.translate(
                        offset: const Offset(0, -24),
                        child: Container(
                          decoration: const BoxDecoration(
                            color: Brand.studio,
                            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                          ),
                          padding: const EdgeInsets.fromLTRB(Ui.pad, 26, Ui.pad, 0),
                          // Анкета догрузилась — содержимое мягко проявляется поверх заготовки.
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 260),
                            switchInCurve: Curves.easeOutCubic,
                            layoutBuilder: (current, previous) => Stack(
                              alignment: Alignment.topCenter,
                              children: [...previous, ?current],
                            ),
                            child: _closed != null
                                ? _ClosedView(key: const ValueKey('closed'), closed: _closed!)
                                : p == null
                                    ? _Placeholder(
                                        key: const ValueKey('wait'),
                                        preview: widget.preview,
                                        error: _error,
                                        onRetry: () => _load(fresh: true),
                                      )
                                    : _Body(key: const ValueKey('body'), p: p, onMedia: _openMedia),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Конец анкеты не прячется под нижней панелью: с ценой контакта она выше.
                SliverToBoxAdapter(
                  child: SizedBox(height: 110 + ((p?.contact?.cost ?? '').isEmpty ? 0 : MediaQuery.textScalerOf(context).scale(64))),
                ),
              ],
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _solid,
              builder: (context, solid, _) => IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: top + 64,
                  decoration: BoxDecoration(
                    color: solid ? Brand.studio : Colors.transparent,
                    border: Border(bottom: BorderSide(color: solid ? Brand.line : Colors.transparent)),
                  ),
                  alignment: Alignment.bottomCenter,
                  padding: const EdgeInsets.only(bottom: 18),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: solid ? 1 : 0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 80),
                      child: Text(
                        p?.name ?? widget.preview?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BrandText.display(size: 17, weight: 800),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: top + 8,
              child: Row(
                children: [
                  GlassButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    tooltip: 'Назад',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  GlassButton(icon: Icons.ios_share_rounded, tooltip: 'Поделиться', onTap: _share),
                  const SizedBox(width: 10),
                  ListenableBuilder(
                    listenable: Session.instance,
                    builder: (context, _) => GlassButton(
                      icon: Session.instance.isFav(id) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                      active: Session.instance.isFav(id),
                      tooltip: 'Сохранить',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Session.instance.toggleFav(id);
                      },
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              // «Связаться» выезжает снизу, когда анкета загрузилась.
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (c, a) => SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(a),
                  child: c,
                ),
                child: p?.contact != null ? _ContactBar(key: const ValueKey('bar'), p: p!) : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClosedView extends StatelessWidget {
  const _ClosedView({super.key, required this.closed});
  final ProfileClosedException closed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(color: Brand.sheet, shape: BoxShape.circle),
            child: const Icon(Icons.visibility_off_outlined, color: Brand.ink2, size: 26),
          ),
          const SizedBox(height: 16),
          Text(closed.title, textAlign: TextAlign.center, style: BrandText.display(size: 22, weight: 800)),
          if (closed.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(closed.text, textAlign: TextAlign.center, style: BrandText.body(size: 15, color: Brand.ink2)),
          ],
          const SizedBox(height: 20),
          Btn(
            closed.actionLabel,
            expand: false,
            height: 48,
            onPressed: () => Nav.open(context, closed.actionHref),
          ),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({super.key, required this.preview, required this.error, required this.onRetry});
  final AuthorCard? preview;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (preview != null) ...[
          FitName(preview!.name, style: BrandText.display(size: 30, weight: 900)),
          const SizedBox(height: 4),
          Text(preview!.line, style: BrandText.body(size: 17)),
        ],
        const SizedBox(height: 40),
        if (error != null) ErrorView(message: error!, onRetry: onRetry) else const Loading(),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({super.key, required this.p, required this.onMedia});
  final AuthorProfile p;
  final ValueChanged<int> onMedia;

  static const _divider = Divider(height: 1, thickness: 1, color: Brand.line);

  @override
  Widget build(BuildContext context) {
    final terms = p.specValue('Условия') ?? '';
    // Короткие значения — цифрами в ряд (возраст, рост, аудитория…), длинные — строками.
    // Как в макете: у модели в ряд — возраст, рост, одежда, обувь; у остальных — до 4 коротких параметров.
    final cells = <SpecItem>[...p.keyStats];
    final rows = <SpecItem>[];
    for (final s in p.otherSpec) {
      (p.keyStats.isEmpty && s.value.length <= 14 && cells.length < 4 ? cells : rows).add(s);
    }
    if (cells.length < 4 && terms.isNotEmpty && terms.length <= 18 && p.keyStats.isEmpty) {
      cells.add(SpecItem('Условия', terms));
    }
    final isBlogger = p.sub.toLowerCase().startsWith('блогер');
    final termsInCells = cells.any((c) => c.label == 'Условия');
    // Сайт прячет статистику и цены от гостей: «Цены и статистика видны после входа».
    final note = p.contact?.note ?? '';
    final locked = note.contains('после входа') && !Session.instance.loggedIn;
    // Длинные подписи и значения («Охват за 30 дней», «Женщины 88%») в четверть экрана не помещаются — по две в ряд.
    final wide = cells.any((c) => c.value.length > 7 || c.label.length > 9) || MediaQuery.textScalerOf(context).scale(10) > 12;
    final photos = [
      for (var i = 0; i < p.media.length; i++)
        if (!p.media[i].isVideo) i,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FitName(p.name, style: BrandText.display(size: 30, weight: 900)),
        const SizedBox(height: 4),
        Text(p.sub, style: BrandText.body(size: 17)),
        if (p.isVerified || p.badges.any((b) => b.toUpperCase() == 'ТОП')) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: [
              if (p.isVerified)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_rounded, size: 18, color: Ui.green),
                    const SizedBox(width: 4),
                    Text('Проверено', style: BrandText.body(size: 15, weight: 700, color: Ui.green)),
                  ],
                ),
              if (p.badges.any((b) => b.toUpperCase() == 'ТОП')) const Tag('ТОП', color: Colors.white, bg: Brand.red),
            ],
          ),
        ],
        if (cells.isNotEmpty) ...[
          const SizedBox(height: 16),
          _divider,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Wrap(
              runSpacing: 14,
              children: [
                for (final c in cells)
                  FractionallySizedBox(
                    widthFactor: wide || cells.length < 3 ? .5 : (cells.length == 4 ? .25 : 1 / 3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.label,
                          maxLines: wide ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: BrandText.body(size: 14, color: Brand.ink3),
                        ),
                        const SizedBox(height: 2),
                        Text(c.value, style: BrandText.display(size: 20, weight: 800)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _divider,
        ],
        for (final r in rows) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.label, style: BrandText.body(size: 14, color: Brand.ink3)),
                const SizedBox(height: 2),
                Text(r.value, style: BrandText.body(size: 16, color: Brand.ink, weight: 600)),
              ],
            ),
          ),
          _divider,
        ],
        _FreeWeek(p: p),
        if (p.about.isNotEmpty) ...[const SectionTitle('О себе'), Text(p.about, style: BrandText.body(size: 16))],
        if (locked) ...[
          const SizedBox(height: 20),
          _LockCard(title: note.contains('Цены') ? 'Охваты и цены' : 'Охваты и статистика'),
        ],
        if (photos.length > 1) ...[
          SectionTitle(isBlogger ? 'Работы' : 'Портфолио'),
          _Portfolio(p: p, indexes: photos, onTap: onMedia),
        ],
        for (final f in p.facts) ...[
          SectionTitle(f.title),
          if (f.rows.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in f.rows)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(10)),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${r.label}  ',
                            style: BrandText.body(size: 14, color: Brand.ink3),
                          ),
                          TextSpan(
                            text: r.value,
                            style: BrandText.body(size: 15, weight: 700, color: Brand.ink),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            )
          else if (f.text.isNotEmpty)
            Text(f.text, style: BrandText.body(size: 15)),
        ],
        if (terms.isNotEmpty && !termsInCells) ...[
          const SectionTitle('Условия'),
          Text(_termsText(terms), style: BrandText.body(size: 16)),
        ],
        if (p.trust.isNotEmpty) ...[
          const SectionTitle('Что проверено'),
          Container(
            decoration: BoxDecoration(color: Ui.greenSoft, borderRadius: BorderRadius.circular(Ui.radius)),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
            child: Column(
              children: [
                for (final t in p.trust)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(Icons.verified_user_outlined, size: 20, color: Ui.green),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.title, style: BrandText.body(size: 16, weight: 700, color: Ui.green)),
                              if (t.text.isNotEmpty) Text(t.text, style: BrandText.body(size: 14, color: Ui.green)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (p.similar.isNotEmpty) ...[
          const SectionTitle('Похожие авторы'),
          SizedBox(
            height: 210,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: p.similar.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) =>
                  SizedBox(width: 118, child: AuthorTile(card: p.similar[i], aspect: .8, compact: true)),
            ),
          ),
        ],
        if (p.note.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(p.note, style: BrandText.body(size: 14, color: Brand.ink3)),
        ],
        if (p.reportUrl != null)
          Center(
            child: TextButton(
              onPressed: () => Nav.open(context, p.reportUrl!),
              child: Text(
                'Пожаловаться на анкету',
                style: BrandText.body(size: 14, color: Brand.ink3).copyWith(decoration: TextDecoration.underline),
              ),
            ),
          ),
      ],
    );
  }

  static String _termsText(String t) {
    final l = t.toLowerCase();
    if (l.contains('оплат') && l.contains('бартер')) return 'Работает за оплату или по бартеру. Сумму называет в чате.';
    if (l.contains('бартер')) return 'Работает по бартеру.';
    if (l.contains('оплат')) return 'Работает за оплату. Сумму называет в чате.';
    return t;
  }
}

class _Portfolio extends StatelessWidget {
  const _Portfolio({required this.p, required this.indexes, required this.onTap});
  final AuthorProfile p;
  final List<int> indexes;
  final ValueChanged<int> onTap;

  Widget _img(int i) => GestureDetector(
    onTap: () => onTap(i),
    child: ClipRRect(borderRadius: BorderRadius.circular(Ui.radius), child: NetImage(p.media[i].image)),
  );

  @override
  Widget build(BuildContext context) {
    final shown = indexes.take(5).toList();
    return Column(
      children: [
        SizedBox(
          height: 280,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 3, child: _img(shown[0])),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _img(shown[1])),
                    if (shown.length > 2) ...[const SizedBox(height: 10), Expanded(child: _img(shown[2]))],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (shown.length > 3) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var k = 3; k < shown.length; k++) ...[
                  if (k > 3) const SizedBox(width: 10),
                  Expanded(child: _img(shown[k])),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// «Когда свободен»: неделя вперёд по календарю автора; свободный день — «Связаться» с этой датой.
class _FreeWeek extends StatefulWidget {
  const _FreeWeek({required this.p});
  final AuthorProfile p;

  @override
  State<_FreeWeek> createState() => _FreeWeekState();
}

class _FreeWeekState extends State<_FreeWeek> {
  AuthorDays? _days;

  @override
  void initState() {
    super.initState();
    NamoApi.authorDays(widget.p.id).then((d) {
      if (mounted) setState(() => _days = d);
    });
  }

  /// Предложить съёмку в этот день: оплата разговора (если нужна), дата встанет в начало сообщения.
  Future<void> _book(String day) async {
    final c = widget.p.contact;
    if (c == null) return;
    final href = '${c.href}${c.href.contains('?') ? '&' : '?'}day=$day';
    await PayFlow.start(
      context,
      ContactAction(
        href: href,
        payUrl: c.payUrl,
        payTitle: c.payTitle,
        payDone: 'Теперь напишите автору: дата съёмки уже в сообщении.',
        amount: c.amount,
        label: c.label,
        form: {...c.form, 'day': day},
      ),
    );
  }

  Future<void> _all() async {
    final d = await pickShootDay(context, days: _days, title: 'Когда свободен', action: 'Предложить');
    if (d != null && mounted) await _book(d);
  }

  @override
  Widget build(BuildContext context) {
    final d = _days;
    if (d == null || d.off) return const SizedBox.shrink();
    final canBook = widget.p.contact != null;
    final week = [for (var i = 0; i < 7; i++) d.from.add(Duration(days: i))];
    final full = week.every((x) => d.busy.contains(Days.iso(x)));
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            'Когда свободен',
            trailing: canBook
                ? TextButton(
                    onPressed: _all,
                    child: Text('Все даты', style: BrandText.body(size: 15, weight: 700, color: Brand.red)),
                  )
                : null,
          ),
          Row(
            children: [
              for (var i = 0; i < week.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(child: _dayChip(Days.iso(week[i]), week[i], d.busy.contains(Days.iso(week[i])), canBook)),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            full
                ? (canBook ? 'В ближайшие 7 дней автор занят. Выберите другой день в «Все даты».' : 'В ближайшие 7 дней автор занят.')
                : canBook
                ? 'Нажмите на свободный день, чтобы предложить съёмку: дата будет в начале сообщения.'
                : 'Зачёркнутые дни автор занят.',
            style: BrandText.body(size: 14, color: Brand.ink3),
          ),
        ],
      ),
    );
  }

  Widget _dayChip(String iso, DateTime day, bool busy, bool canBook) {
    final tap = !busy && canBook;
    return Semantics(
      button: tap,
      label: '${Days.full(iso)}: ${busy ? 'занят' : 'свободен'}',
      excludeSemantics: true,
      child: Material(
        color: busy ? Brand.sheet : Brand.studio,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: busy ? BorderSide.none : const BorderSide(color: Brand.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: tap ? () => _book(iso) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: [
                Text(Days.weekdays[day.weekday - 1], style: BrandText.body(size: 12.5, color: Brand.ink3)),
                const SizedBox(height: 2),
                Text(
                  '${day.day}',
                  style: BrandText.display(size: 18, weight: 800, color: busy ? Brand.ink3 : Brand.ink).copyWith(
                    decoration: busy ? TextDecoration.lineThrough : null,
                    decorationColor: Brand.ink3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ContactBar extends StatelessWidget {
  const _ContactBar({super.key, required this.p});
  final AuthorProfile p;

  @override
  Widget build(BuildContext context) {
    final c = p.contact!;
    // «1 контакт: подписка от 90 сомони в месяц или 15 сомони за контакт» — цена и пояснение.
    final colon = c.cost.indexOf(':');
    final price = colon < 0 ? c.cost : c.cost.substring(0, colon);
    final how = colon < 0 ? '' : c.cost.substring(colon + 1).trim();
    return Container(
      decoration: const BoxDecoration(
        color: Brand.studio,
        border: Border(top: BorderSide(color: Brand.line)),
      ),
      padding: const EdgeInsets.fromLTRB(Ui.pad, 12, Ui.pad, 12),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (c.amount == 0 && how.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(how[0].toUpperCase() + how.substring(1), style: BrandText.body(size: 13, color: Brand.ink3)),
            ),
          Row(
          children: [
            if (c.amount > 0 || price.isNotEmpty) ...[
              Expanded(
                flex: 4,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.amount > 0 ? '${c.amount} сомони' : price, style: BrandText.display(size: 20, weight: 800)),
                    Text(c.amount > 0 ? 'за разговор' : 'новый разговор', style: BrandText.body(size: 14, color: Brand.ink3)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(flex: 5, child: Btn('Связаться', onPressed: () => PayFlow.start(context, c))),
          ],
          ),
        ]),
      ),
    );
  }
}

/// Фото и видео анкеты на весь экран.
class _MediaViewer extends StatefulWidget {
  const _MediaViewer({required this.media, required this.start, required this.title});
  final List<MediaItem> media;
  final int start;
  final String title;

  @override
  State<_MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<_MediaViewer> {
  late final _pc = PageController(initialPage: widget.start);
  late int _i = widget.start;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ui.darkBars,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            PageView.builder(
              controller: _pc,
              itemCount: widget.media.length,
              onPageChanged: (i) => setState(() => _i = i),
              itemBuilder: (context, i) {
                final m = widget.media[i];
                if (m.isVideo) return _Video(url: m.video!, poster: m.image);
                return InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Center(child: NetImage(m.full ?? m.image, fit: BoxFit.contain)),
                );
              },
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    GlassButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Закрыть',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    Text(
                      '${_i + 1} из ${widget.media.length}',
                      style: BrandText.body(size: 15, weight: 600, color: Colors.white),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Video extends StatefulWidget {
  const _Video({required this.url, required this.poster});
  final String url;
  final String poster;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final c = VideoPlayerController.networkUrl(
      SiteHttp.instance.resolve(widget.url),
      httpHeaders: {'User-Agent': SiteHttp.instance.userAgent},
    );
    _c = c;
    c
        .initialize()
        .then((_) {
          if (!mounted) return;
          setState(() {});
          c
            ..setLooping(true)
            ..play();
        })
        .catchError((_) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed) {
      return Center(
        child: Text('Видео не загрузилось', style: BrandText.body(size: 16, color: Colors.white)),
      );
    }
    if (c == null || !c.value.isInitialized) {
      return Stack(
        fit: StackFit.expand,
        children: [
          NetImage(widget.poster, fit: BoxFit.contain),
          const Loading(color: Colors.white),
        ],
      );
    }
    return GestureDetector(
      onTap: () => setState(() => c.value.isPlaying ? c.pause() : c.play()),
      child: Center(
        child: AspectRatio(
          aspectRatio: c.value.aspectRatio,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(c),
              if (!c.value.isPlaying) const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 72),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Охваты и цены — видны брендам после входа» (карточка из макета блогера).
class _LockCard extends StatelessWidget {
  const _LockCard({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(Ui.radius)),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, color: Brand.ink, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: BrandText.display(size: 16, weight: 800)),
                const SizedBox(height: 2),
                Text('Видны брендам после входа', style: BrandText.body(size: 14, color: Brand.ink3)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Btn('Войти', kind: BtnKind.outline, expand: false, height: 42, onPressed: () => LoginScreen.show(context)),
        ],
      ),
    );
  }
}
