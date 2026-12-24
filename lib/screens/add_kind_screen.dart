import 'package:material_ui/material_ui.dart';

import '../api/namo_api.dart';
import '../api/parsers.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../ui/kit.dart';
import 'login_screen.dart';

/// «Кто вы?» — первый шаг анкеты автора (/add): выбор категории карточками.
class AddKindScreen extends StatefulWidget {
  const AddKindScreen({super.key, this.reply});

  /// Объявление, с которого пришли («Откликнуться»): сайт запомнит его, и отклик уйдёт сам.
  final String? reply;

  @override
  State<AddKindScreen> createState() => _AddKindScreenState();
}

class _Kind {
  const _Kind(this.slug, this.title, this.text, this.icon);
  final String slug;
  final String title;
  final String text;
  final IconData icon;
}

class _AddKindScreenState extends State<AddKindScreen> {
  static const _known = {
    'blogger': ('Ведёте блог: Instagram, TikTok, Telegram или YouTube', Icons.campaign_outlined),
    'model': ('Снимаетесь для брендов, каталогов и рекламы', Icons.photo_camera_front_outlined),
    'smm': ('Ведёте соцсети брендов, снимаете и монтируете контент', Icons.trending_up_rounded),
    'pro': ('Ведёте мероприятия, фотографируете, делаете макияж, выступаете, занимаетесь дизайном', Icons.mic_none_rounded),
  };

  static final _fallback = [
    for (final e in const [
      ('blogger', 'Блогер'),
      ('model', 'Модель'),
      ('smm', 'SMM-специалист'),
      ('pro', 'Ведущий, фотограф, визажист, артист, дизайнер'),
    ])
      _Kind(e.$1, e.$2, _known[e.$1]!.$1, _known[e.$1]!.$2),
  ];

  List<_Kind> _kinds = _fallback;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _href(_Kind k) {
    final ad = int.tryParse(widget.reply ?? '');
    return ad == null ? '/add/${k.slug}' : '/add/${k.slug}?reply=$ad';
  }

  /// Категории берём с сайта: появится новая — она будет и здесь.
  Future<void> _load() async {
    try {
      final res = await SiteHttp.instance.get('/add');
      final links = Parse.doc(res.body).querySelectorAll('ul.kind-pick a[href]');
      final kinds = <_Kind>[];
      for (final a in links) {
        final slug = RegExp(r'^/add/([a-z]+)$').firstMatch(a.attributes['href'] ?? '')?.group(1);
        if (slug == null) continue;
        final k = _known[slug];
        kinds.add(_Kind(slug, a.text.trim(), k?.$1 ?? '', k?.$2 ?? Icons.person_outline_rounded));
      }
      if (kinds.isNotEmpty && mounted) setState(() => _kinds = kinds);
    } catch (_) {
      // нет связи — показываем известные категории
    }
  }

  @override
  Widget build(BuildContext context) {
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
        title: Text('Кто вы?', style: BrandText.display(size: 22, weight: 800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 32),
        children: [
          Text(
            'Выберите, чем занимаетесь: по анкете бренды найдут вас в каталоге.',
            style: BrandText.body(size: 16),
          ),
          const SizedBox(height: 22),
          for (final k in _kinds) ...[
            _KindCard(kind: k, onTap: () => Nav.open(context, _href(k), title: k.title)),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 14),
          const Divider(height: 1, color: Brand.line),
          const SizedBox(height: 18),
          Text('Вы компания?', style: BrandText.display(size: 18, weight: 800)),
          const SizedBox(height: 4),
          Text('Разместите объявление — подходящие авторы откликнутся сами.', style: BrandText.body(size: 15)),
          const SizedBox(height: 12),
          Btn('Разместить объявление', kind: BtnKind.outline, onPressed: () => Nav.open(context, '/add/brand', title: 'Объявление')),
          ListenableBuilder(
            listenable: Session.instance,
            builder: (context, _) => Session.instance.loggedIn
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Center(
                      child: TextButton(
                        onPressed: () => LoginScreen.show(context),
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: 'Уже есть анкета? ', style: BrandText.body(size: 15, color: Brand.ink3)),
                          TextSpan(text: 'Войти', style: BrandText.body(size: 15, weight: 700, color: Brand.red)),
                        ])),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _KindCard extends StatelessWidget {
  const _KindCard({required this.kind, required this.onTap});
  final _Kind kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Brand.studio,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Brand.line, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(14)),
                child: Icon(kind.icon, color: Brand.ink, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(kind.title, style: BrandText.display(size: 18, weight: 800)),
                    if (kind.text.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(kind.text, style: BrandText.body(size: 14, color: Brand.ink3)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, color: Brand.ink3),
            ],
          ),
        ),
      ),
    );
  }
}
