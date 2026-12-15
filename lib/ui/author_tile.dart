import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../config.dart';
import '../screens/author_screen.dart';
import 'kit.dart';

/// Карточка автора в сетке: фото, «сохранить», имя, «Модель, Душанбе».
class AuthorTile extends StatelessWidget {
  const AuthorTile({super.key, required this.card, this.aspect = 1.0, this.compact = false});

  final AuthorCard card;
  final double aspect;

  /// Без кнопки «сохранить» и с одной строкой под фото (похожие авторы).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${card.name}, ${card.line}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AuthorScreen(id: card.id, preview: card),
          ),
        ),
        child: Pressable(
          scale: .97,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: aspect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Ui.radius),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(card.gridPhoto, placeholder: initials(card.name)),
                      if (card.isTop)
                        const Positioned(
                          left: 8,
                          top: 8,
                          child: Tag('ТОП', color: Colors.white, bg: Brand.red),
                        ),
                      if (!compact)
                        Positioned(
                          right: 8,
                          top: 8,
                          child: ListenableBuilder(
                            listenable: Session.instance,
                            builder: (context, _) => FavButton(
                              on: Session.instance.isFav(card.id),
                              onTap: () => Session.instance.toggleFav(card.id),
                              size: 36,
                            ),
                          ),
                        ),
                      if (card.hasVideo)
                        const Positioned(
                          left: 8,
                          bottom: 8,
                          child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 24),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                card.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: BrandText.display(size: compact ? 15 : 17, weight: 800),
              ),
              const SizedBox(height: 2),
              Text(
                compact ? card.city : card.line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: BrandText.body(size: compact ? 13 : 14.5, color: Brand.ink3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
