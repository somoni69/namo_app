import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../config.dart';
import '../nav.dart';
import 'kit.dart';

/// Промо-баннеры над выдачей — из CRM (/api/promos?place=catalog).
/// Пока баннеров нет — заглушка «Здесь может быть ваше объявление» → поддержка.
/// Если баннеров несколько, работает бесконечная горизонтальная карусель с автопрокруткой
/// (пауза при удержании/свайпе и при переключении вкладки за счёт TickerMode).
/// Просмотры и нажатия считает сайт: показанный баннер — /api/promos/seen,
/// нажатие — переход через `/go/promo/<id>`.
class PromoBanners extends StatefulWidget {
  const PromoBanners({
    super.key,
    this.loader,
    this.onSeen,
    this.onOpen,
    this.interval = const Duration(seconds: 5),
  });

  /// Высота карточки рекламного баннера (~1.9:1 на экране телефона).
  static const double bannerHeight = 184;

  /// Источник баннеров (по умолчанию — API сайта). Удобно подменять в тестах.
  final Future<List<Promo>> Function()? loader;

  /// Колбэк учёта показа баннера (по умолчанию — `NamoApi.promoSeen`).
  final Future<void> Function(List<int> ids)? onSeen;

  /// Колбэк открытия баннера (по умолчанию — `NamoApi.promoGo` + `Nav.open`).
  final Future<void> Function(Promo promo)? onOpen;

  /// Интервал автопрокрутки между баннерами.
  final Duration interval;

  @override
  State<PromoBanners> createState() => PromoBannersState();
}

class PromoBannersState extends State<PromoBanners> with SingleTickerProviderStateMixin {
  static const _stub = [
    Promo(title: 'Здесь может быть ваше объявление', text: 'Расскажите о бренде авторам NAMO', href: '/support'),
  ];

  /// При 0.92 и отступе карточки 5 px активный баннер выравнивается по Ui.pad (20 px),
  /// а слева и справа аккуратно выглядывают края соседних баннеров (~10 px).
  static const double _carouselFraction = 0.92;
  static const int _loopBase = 1000;

  List<Promo> _items = _stub;
  PageController _page = PageController();
  int _gen = 0;
  int _rawPage = 0;
  int _at = 0;

  late final AnimationController _progress = AnimationController(vsync: this, duration: widget.interval)
    ..addStatusListener(_onProgressStatus);

  bool _pointerDown = false;
  bool _userScrolling = false;
  bool _pageChangedDuringDrag = false;
  bool _animating = false;

  /// Баннеры, о показе которых сайт уже знает (за этот заход на экран).
  final _seen = <int>{};

  bool get _isCarousel => _items.length > 1;
  bool get _paused => _pointerDown || _userScrolling;

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  @override
  void didUpdateWidget(covariant PromoBanners oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interval != widget.interval) {
      _progress.duration = widget.interval;
    }
  }

  /// Перезагрузить список промо-баннеров (например, при pull-to-refresh).
  Future<void> reload() async {
    final load = widget.loader ?? NamoApi.promos;
    final List<Promo> list;
    try {
      list = await load();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final next = list.isEmpty ? _stub : list;
    if (_samePromos(_items, next)) {
      if (list.isNotEmpty) _markSeen(_at);
      return;
    }
    _applyItems(next);
  }

  bool _samePromos(List<Promo> a, List<Promo> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].title != b[i].title ||
          a[i].text != b[i].text ||
          a[i].image != b[i].image ||
          a[i].href != b[i].href) {
        return false;
      }
    }
    return true;
  }

  void _applyItems(List<Promo> next) {
    final carousel = next.length > 1;
    final startPage = carousel ? next.length * _loopBase : 0;
    final old = _page;

    _progress.stop();
    _progress.value = 0;
    _animating = false;
    _userScrolling = false;
    _pageChangedDuringDrag = false;

    setState(() {
      _items = next;
      _at = 0;
      _rawPage = startPage;
      _page = PageController(
        initialPage: startPage,
        viewportFraction: carousel ? _carouselFraction : 1.0,
      );
      _gen++;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());

    _markSeen(0);
    if (carousel && !_paused) {
      _progress.forward(from: 0);
    }
  }

  void _onProgressStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (!mounted || !_isCarousel || _paused || _animating) return;
    unawaited(_advance());
  }

  Future<void> _advance() async {
    if (!_page.hasClients || !_isCarousel || _paused) return;
    _animating = true;
    final target = _rawPage + 1;
    try {
      await _page.animateToPage(
        target,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _animating = false;
    }
    if (mounted && _isCarousel && !_paused) {
      _progress.forward(from: 0);
    }
  }

  Future<void> _jumpTo(int index) async {
    if (!_page.hasClients || !_isCarousel || index == _at) return;
    HapticFeedback.selectionClick();
    _progress.stop();
    _animating = true;
    final target = _rawPage + (index - _at);
    try {
      await _page.animateToPage(
        target,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _animating = false;
    }
    if (mounted && _isCarousel && !_paused) {
      _progress.forward(from: 0);
    }
  }

  void _resumeProgress({bool reset = false}) {
    if (!mounted || !_isCarousel || _paused || _animating) return;
    if (reset) {
      _progress.forward(from: 0);
    } else if (_progress.value >= 1.0) {
      unawaited(_advance());
    } else {
      _progress.forward();
    }
  }

  void _markSeen(int i) {
    final id = i >= 0 && i < _items.length ? _items[i].id : null;
    if (id != null && _seen.add(id)) {
      final send = widget.onSeen ?? NamoApi.promoSeen;
      unawaited(send([id]));
    }
  }

  Future<void> _open(Promo p) async {
    final custom = widget.onOpen;
    if (custom != null) {
      await custom(p);
      return;
    }
    final go = p.id == null ? p.href : await NamoApi.promoGo(p.href);
    if (mounted) await Nav.open(context, go);
  }

  @override
  void dispose() {
    _progress.removeStatusListener(_onProgressStatus);
    _progress.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final carousel = _isCarousel;
    return Column(
      children: [
        SizedBox(
          height: PromoBanners.bannerHeight,
          child: Listener(
            onPointerDown: (_) {
              if (!carousel) return;
              _pointerDown = true;
              _progress.stop();
            },
            onPointerUp: (_) {
              if (!carousel) return;
              _pointerDown = false;
              if (!_userScrolling) {
                final reset = _pageChangedDuringDrag;
                _pageChangedDuringDrag = false;
                _resumeProgress(reset: reset);
              }
            },
            onPointerCancel: (_) {
              if (!carousel) return;
              _pointerDown = false;
              if (!_userScrolling) {
                final reset = _pageChangedDuringDrag;
                _pageChangedDuringDrag = false;
                _resumeProgress(reset: reset);
              }
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (!carousel) return false;
                if (n is ScrollStartNotification && n.dragDetails != null) {
                  _userScrolling = true;
                  _pageChangedDuringDrag = false;
                  _progress.stop();
                } else if (n is ScrollEndNotification && _userScrolling) {
                  _userScrolling = false;
                  final reset = _pageChangedDuringDrag;
                  _pageChangedDuringDrag = false;
                  _resumeProgress(reset: reset);
                }
                return false;
              },
              child: PageView.builder(
                key: ValueKey('promo_$_gen'),
                controller: _page,
                physics: carousel ? const PageScrollPhysics() : const NeverScrollableScrollPhysics(),
                itemCount: carousel ? null : _items.length,
                onPageChanged: (rawIndex) {
                  final real = rawIndex % _items.length;
                  _progress.value = 0;
                  setState(() {
                    _rawPage = rawIndex;
                    _at = real;
                  });
                  _markSeen(real);
                  if (_userScrolling || _pointerDown) {
                    _pageChangedDuringDrag = true;
                  } else if (!_animating && carousel) {
                    _progress.forward(from: 0);
                  }
                },
                itemBuilder: (context, rawIndex) {
                  final item = _items[rawIndex % _items.length];
                  return Padding(
                    padding: EdgeInsets.symmetric(horizontal: carousel ? 5 : Ui.pad),
                    child: RepaintBoundary(
                      child: _PromoCard(item: item, onTap: () => _open(item)),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (carousel)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: RepaintBoundary(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _items.length; i++)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _jumpTo(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                        child: _PromoDot(active: i == _at, progress: _progress),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PromoDot extends StatelessWidget {
  const _PromoDot({required this.active, required this.progress});
  final bool active;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: active ? 28 : 6,
      height: 5,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Brand.line,
        borderRadius: BorderRadius.circular(3),
      ),
      child: active
          ? AnimatedBuilder(
              animation: progress,
              builder: (context, child) => Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress.value.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: child,
                ),
              ),
              child: const ColoredBox(color: Brand.ink),
            )
          : null,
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
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(textScaler: media.textScaler.clamp(maxScaleFactor: 1.2)),
      child: Material(
        color: Brand.ink,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image != null) ...[
                NetImage(image),
                // Градиент снизу-слева к правому верхнему углу: картинка/лого справа сверху читается ярче,
                // а заголовок и описание внизу слева всегда имеют высокий контраст.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomLeft,
                      end: Alignment.topRight,
                      stops: [0.0, 0.58, 1.0],
                      colors: [Color(0xEB0B0B0C), Color(0xA60B0B0C), Color(0x380B0B0C)],
                    ),
                  ),
                ),
              ] else
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF1A1A1D), Color(0xFF0B0B0C)],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Tag('Реклама', color: Colors.white, bg: Brand.red),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: BrandText.display(size: 20, weight: 800, color: Colors.white),
                              ),
                              if (item.text.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  item.text,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: BrandText.body(size: 13.5, color: const Color(0xCCFFFFFF)),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0x26FFFFFF),
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0x33FFFFFF)),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(Icons.arrow_forward_rounded, size: 20, color: Colors.white),
                        ),
                      ],
                    ),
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
