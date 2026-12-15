import 'package:html/dom.dart' as dom;
import 'package:material_ui/material_ui.dart';

import '../api/parsers.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../nav.dart';
import '../ui/kit.dart';

/// Поддержка: сверху — как связаться, ниже — информация (частые вопросы и документы).
/// Контакты, часы и ответы берутся со страницы сайта /support.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _Contact {
  const _Contact(this.title, this.handle, this.href, this.icon);
  final String title;
  final String handle;
  final String href;
  final IconData icon;
}

class _Faq {
  const _Faq(this.q, this.a, this.links);
  final String q;
  final String a;
  final List<(String, String)> links;
}

class _SupportScreenState extends State<SupportScreen> {
  static String _t(dom.Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  String _lead = 'Если что-то непонятно или не работает, напишите нам.';
  List<_Contact> _contacts = const [
    _Contact('Написать в бот NAMO', '@namotj_bot', 'tg://resolve?domain=namotj_bot', Icons.send_rounded),
  ];
  String _hours = 'Ежедневно с 9:00 до 21:00 по времени Душанбе. Вне этого времени ответим утром.';
  List<_Faq> _faq = const [];
  List<(String, String)> _docs = const [
    ('Правила размещения', '/rules'),
    ('Конфиденциальность', '/privacy'),
    ('Удаление аккаунта', '/delete-account'),
  ];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await SiteHttp.instance.get('/support');
      final d = Parse.doc(res.body);
      final root = d.querySelector('main') ?? d.body;
      if (root == null) return;
      final lead = _t(root.querySelector('.lead'));
      final lists = root.querySelectorAll('ul');
      final contacts = <_Contact>[];
      var hours = _hours;
      if (lists.isNotEmpty) {
        for (final li in lists.first.querySelectorAll('li')) {
          final label = _t(li.querySelector('b')).replaceAll('.', '').toLowerCase();
          final a = li.querySelector('a');
          if (label.startsWith('час')) {
            final copy = li.clone(true)..querySelector('b')?.remove();
            hours = _t(copy);
          } else if (a != null) {
            final bot = label.startsWith('бот');
            contacts.add(_Contact(
              bot ? 'Написать в бот NAMO' : 'Написать модератору',
              _t(a),
              a.attributes['href'] ?? '',
              bot ? Icons.send_rounded : Icons.support_agent_rounded,
            ));
          }
        }
      }
      final faq = <_Faq>[];
      for (final det in root.querySelectorAll('details')) {
        final q = _t(det.querySelector('summary'));
        final body = det.clone(true)..querySelector('summary')?.remove();
        final links = [
          for (final a in body.querySelectorAll('a[href]')) (_t(a), a.attributes['href']!),
        ];
        if (q.isNotEmpty) faq.add(_Faq(q, _t(body), links));
      }
      final docs = <(String, String)>[];
      if (lists.length > 1) {
        for (final a in lists.last.querySelectorAll('a[href]')) {
          docs.add((_t(a), a.attributes['href']!));
        }
      }
      if (!mounted) return;
      setState(() {
        if (lead.isNotEmpty) _lead = lead.replaceAll(RegExp(r'\s*Страница открыта без входа\.?'), '');
        if (contacts.isNotEmpty) _contacts = contacts;
        _hours = hours;
        if (faq.isNotEmpty) _faq = faq;
        if (docs.isNotEmpty) _docs = docs;
      });
    } catch (_) {
      // нет связи — показываем контакты по умолчанию
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(top: 30, bottom: 12),
        child: Text(text, style: BrandText.display(size: 21, weight: 900)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.studio,
      appBar: AppBar(
        backgroundColor: Brand.studio,
        surfaceTintColor: Brand.studio,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Brand.ink, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Ui.pad, 0, Ui.pad, 36),
        children: [
          // ── Поддержка ──
          Text('Поддержка', style: BrandText.display(size: 32, weight: 900)),
          const SizedBox(height: 8),
          Text(_lead, style: BrandText.body(size: 16)),
          const SizedBox(height: 20),
          for (final c in _contacts) ...[
            _ContactCard(contact: c, onTap: () => Nav.open(context, c.href)),
            const SizedBox(height: 10),
          ],
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Brand.sheet, borderRadius: BorderRadius.circular(Ui.radius)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.schedule_rounded, color: Brand.ink, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Часы работы', style: BrandText.body(size: 15, weight: 700, color: Brand.ink)),
                      const SizedBox(height: 2),
                      Text(_hours, style: BrandText.body(size: 14.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── Информация ──
          _section('Информация'),
          if (_faq.isEmpty && _loading) const Padding(padding: EdgeInsets.all(20), child: Loading()),
          if (_faq.isNotEmpty) ...[
            Text('Частые вопросы', style: BrandText.body(size: 14, weight: 700, color: Brand.ink3)),
            const SizedBox(height: 8),
            for (final f in _faq) _FaqTile(faq: f),
          ],
          const SizedBox(height: 22),
          Text('Документы', style: BrandText.body(size: 14, weight: 700, color: Brand.ink3)),
          const SizedBox(height: 4),
          for (var i = 0; i < _docs.length; i++)
            InkWell(
              onTap: () => Nav.open(context, _docs[i].$2, title: _docs[i].$1),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  border: i == _docs.length - 1 ? null : const Border(bottom: BorderSide(color: Brand.line)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.description_outlined, color: Brand.ink, size: 22),
                    const SizedBox(width: 14),
                    Expanded(child: Text(_docs[i].$1, style: BrandText.body(size: 16.5, color: Brand.ink, weight: 500))),
                    const Icon(Icons.chevron_right_rounded, color: Brand.ink3),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({required this.contact, required this.onTap});
  final _Contact contact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Brand.studio,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ui.radius),
        side: const BorderSide(color: Brand.line, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Ui.radius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(12)),
                child: Icon(contact.icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(contact.title, style: BrandText.display(size: 16.5, weight: 800)),
                    Text(contact.handle, style: BrandText.body(size: 14, color: Brand.ink3)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Brand.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

class _FaqTile extends StatelessWidget {
  const _FaqTile({required this.faq});
  final _Faq faq;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          iconColor: Brand.ink,
          collapsedIconColor: Brand.ink3,
          title: Text(faq.q, style: BrandText.body(size: 16.5, weight: 700, color: Brand.ink)),
          children: [
            Text(faq.a, style: BrandText.body(size: 15)),
            if (faq.links.isNotEmpty)
              Wrap(
                spacing: 4,
                children: [
                  for (final l in faq.links)
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => Nav.open(context, l.$2, title: l.$1),
                      child: Text(
                        _cap(l.$1),
                        style: BrandText.body(size: 14.5, weight: 700, color: Brand.red),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
