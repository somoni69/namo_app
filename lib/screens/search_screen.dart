import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart' show SiteException;
import '../config.dart';
import '../ui/author_tile.dart';
import '../ui/kit.dart';

/// Поиск: строка поиска, фильтры чипами и сетка авторов — каталог сайта.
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

  Future<void> _pickKind() async {
    final v = await pickOne(
      context,
      title: 'Кого ищете',
      options: [for (final k in _opts.kinds) (k.label, k.value)],
      current: _f.kind,
    );
    if (v == null) return;
    final model = v == 'model';
    _set(
      _f.copyWith(
        kind: v,
        hMin: model ? null : '',
        hMax: model ? null : '',
        sort: (_f.sort == 'followers' || _f.sort == 'reach' || _f.sort == 'views') && v != 'blogger' && v != ''
            ? ''
            : null,
      ),
    );
  }

  Future<void> _pickCity() async {
    final v = await pickOne(
      context,
      title: 'Город',
      options: [('Любой город', ''), for (final c in _opts.cities) (c, c)],
      current: _f.city,
    );
    if (v != null) _set(_f.copyWith(city: v));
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

  Future<void> _pickRange(
    String title,
    String unit,
    String min,
    String max,
    CatalogFilter Function(String, String) apply,
  ) async {
    final r = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Brand.studio,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _RangeSheet(title: title, unit: unit, min: min, max: max),
    );
    if (r != null) _set(apply(r.$1, r.$2));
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

  String _range(String a, String b, String unit) {
    if (a.isEmpty && b.isEmpty) return '';
    if (a.isNotEmpty && b.isNotEmpty) return '$a–$b';
    return a.isNotEmpty ? 'от $a' : 'до $b';
  }

  @override
  Widget build(BuildContext context) {
    final isModel = _f.kind == 'model';
    final height = _range(_f.hMin, _f.hMax, 'см');
    final age = _range(_f.ageMin, _f.ageMax, '');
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
              const SliverToBoxAdapter(child: PageTitle('Поиск')),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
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
                          isLabelVisible: _f.extraCount > 0,
                          backgroundColor: Brand.red,
                          label: Text('${_f.extraCount}'),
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
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 64,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(Ui.pad, 14, Ui.pad, 8),
                    children: [
                      Pill(
                        _label(_opts.kinds, _f.kind, 'Все'),
                        selected: _f.kind.isNotEmpty,
                        onTap: _pickKind,
                        trailing: Icons.expand_more_rounded,
                      ),
                      const SizedBox(width: 8),
                      Pill(_f.city.isEmpty ? 'Город' : _f.city, selected: _f.city.isNotEmpty, onTap: _pickCity),
                      const SizedBox(width: 8),
                      Pill(
                        'Бартер',
                        selected: _f.fmt == 'barter',
                        onTap: () => _set(_f.copyWith(fmt: _f.fmt == 'barter' ? '' : 'barter')),
                      ),
                      const SizedBox(width: 8),
                      Pill(
                        'Оплата',
                        selected: _f.fmt == 'paid',
                        onTap: () => _set(_f.copyWith(fmt: _f.fmt == 'paid' ? '' : 'paid')),
                      ),
                      if (isModel) ...[
                        const SizedBox(width: 8),
                        Pill(
                          height.isEmpty ? 'Рост' : 'Рост $height',
                          selected: height.isNotEmpty,
                          onTap: () =>
                              _pickRange('Рост, см', 'см', _f.hMin, _f.hMax, (a, b) => _f.copyWith(hMin: a, hMax: b)),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Pill(
                        age.isEmpty ? 'Возраст' : 'Возраст $age',
                        selected: age.isNotEmpty,
                        onTap: () => _pickRange(
                          'Возраст',
                          'лет',
                          _f.ageMin,
                          _f.ageMax,
                          (a, b) => _f.copyWith(ageMin: a, ageMax: b),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Pill(
                        'Проверено',
                        selected: _f.verified,
                        onTap: () => _set(_f.copyWith(verified: !_f.verified)),
                      ),
                    ],
                  ),
                ),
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

class _RangeSheet extends StatefulWidget {
  const _RangeSheet({required this.title, required this.unit, required this.min, required this.max});
  final String title;
  final String unit;
  final String min;
  final String max;

  @override
  State<_RangeSheet> createState() => _RangeSheetState();
}

class _RangeSheetState extends State<_RangeSheet> {
  late final _a = TextEditingController(text: widget.min);
  late final _b = TextEditingController(text: widget.max);

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController c, String hint) => Expanded(
    child: TextField(
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
      style: BrandText.body(size: 17, color: Brand.ink, weight: 600),
      decoration: InputDecoration(
        hintText: hint,
        suffixText: widget.unit,
        filled: true,
        fillColor: Brand.sheet,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(Ui.pad, 0, Ui.pad, MediaQuery.of(context).viewInsets.bottom + Ui.pad),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: BrandText.display(size: 20, weight: 800)),
            const SizedBox(height: 16),
            Row(children: [_field(_a, 'от'), const SizedBox(width: 12), _field(_b, 'до')]),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Btn('Сбросить', kind: BtnKind.outline, onPressed: () => Navigator.pop(context, ('', ''))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Btn('Показать', onPressed: () => Navigator.pop(context, (_a.text.trim(), _b.text.trim()))),
                ),
              ],
            ),
          ],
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
    return SafeArea(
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
                  if (o.budgets.isNotEmpty)
                    _group(
                      'Бюджет',
                      [('Любой', ''), for (final b in o.budgets) (b.label, b.value)],
                      f.budget,
                      (v) => f.copyWith(budget: v),
                    ),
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
                    child: Btn(
                      'Сбросить',
                      kind: BtnKind.outline,
                      onPressed: () => setState(() => f = CatalogFilter(q: f.q)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Btn('Показать', onPressed: () => Navigator.pop(context, f))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
