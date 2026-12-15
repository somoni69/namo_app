import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../pay/pay_flow.dart';
import '../ui/kit.dart';
import 'author_screen.dart';

/// Лента: крупные фото авторов, листаются вверх. Вкладки — «Новые», «Для вас»
/// (рейтинг NAMO, как каталог на сайте) и выбранный город.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  int _tab = 0;
  String _city = 'Душанбе';
  final _feeds = <String, _Feed>{};

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final c = p.getString('feed_city');
      if (c != null && c.isNotEmpty && mounted) setState(() => _city = c);
    });
  }

  CatalogFilter get _filter => switch (_tab) {
    0 => const CatalogFilter(sort: 'new'),
    1 => const CatalogFilter(),
    _ => CatalogFilter(city: _city),
  };

  _Feed get _feed => _feeds.putIfAbsent(_tab == 2 ? 'city:$_city' : 'tab:$_tab', () => _Feed(_filter));

  Future<void> _pickCity() async {
    final opts = await NamoApi.catalogOptions();
    if (!mounted) return;
    final c = await pickOne(context, title: 'Город', options: [for (final c in opts.cities) (c, c)], current: _city);
    if (c == null || !mounted) return;
    (await SharedPreferences.getInstance()).setString('feed_city', c);
    setState(() {
      _city = c;
      _tab = 2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    return ColoredBox(
      color: Brand.ink,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: _FeedPager(key: ValueKey(feed), feed: feed),
          ),
          // Затемнение под вкладками, чтобы их было видно на светлом фото.
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 140,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x99000000), Color(0x00000000)],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Ui.pad, 10, Ui.pad, 0),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/brand/mark-mono.png',
                      height: 26,
                      color: Colors.white,
                      colorBlendMode: BlendMode.srcIn,
                      errorBuilder: (_, _, _) => Text('NAMO', style: BrandText.display(size: 20, color: Colors.white)),
                    ),
                    const SizedBox(width: 16),
                    _TopTab('Новые', _tab == 0, () => setState(() => _tab = 0)),
                    _TopTab('Для вас', _tab == 1, () => setState(() => _tab = 1)),
                    _TopTab(_city, _tab == 2, () => _tab == 2 ? _pickCity() : setState(() => _tab = 2), more: true),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopTab extends StatelessWidget {
  const _TopTab(this.label, this.on, this.onTap, {this.more = false});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final bool more;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: on,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: BrandText.body(
                      size: 17,
                      weight: on ? 700 : 500,
                      color: on ? Colors.white : const Color(0xCCFFFFFF),
                    ),
                  ),
                  if (more && on) const Icon(Icons.expand_more_rounded, color: Colors.white, size: 18),
                ],
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 2.5,
                width: on ? 28 : 0,
                color: Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Список одной вкладки ленты: страницы каталога подгружаются по мере листания.
class _Feed extends ChangeNotifier {
  _Feed(this.filter);
  final CatalogFilter filter;
  final items = <AuthorCard>[];
  int page = 0;
  bool more = true;
  bool loading = false;
  String? error;

  Future<void> load({bool reset = false}) async {
    if (loading) return;
    if (reset) {
      items.clear();
      page = 0;
      more = true;
    }
    if (!more) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final r = await NamoApi.catalog(filter, page: page + 1);
      final seen = items.map((e) => e.id).toSet();
      items.addAll(r.items.where((e) => e.photo.isNotEmpty && seen.add(e.id)));
      page++;
      more = r.hasMore && r.items.isNotEmpty;
    } on SiteException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Лента не загрузилась.';
    }
    loading = false;
    notifyListeners();
  }
}

class _FeedPager extends StatefulWidget {
  const _FeedPager({super.key, required this.feed});
  final _Feed feed;

  @override
  State<_FeedPager> createState() => _FeedPagerState();
}

class _FeedPagerState extends State<_FeedPager> {
  bool _warmed = false;

  @override
  void initState() {
    super.initState();
    if (widget.feed.items.isEmpty) widget.feed.load();
  }

  void _precache(int i) {
    final items = widget.feed.items;
    // Анкету текущей карточки — заранее: «Анкета» откроется сразу, без загрузки.
    if (i >= 0 && i < items.length) NamoApi.prefetchProfile(items[i].id);
    for (final j in [i, i + 1, i + 2]) {
      if (j >= 0 && j < items.length) {
        // Следующие фото — заранее и в том же размере, что покажет NetImage: листать без ожидания.
        final mq = MediaQuery.of(context);
        precacheImage(
          ResizeImage(
            CachedNetworkImageProvider(
              SiteHttp.instance.resolve(items[j].tallPhoto).toString(),
              headers: {'User-Agent': SiteHttp.instance.userAgent},
            ),
            width: (mq.size.width * mq.devicePixelRatio).round(),
          ),
          context,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.feed,
      builder: (context, _) {
        final f = widget.feed;
        if (f.items.isNotEmpty && !_warmed) {
          _warmed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _precache(0); // фото и анкета первых карточек — сразу после списка
          });
        }
        if (f.items.isEmpty) {
          if (f.error != null) {
            return Theme(
              data: ThemeData.dark(),
              child: ErrorView(message: f.error!, onRetry: () => f.load(reset: true)),
            );
          }
          if (!f.loading && !f.more) {
            return Center(
              child: Text('Пока никого нет', style: BrandText.body(size: 17, color: Colors.white)),
            );
          }
          return const Loading(color: Colors.white);
        }
        return RefreshIndicator(
          color: Brand.red,
          onRefresh: () => f.load(reset: true),
          edgeOffset: 80,
          child: PageView.builder(
            scrollDirection: Axis.vertical,
            itemCount: f.items.length + (f.more ? 1 : 0),
            onPageChanged: (i) {
              _precache(i);
              if (i >= f.items.length - 4) f.load();
            },
            itemBuilder: (context, i) {
              if (i >= f.items.length) return const Loading(color: Colors.white);
              return _FeedCard(card: f.items[i]);
            },
          ),
        );
      },
    );
  }
}

class _FeedCard extends StatelessWidget {
  const _FeedCard({required this.card});
  final AuthorCard card;

  void _openProfile(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AuthorScreen(id: card.id, preview: card),
    ),
  );

  Future<void> _contact(BuildContext context) async {
    // Сумму и адрес оплаты знает только анкета — берём их оттуда.
    try {
      final p = await NamoApi.profile(card.id);
      if (!context.mounted) return;
      final c = p.contact;
      if (c == null) {
        _openProfile(context);
        return;
      }
      await PayFlow.start(context, c);
    } on SiteException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = 22.0;
    return GestureDetector(
      onTap: () => _openProfile(context),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Hero(
            tag: 'author-${card.id}',
            child: NetImage(card.tallPhoto, placeholder: initials(card.name), alignment: const Alignment(0, -.3)),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [.45, 1],
                colors: [Color(0x00000000), Color(0xE6000000)],
              ),
            ),
          ),
          Positioned(
            left: Ui.pad,
            right: Ui.pad,
            bottom: bottomPad,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (card.isTop || card.isVerified)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        if (card.isTop) const Tag('ТОП', color: Colors.white, bg: Brand.red),
                        if (card.isVerified) const Tag('Проверено', icon: Icons.check_rounded),
                      ],
                    ),
                  ),
                Text(
                  card.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: BrandText.display(size: 44, weight: 900, color: Colors.white),
                ),
                const SizedBox(height: 8),
                Text(card.line, style: BrandText.body(size: 18, color: Colors.white, weight: 500)),
                if (card.summary.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(card.summary, style: BrandText.body(size: 16, color: const Color(0xE6FFFFFF))),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(flex: 4, child: Btn('Связаться', onPressed: () => _contact(context), height: 54)),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: Btn('Анкета', onPressed: () => _openProfile(context), kind: BtnKind.white, height: 54),
                    ),
                    const SizedBox(width: 10),
                    ListenableBuilder(
                      listenable: Session.instance,
                      builder: (context, _) => FavButton(
                        size: 54,
                        on: Session.instance.isFav(card.id),
                        onTap: () => Session.instance.toggleFav(card.id),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
