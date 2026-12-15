import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../config.dart';
import '../nav.dart';
import 'kit.dart';

/// Заявка бренда: лого, задача, кого ищут, город, «Откликнуться» и «Подробнее».
class RequestCard extends StatelessWidget {
  const RequestCard({super.key, required this.r, required this.onReply});
  final BrandRequest r;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final city = r.facts.where((f) => f.label == 'Город').map((f) => f.value).join();
    final rest = r.facts.where((f) => f.label != 'Город').toList();
    // Как в макете: задача крупно и жирно, рядом метка; ниже — бренд и кого ищут серым.
    final badge = r.badges.isNotEmpty ? r.badges.first : '';
    final sub = [r.brand, if (r.who.isNotEmpty) 'ищут ${r.who.toLowerCase()}'].where((s) => s.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                r.task.isEmpty ? r.brand : r.task,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: BrandText.display(size: 18, weight: 800),
              ),
            ),
            if (badge.isNotEmpty) ...[
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: badge.toLowerCase().startsWith('провер') ? Tag(badge) : Tag(badge, color: Brand.red, bg: Ui.redSoft),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(sub, style: BrandText.body(size: 15.5, color: Brand.ink2)),
        if (r.meta.isNotEmpty)
          Text(r.meta, style: BrandText.body(size: 14, color: Brand.ink3)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(city, style: BrandText.body(size: 15, weight: 700, color: Brand.ink)),
            ),
            for (final f in rest) Text(f.value, style: BrandText.body(size: 15, weight: 700, color: Brand.ink)),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: Btn('Откликнуться', onPressed: onReply, height: 48)),
            const SizedBox(width: 10),
            Expanded(
              child: Btn(
                'Подробнее',
                kind: BtnKind.outline,
                height: 48,
                onPressed: () => Nav.open(context, r.detailsUrl, title: r.brand),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
