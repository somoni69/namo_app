import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/parsers.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../ui/author_tile.dart';
import '../ui/kit.dart';
import 'home_shell.dart';

/// Сохранённые авторы. У бренда они же — избранное на сайте.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  List<AuthorCard>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final ids = Session.instance.favs.toList();
    if (ids.isEmpty) {
      setState(() => _items = []);
      return;
    }
    try {
      final res = await SiteHttp.instance.get('/api/cards', query: {'ids': ids.take(60).join(',')});
      final cards = Parse.cards(Parse.doc('<div>${res.body}</div>'));
      // Анкету сняли с публикации — из сохранённых её убираем.
      final alive = cards.map((c) => c.id).toSet();
      for (final id in ids) {
        if (!alive.contains(id) && cards.isNotEmpty) Session.instance.favs.remove(id);
      }
      if (mounted) setState(() => _items = cards);
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text('Сохранённые', style: BrandText.display(size: 22, weight: 800)),
        actions: [
          if (items != null && items.isNotEmpty) ...[
            IconButton(
              tooltip: 'Поделиться списком',
              icon: const Icon(Icons.ios_share_rounded, color: Brand.ink),
              onPressed: () => SharePlus.instance.share(ShareParams(
                text: 'Авторы NAMO\n${SiteHttp.instance.resolve('/favorites?ids=${items.map((c) => c.id).join(',')}')}',
              )),
            ),
            if (items.length >= 2)
              TextButton(
                onPressed: () => Nav.open(context, '/compare?ids=${items.take(5).map((c) => c.id).join(',')}', title: 'Сравнение'),
                child: Text('Сравнить', style: BrandText.body(size: 15, weight: 700, color: Brand.red)),
              ),
          ],
        ],
      ),
      body: items == null
          ? (_error != null ? ErrorView(message: _error!, onRetry: _load) : const Loading())
          : items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.bookmark_border_rounded, size: 44, color: Brand.ink3),
                        const SizedBox(height: 12),
                        Text('Пока никого', style: BrandText.display(size: 22, weight: 800)),
                        const SizedBox(height: 8),
                        Text('Нажимайте на закладку в анкете или ленте — авторы сохранятся здесь.',
                            textAlign: TextAlign.center, style: BrandText.body(size: 15)),
                        const SizedBox(height: 18),
                        Btn('Найти авторов', expand: false, height: 48, onPressed: () => HomeShell.go(1, popToRoot: context)),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: Brand.red,
                  onRefresh: _load,
                  child: GridView.builder(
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
                ),
    );
  }
}
