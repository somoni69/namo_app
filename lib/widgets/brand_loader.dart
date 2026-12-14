import 'package:material_ui/material_ui.dart';

import '../config.dart';

/// Заставка поверх WebView, пока грузится первая страница.
/// Повторяет нативный сплэш (белый фон, знак NAMO), чтобы не было белой вспышки.
class BrandLoader extends StatelessWidget {
  const BrandLoader({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Brand.studio,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/brand/splash-mark.png',
              width: 168,
              filterQuality: FilterQuality.medium,
            ),
            const SizedBox(height: 28),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: Brand.red),
            ),
          ],
        ),
      ),
    );
  }
}
