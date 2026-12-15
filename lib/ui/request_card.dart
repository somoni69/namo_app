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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 40, height: 40, child: NetImage(r.logo ?? '', placeholder: r.initials)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.brand,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BrandText.display(size: 18, weight: 800),
                  ),
                  if (r.meta.isNotEmpty || r.badges.isNotEmpty)
                    Text(
                      [...r.badges, r.meta].where((s) => s.isNotEmpty).join(' · '),
                      style: BrandText.body(size: 13, color: Ui.green, weight: 600),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(r.task, style: BrandText.body(size: 16, color: Brand.ink)),
        if (r.who.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Ищут: ${r.who.toLowerCase()}', style: BrandText.body(size: 14.5, color: Brand.ink3)),
        ],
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
