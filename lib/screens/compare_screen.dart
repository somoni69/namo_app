import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../pay/pay_flow.dart';
import '../ui/author_tile.dart';
import '../ui/kit.dart';
import 'author_screen.dart';
import 'home_shell.dart';
import 'login_screen.dart';

/// Нативный экран сравнения авторов (`/compare?ids=...`):
/// — переключатель «Таблица | Карточки» со свайпом,
/// — закреплённая шапка с портретами и именами,
/// — аккуратные строки параметров (для 2 авторов — на всю ширину, для 3–5 — синхронная прокрутка),
/// — цены и соцсети по строкам, отметки проверок, подсветка лучшего значения, кнопки «Связаться».
class CompareScreen extends StatefulWidget {
  const CompareScreen({
    super.key,
    required this.ids,
    this.initialCards = false,
    this.loader,
    this.cardsLoader,
  });

  final String ids;
  final bool initialCards;

  /// Для тестов: подмена загрузки таблицы и карточек.
  final Future<CompareData> Function(String ids)? loader;
  final Future<List<AuthorCard>> Function(String ids)? cardsLoader;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  late int _tab = widget.initialCards ? 1 : 0;
  late final PageController _pages = PageController(initialPage: _tab);

  CompareData? _data;
  List<AuthorCard>? _cards;
  String? _error;
  String? _cardsError;

  @override
  void initState() {
    super.initState();
    _load();
    if (_tab == 1) _loadCards();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) {
    setState(() => _tab = i);
    _pages.animateToPage(i, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
    if (i == 1 && _cards == null) _loadCards();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final load = widget.loader ?? NamoApi.compare;
      final d = await load(widget.ids);
      if (mounted) setState(() => _data = d);
    } on NeedLogin {
      if (!mounted) return;
      final ok = await LoginScreen.show(context, reason: 'Войдите, чтобы сравнивать авторов.');
      if (!mounted) return;
      if (ok) {
        await _load();
      } else {
        Navigator.of(context).maybePop();
      }
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _loadCards() async {
    setState(() => _cardsError = null);
    try {
      final load = widget.cardsLoader ?? NamoApi.compareCards;
      final list = await load(_data?.ids ?? widget.ids);
      if (mounted) setState(() => _cards = list);
    } on NeedLogin {
      if (!mounted) return;
      final ok = await LoginScreen.show(context, reason: 'Войдите, чтобы сравнивать авторов.');
      if (ok && mounted) await _loadCards();
    } on SiteException catch (e) {
      if (mounted) setState(() => _cardsError = e.message);
    }
  }

  void _share() {
    final ids = _data?.ids ?? widget.ids;
    final url = SiteHttp.instance.resolve(ids.isEmpty ? '/compare' : '/compare?ids=$ids');
    SharePlus.instance.share(ShareParams(text: 'Сравнение авторов NAMO\n$url'));
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final hasAuthors = data != null && data.authors.isNotEmpty;
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'Назад',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text('Сравнение авторов', style: BrandText.display(size: 21, weight: 800)),
        actions: [
          if (hasAuthors)
            IconButton(
              tooltip: 'Поделиться',
              icon: const Icon(Icons.ios_share_rounded, color: Brand.ink),
              onPressed: _share,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: data == null
          ? (_error != null ? ErrorView(message: _error!, onRetry: _load) : const Loading())
          : !hasAuthors
              ? _Empty(onOpenCatalog: () => HomeShell.go(1, popToRoot: context))
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Ui.pad, 4, Ui.pad, 12),
                      child: _Segmented(
                        labels: const ['Таблица', 'Карточки'],
                        controller: _pages,
                        index: _tab,
                        onChanged: _go,
                      ),
                    ),
                    Expanded(
                      child: PageView(
                        controller: _pages,
                        onPageChanged: (i) {
                          setState(() => _tab = i);
                          if (i == 1 && _cards == null) _loadCards();
                        },
                        children: [
                          _CompareTable(data: data, onRefresh: _load),
                          _CardsTab(cards: _cards, error: _cardsError, onRefresh: _loadCards),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

/// Таблица сравнения: закреплённые фото авторов сверху, параметры со строками,
/// закреплённые кнопки «Связаться» снизу.
class _CompareTable extends StatefulWidget {
  const _CompareTable({required this.data, required this.onRefresh});

  final CompareData data;
  final Future<void> Function() onRefresh;

  @override
  State<_CompareTable> createState() => _CompareTableState();
}

class _CompareTableState extends State<_CompareTable> {
  final _headH = ScrollController();
  final _footH = ScrollController();
  final _rowCtrls = <ScrollController>[];
  bool _syncing = false;

  int get _count => widget.data.authors.length;
  bool get _scrollable => _count > 2;

  @override
  void initState() {
    super.initState();
    _syncControllerPool();
    _headH.addListener(() => _syncFrom(_headH));
    _footH.addListener(() => _syncFrom(_footH));
  }

  @override
  void didUpdateWidget(covariant _CompareTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.rows.length != widget.data.rows.length) {
      _syncControllerPool();
    }
  }

  void _syncControllerPool() {
    final need = widget.data.rows.length;
    while (_rowCtrls.length < need) {
      final c = ScrollController();
      c.addListener(() => _syncFrom(c));
      _rowCtrls.add(c);
    }
    while (_rowCtrls.length > need) {
      _rowCtrls.removeLast().dispose();
    }
  }

  void _syncFrom(ScrollController src) {
    if (_syncing || !src.hasClients) return;
    _syncing = true;
    final off = src.offset;
    for (final c in [_headH, _footH, ..._rowCtrls]) {
      if (!identical(c, src) && c.hasClients) {
        final clamped = off.clamp(c.position.minScrollExtent, c.position.maxScrollExtent);
        if ((c.offset - clamped).abs() > 0.5) c.jumpTo(clamped);
      }
    }
    _syncing = false;
  }

  @override
  void dispose() {
    _headH.dispose();
    _footH.dispose();
    for (final c in _rowCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  double _colWidth(double maxWidth) {
    final inner = maxWidth - Ui.pad * 2;
    if (_count <= 1) return inner;
    if (_count == 2) return (inner - 1) / 2;
    return 156;
  }

  Widget _strip({
    required ScrollController? ctrl,
    required double colW,
    required List<Widget> cells,
    CrossAxisAlignment align = CrossAxisAlignment.start,
  }) {
    final children = <Widget>[];
    for (var i = 0; i < cells.length; i++) {
      if (i > 0) {
        children.add(const VerticalDivider(width: 1, thickness: 1, color: Brand.line));
      }
      final cell = _scrollable ? SizedBox(width: colW, child: cells[i]) : Expanded(child: cells[i]);
      children.add(cell);
    }
    final row = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: align == CrossAxisAlignment.stretch ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
        children: children,
      ),
    );
    if (!_scrollable) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: Ui.pad), child: row);
    }
    return SingleChildScrollView(
      controller: ctrl,
      scrollDirection: Axis.horizontal,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
      child: row,
    );
  }

  void _openAuthor(CompareAuthor a) {
    if (a.id.isNotEmpty) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => AuthorScreen(id: a.id)));
    } else if (a.href.isNotEmpty) {
      Nav.open(context, a.href);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authors = widget.data.authors;
    final rows = widget.data.rows;
    final hasContacts = authors.any((a) => a.contact != null);

    return LayoutBuilder(
      builder: (context, constraints) {
        final colW = _colWidth(constraints.maxWidth);
        return Column(
          children: [
            // Закреплённая шапка авторов: фото и имя всегда перед глазами при прокрутке.
            DecoratedBox(
              decoration: const BoxDecoration(
                color: Brand.studio,
                border: Border(
                  top: BorderSide(color: Brand.line),
                  bottom: BorderSide(color: Brand.ink, width: 1.4),
                ),
              ),
              child: _strip(
                ctrl: _headH,
                colW: colW,
                align: CrossAxisAlignment.stretch,
                cells: [
                  for (var i = 0; i < authors.length; i++)
                    _AuthorHeadCell(
                      author: authors[i],
                      padLeft: i == 0 ? 0 : 12,
                      padRight: i == authors.length - 1 ? 0 : 12,
                      onTap: () => _openAuthor(authors[i]),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: Brand.red,
                onRefresh: widget.onRefresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    children: [
                      for (var idx = 0; idx < rows.length; idx++)
                        Container(
                          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (rows[idx].label.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(Ui.pad, 13, Ui.pad, 6),
                                  child: Text(
                                    rows[idx].label,
                                    style: BrandText.body(size: 12.5, weight: 600, color: Brand.ink3),
                                  ),
                                ),
                              _strip(
                                ctrl: _scrollable ? _rowCtrls[idx] : null,
                                colW: colW,
                                align: CrossAxisAlignment.stretch,
                                cells: [
                                  for (var i = 0; i < authors.length; i++)
                                    _CompareValueCell(
                                      cell: i < rows[idx].cells.length ? rows[idx].cells[i] : const CompareCell(text: '—'),
                                      padLeft: i == 0 ? 0 : 12,
                                      padRight: i == authors.length - 1 ? 0 : 12,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 13),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (hasContacts)
              Container(
                decoration: const BoxDecoration(
                  color: Brand.studio,
                  border: Border(top: BorderSide(color: Brand.line)),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: SafeArea(
                  top: false,
                  child: _strip(
                    ctrl: _footH,
                    colW: colW,
                    align: CrossAxisAlignment.stretch,
                    cells: [
                      for (var i = 0; i < authors.length; i++)
                        Padding(
                          padding: EdgeInsets.only(
                            left: i == 0 ? 0 : 10,
                            right: i == authors.length - 1 ? 0 : 10,
                          ),
                          child: authors[i].contact == null
                              ? const SizedBox.shrink()
                              : Btn(
                                  authors[i].contact!.label,
                                  height: 44,
                                  onPressed: () => PayFlow.start(context, authors[i].contact!),
                                ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AuthorHeadCell extends StatelessWidget {
  const _AuthorHeadCell({
    required this.author,
    required this.padLeft,
    required this.padRight,
    required this.onTap,
  });

  final CompareAuthor author;
  final double padLeft;
  final double padRight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(padLeft, 12, padRight, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 58,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Brand.line, width: 0.6),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9.4),
                child: NetImage(
                  author.photo,
                  placeholder: author.initials.isNotEmpty ? author.initials : initials(author.name),
                ),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: Text(
                    author.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: BrandText.display(size: 15.5, weight: 800, color: Brand.ink),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 16, color: Brand.ink3),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CompareValueCell extends StatelessWidget {
  const _CompareValueCell({
    required this.cell,
    required this.padLeft,
    required this.padRight,
  });

  final CompareCell cell;
  final double padLeft;
  final double padRight;

  @override
  Widget build(BuildContext context) {
    final isBest = cell.bestLabel.isNotEmpty;
    Widget content;

    if (cell.checks.isNotEmpty) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cell.checks.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    cell.checks[i].ok ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded,
                    size: 16,
                    color: cell.checks[i].ok ? Ui.green : Brand.ink3,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    cell.checks[i].text,
                    style: BrandText.body(
                      size: 13.5,
                      weight: cell.checks[i].ok ? 600 : 400,
                      color: cell.checks[i].ok ? Brand.ink : Brand.ink3,
                    ).copyWith(height: 1.25),
                  ),
                ),
              ],
            ),
          ],
        ],
      );
    } else if (cell.pairs.isNotEmpty) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cell.pairs.length; i++) ...[
            if (i > 0) const SizedBox(height: 5),
            cell.pairs[i].label.isEmpty
                ? Text(
                    cell.pairs[i].value,
                    style: BrandText.body(size: 14.5, weight: 700, color: Brand.ink).copyWith(height: 1.25),
                  )
                : SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 1,
                      children: [
                        Text(
                          cell.pairs[i].label,
                          style: BrandText.body(size: 13, color: Brand.ink3).copyWith(height: 1.25),
                        ),
                        Text(
                          cell.pairs[i].value,
                          style: BrandText.body(size: 14.5, weight: 700, color: Brand.ink).copyWith(height: 1.25),
                        ),
                      ],
                    ),
                  ),
          ],
        ],
      );
    } else {
      content = Text(
        cell.text.isEmpty ? '—' : cell.text,
        style: BrandText.body(
          size: 15,
          weight: cell.isEmpty ? 400 : 600,
          color: cell.isEmpty ? Brand.ink3 : Brand.ink,
        ).copyWith(height: 1.3),
      );
    }

    if (isBest) {
      content = Container(
        width: double.infinity,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: Ui.greenSoft.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            content,
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: Brand.studio,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                cell.bestLabel,
                style: BrandText.body(size: 11.5, weight: 700, color: Ui.green).copyWith(height: 1.15),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(left: padLeft, right: padRight),
      child: content,
    );
  }
}

class _CardsTab extends StatelessWidget {
  const _CardsTab({required this.cards, required this.error, required this.onRefresh});

  final List<AuthorCard>? cards;
  final String? error;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final items = cards;
    if (items == null) {
      return error != null ? ErrorView(message: error!, onRetry: onRefresh) : const Loading();
    }
    return RefreshIndicator(
      color: Brand.red,
      onRefresh: onRefresh,
      child: GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 32),
        itemCount: items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 18,
          childAspectRatio: .66,
        ),
        itemBuilder: (_, i) => AuthorTile(card: items[i], aspect: .82),
      ),
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.labels, required this.controller, required this.index, required this.onChanged});
  final List<String> labels;
  final PageController controller;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(Ui.radius)),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth / labels.length;
          return Stack(
            children: [
              AnimatedBuilder(
                animation: controller,
                builder: (context, child) {
                  final page = controller.hasClients && controller.position.haveDimensions
                      ? (controller.page ?? index.toDouble())
                      : index.toDouble();
                  return Positioned(
                    left: page.clamp(0, labels.length - 1) * w,
                    top: 0,
                    bottom: 0,
                    width: w,
                    child: child!,
                  );
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Brand.studio,
                    borderRadius: BorderRadius.circular(Ui.radius - 3),
                    boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 1))],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(i),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: BrandText.body(size: 15.5, weight: i == index ? 700 : 500, color: Brand.ink),
                            child: Text(labels[i]),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onOpenCatalog});
  final VoidCallback onOpenCatalog;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.balance_rounded, size: 44, color: Brand.ink3),
            const SizedBox(height: 12),
            Text('Выберите авторов для сравнения', textAlign: TextAlign.center, style: BrandText.display(size: 21, weight: 800)),
            const SizedBox(height: 8),
            Text(
              'В каталоге сохраните двух или более авторов, затем нажмите «Сравнить». Можно выбрать до пяти авторов.',
              textAlign: TextAlign.center,
              style: BrandText.body(size: 15),
            ),
            const SizedBox(height: 18),
            Btn('Открыть каталог', expand: false, height: 48, onPressed: onOpenCatalog),
          ],
        ),
      ),
    );
  }
}
