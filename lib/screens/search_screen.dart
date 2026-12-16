import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart' show SiteException;
import '../config.dart';
import '../nav.dart';
import '../ui/author_tile.dart';
import '../ui/day_calendar.dart';
import '../ui/kit.dart';

/// Поиск: строка поиска с кнопкой фильтров, промо-баннеры и сетка авторов — каталог сайта.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  CatalogFilter _f = const CatalogFilter(kind: 'model');
  CatalogOptions _opts = CatalogOptions.fallback;
  final _items = <AuthorCard>[];
  int _page = 0;
  bool _more = true;
  bool _loading = false;
  String? _error;
  int _run = 0;

  /// Фильтр сменился, новые ещё грузятся: старые карточки бледнеют, а не исчезают.
  bool _replacing = false;

  /// Карточки, которые уже показали, — второй раз при прокрутке не «въезжают».
  final _shown = <String>{};

  /// Номер первой карточки последней пачки — от него волна появления.
  int _batchStart = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 800) _load();
    });
    NamoApi.catalogOptions().then((o) {
      if (mounted) setState(() => _opts = o);
    });
    _load(reset: true);
  }

  @override
  void dispose() {
    _q.dispose();
    _scroll.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _run++;
      _replacing = _items.isNotEmpty;
      if (!_replacing) _items.clear();
      _page = 0;
      _more = true;
      _loading = false;
      _error = null;
    }
    if (_loading || !_more) return;
    final run = _run;
    setState(() => _loading = true);
    try {
      final r = await NamoApi.catalog(_f, page: _page + 1);
      if (run != _run || !mounted) return;
      setState(() {
        if (_replacing) {
          _items.clear();
          _shown.clear();
          _replacing = false;
        }
        final seen = _items.map((e) => e.id).toSet();
        _batchStart = _items.length;
        _items.addAll(r.items.where((e) => seen.add(e.id)));
        _page++;
        _more = r.hasMore && r.items.isNotEmpty;
      });
    } on SiteException catch (e) {
      if (run == _run && mounted) {
        setState(() {
          _error = e.message;
          if (_replacing) {
            _items.clear();
            _replacing = false;
          }
        });
      }
    } finally {
      if (run == _run && mounted) setState(() => _loading = false);
    }
  }

  void _set(CatalogFilter f) {
    setState(() => _f = f);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load(reset: true);
  }

  void _onQuery(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _set(_f.copyWith(q: v)));
  }

  String _label(List<SpecItem> list, String value, String empty) {
    for (final s in list) {
      if (s.value == value) return s.label;
    }
    return empty;
  }

  Future<void> _pickSort() async {
    final v = await pickOne(
      context,
      title: 'Сортировка',
      options: [for (final s in _opts.sorts) (s.label, s.value)],
      current: _f.sort.isEmpty ? 'rating' : _f.sort,
    );
    if (v != null) _set(_f.copyWith(sort: v == 'rating' ? '' : v));
  }

  Future<void> _openFilters() async {
    final f = await showModalBottomSheet<CatalogFilter>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Brand.studio,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _FilterSheet(filter: _f, options: _opts),
    );
    if (f != null) _set(f);
  }

  /// Сколько фильтров выбрано сверх обычного (модели, любой город и условия) — число на кнопке фильтров.
  int get _filterCount =>
      _f.extraCount + (_f.city.isNotEmpty ? 1 : 0) + (_f.fmt.isNotEmpty ? 1 : 0) + (_f.kind != 'model' ? 1 : 0);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Brand.studio,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: Brand.red,
          onRefresh: () => _load(reset: true),
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Ui.pad, 12, Ui.pad, 0),
                  child: TextField(
                    controller: _q,
                    onChanged: _onQuery,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (v) => _set(_f.copyWith(q: v)),
                    style: BrandText.body(size: 17, color: Brand.ink, weight: 500),
                    decoration: InputDecoration(
                      hintText: 'Имя, ниша или город',
                      hintStyle: BrandText.body(size: 17, color: Brand.ink3),
                      filled: true,
                      fillColor: Brand.sheet,
                      prefixIcon: const Icon(Icons.search_rounded, color: Brand.ink),
                      suffixIcon: IconButton(
                        tooltip: 'Все фильтры',
                        onPressed: _openFilters,
                        icon: Badge(
                          isLabelVisible: _filterCount > 0,
                          backgroundColor: Brand.red,
                          label: Text('$_filterCount'),
                          child: const Icon(Icons.tune_rounded, color: Brand.ink),
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 16),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Ui.radius),
                        borderSide: BorderSide.none,
                      ),
                      // Пишем — поле обводится, рамка проявляется плавно.
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Ui.radius),
                        borderSide: const BorderSide(color: Brand.ink, width: 1.4),
                      ),
                    ),
                  ),
                ),
              ),
              const SliverToBoxAdapter(
                child: Padding(padding: EdgeInsets.only(top: 14), child: _PromoBanners()),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Ui.pad, 14, Ui.pad, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: 'Подходящие авторы', style: BrandText.display(size: 18, weight: 800)),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      GestureDetector(
                        onTap: _pickSort,
                        child: Row(
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Text(
                                _label(
                                  _opts.sorts,
                                  _f.sort.isEmpty ? 'rating' : _f.sort,
                                  'По рейтингу',
                                ).replaceAll(' NAMO', ''),
                                key: ValueKey(_f.sort),
                                style: BrandText.body(size: 14, color: Brand.ink3),
                              ),
                            ),
                            const Icon(Icons.expand_more_rounded, size: 18, color: Brand.ink3),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: AnimatedOpacity(
                  opacity: _replacing ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(Ui.pad, 0, Ui.pad, 10),
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: Brand.red,
                      backgroundColor: Brand.line,
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
                ),
              ),
              if (_items.isEmpty && _error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ErrorView(message: _error!, onRetry: () => _load(reset: true)),
                )
              else if (_items.isEmpty && _loading)
                const SliverFillRemaining(hasScrollBody: false, child: Loading())
              else if (_items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        Text('Никого не нашли', style: BrandText.display(size: 20, weight: 800)),
                        const SizedBox(height: 8),
                        Text(
                          'Уберите часть фильтров или разместите объявление — подходящие авторы откликнутся сами.',
                          textAlign: TextAlign.center,
                          style: BrandText.body(size: 15),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
                  sliver: SliverAnimatedOpacity(
                    opacity: _replacing ? .35 : 1,
                    duration: const Duration(milliseconds: 220),
                    sliver: SliverGrid(
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 18,
                        childAspectRatio: .66,
                      ),
                      delegate: SliverChildBuilderDelegate((context, i) {
                        final c = _items[i];
                        // Новые карточки въезжают волной: каждая следующая чуть позже.
                        final fresh = _shown.add(c.id);
                        final step = (i - _batchStart).clamp(0, 8);
                        return Appear(
                          key: ValueKey(c.id),
                          enabled: fresh,
                          delay: Duration(milliseconds: 45 * step),
                          child: AuthorTile(card: c, aspect: .82),
                        );
                      }, childCount: _items.length),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: SizedBox(height: 80, child: _loading && _items.isNotEmpty ? const Loading() : null),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Все фильтры каталога, как панель «Фильтры» на сайте.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filter, required this.options});
  final CatalogFilter filter;
  final CatalogOptions options;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late CatalogFilter f = widget.filter;
  late final _hMin = TextEditingController(text: widget.filter.hMin);
  late final _hMax = TextEditingController(text: widget.filter.hMax);
  late final _ageMin = TextEditingController(text: widget.filter.ageMin);
  late final _ageMax = TextEditingController(text: widget.filter.ageMax);

  @override
  void dispose() {
    for (final c in [_hMin, _hMax, _ageMin, _ageMax]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _rangeField(TextEditingController c, String hint, String unit) => Expanded(
    child: TextField(
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
      style: BrandText.body(size: 17, color: Brand.ink, weight: 600),
      decoration: InputDecoration(
        hintText: hint,
        suffixText: unit,
        filled: true,
        fillColor: Brand.sheet,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
      ),
    ),
  );

  Widget _range(String title, TextEditingController a, TextEditingController b, String unit) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Text(title, style: BrandText.display(size: 16, weight: 800)),
      ),
      Row(children: [_rangeField(a, 'от', unit), const SizedBox(width: 12), _rangeField(b, 'до', unit)]),
    ],
  );

  /// Что показать: поля «от/до» в фильтр; у не-моделей роста нет, а сортировки по подписчикам — только у блогеров.
  CatalogFilter _result() {
    final model = f.kind == 'model';
    final bloggerSort = f.sort == 'followers' || f.sort == 'reach' || f.sort == 'views';
    return f.copyWith(
      hMin: model ? _hMin.text.trim() : '',
      hMax: model ? _hMax.text.trim() : '',
      ageMin: _ageMin.text.trim(),
      ageMax: _ageMax.text.trim(),
      sort: bloggerSort && f.kind != 'blogger' && f.kind != '' ? '' : null,
    );
  }

  /// «Свободны в день»: без авторов, занятых в этот день.
  Widget _freeDay() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Text('Свободны в день', style: BrandText.display(size: 16, weight: 800)),
      ),
      Material(
        color: Brand.sheet,
        borderRadius: BorderRadius.circular(Ui.radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ui.radius),
          onTap: () async {
            final d = await pickShootDay(
              context,
              initial: f.free.isEmpty ? null : f.free,
              title: 'Свободны в день',
              action: 'Выбрать',
              hint: 'Покажем авторов, у которых этот день свободен.',
            );
            if (d != null) setState(() => f = f.copyWith(free: d));
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            constraints: const BoxConstraints(minHeight: 54),
            child: Row(
              children: [
                const Icon(Icons.event_rounded, color: Brand.ink, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    f.free.isEmpty ? 'Любой день' : Days.full(f.free),
                    style: BrandText.body(size: 16, weight: 500, color: f.free.isEmpty ? Brand.ink3 : Brand.ink),
                  ),
                ),
                if (f.free.isNotEmpty)
                  IconButton(
                    tooltip: 'Любой день',
                    icon: const Icon(Icons.close_rounded, color: Brand.ink3),
                    onPressed: () => setState(() => f = f.copyWith(free: '')),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  void _reset() {
    for (final c in [_hMin, _hMax, _ageMin, _ageMax]) {
      c.clear();
    }
    setState(() => f = CatalogFilter(q: f.q));
  }

  Widget _group(String title, List<(String, String)> opts, String value, CatalogFilter Function(String) set) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 10),
          child: Text(title, style: BrandText.display(size: 16, weight: 800)),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in opts) Pill(o.$1, selected: value == o.$2, onTap: () => setState(() => f = set(o.$2))),
          ],
        ),
      ],
    );
  }

  Widget _tick(String label, bool v, CatalogFilter Function(bool) set) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    activeColor: Brand.ink,
    value: v,
    onChanged: (x) => setState(() => f = set(x == true)),
    title: Text(label, style: BrandText.body(size: 16, color: Brand.ink)),
  );

  @override
  Widget build(BuildContext context) {
    final o = widget.options;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
                  children: [
                    Text('Фильтры', style: BrandText.display(size: 24, weight: 900)),
                    _group(
                      'Категория',
                      [for (final k in o.kinds) (k.label, k.value)],
                      f.kind,
                      (v) => f.copyWith(kind: v),
                    ),
                    _group(
                      'Пол',
                      const [('Неважно', ''), ('Девушки', 'f'), ('Парни', 'm')],
                      f.gender,
                      (v) => f.copyWith(gender: v),
                    ),
                    _group(
                      'Город',
                      [('Любой', ''), for (final c in o.cities) (c, c)],
                      f.city,
                      (v) => f.copyWith(city: v),
                    ),
                    _group(
                      'Условия',
                      const [('Любые', ''), ('Бартер', 'barter'), ('Оплата', 'paid')],
                      f.fmt,
                      (v) => f.copyWith(fmt: v),
                    ),
                    _freeDay(),
                    if (o.budgets.isNotEmpty)
                      _group(
                        'Бюджет',
                        [('Любой', ''), for (final b in o.budgets) (b.label, b.value)],
                        f.budget,
                        (v) => f.copyWith(budget: v),
                      ),
                    if (f.kind == 'model') _range('Рост', _hMin, _hMax, 'см'),
                    _range('Возраст', _ageMin, _ageMax, 'лет'),
                    const SizedBox(height: 10),
                    _tick('Указана цена', f.price, (v) => f.copyWith(price: v)),
                    _tick('Статистика подтверждена', f.verified, (v) => f.copyWith(verified: v)),
                    _tick('Отвечает брендам', f.answers, (v) => f.copyWith(answers: v)),
                    _tick('Только ТОП', f.top, (v) => f.copyWith(top: v)),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, Ui.pad),
                child: Row(
                  children: [
                    Expanded(
                      child: Btn('Сбросить', kind: BtnKind.outline, onPressed: _reset),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Btn('Показать', onPressed: () => Navigator.pop(context, _result()))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Промо-баннеры над выдачей — из CRM (/api/promos?place=catalog). Пока баннеров нет — заглушка
/// «Здесь может быть ваше объявление» → поддержка. Слайды листаются сами каждые 5 секунд.
/// Просмотры и нажатия считает сайт: показанный баннер — /api/promos/seen, нажатие — переход через `/go/promo/<id>`.
class _PromoBanners extends StatefulWidget {
  const _PromoBanners();

  @override
  State<_PromoBanners> createState() => _PromoBannersState();
}

class _PromoBannersState extends State<_PromoBanners> {
  static const _stub = [
    Promo(title: 'Здесь может быть ваше объявление', text: 'Расскажите о бренде авторам NAMO', href: '/support'),
  ];

  List<Promo> _items = _stub;
  final _page = PageController();
  Timer? _auto;
  int _at = 0;

  /// Баннеры, о показе которых сайт уже знает (за этот заход на экран).
  final _seen = <int>{};

  @override
  void initState() {
    super.initState();
    NamoApi.promos().then((list) {
      if (!mounted || list.isEmpty) return;
      setState(() => _items = list);
      _markSeen(0);
      _startAuto();
    });
  }

  void _startAuto() {
    _auto?.cancel();
    if (_items.length < 2) return;
    _auto = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_page.hasClients) return;
      _page.animateToPage(
        (_at + 1) % _items.length,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _markSeen(int i) {
    final id = i < _items.length ? _items[i].id : null;
    if (id != null && _seen.add(id)) unawaited(NamoApi.promoSeen([id]));
  }

  Future<void> _open(Promo p) async {
    final go = p.id == null ? p.href : await NamoApi.promoGo(p.href);
    if (mounted) await Nav.open(context, go);
  }

  @override
  void dispose() {
    _auto?.cancel();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 132,
          child: PageView.builder(
            controller: _page,
            itemCount: _items.length,
            onPageChanged: (i) {
              setState(() => _at = i);
              _markSeen(i);
            },
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
              child: _PromoCard(item: _items[i], onTap: () => _open(_items[i])),
            ),
          ),
        ),
        if (_items.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _items.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _at ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _at ? Brand.ink : Brand.line,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({required this.item, required this.onTap});
  final Promo item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = item.image;
    return Material(
      color: Brand.ink,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Есть картинка — она фоном, снизу слева затемнение, чтобы текст читался.
            if (image != null) ...[
              NetImage(image),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xE60B0B0C), Color(0x660B0B0C)],
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Tag('Реклама', color: Colors.white, bg: Brand.red),
                        const SizedBox(height: 10),
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: BrandText.display(size: 18, weight: 800, color: Colors.white),
                        ),
                        if (item.text.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            item.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BrandText.body(size: 13, color: const Color(0xB3FFFFFF)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
