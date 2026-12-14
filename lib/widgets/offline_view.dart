import 'package:material_ui/material_ui.dart';

import '../config.dart';

/// Экран «нет соединения» в стиле сайта.
class OfflineView extends StatelessWidget {
  const OfflineView({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Brand.studio,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Image.asset('assets/brand/splash-mark.png', width: 72),
            const SizedBox(height: 28),
            Text('Нет соединения', style: BrandText.display()),
            const SizedBox(height: 12),
            Text(
              'Проверьте интернет и попробуйте ещё раз. '
              'Страница откроется сама, как только связь вернётся.',
              style: BrandText.body(),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: Brand.red,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: BrandText.display(size: 16, weight: 700, color: Colors.white),
                ).copyWith(
                  overlayColor: const WidgetStatePropertyAll(Brand.redPress),
                ),
                child: const Text('Обновить'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
