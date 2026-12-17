import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/ui/promo_banners.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 390, child: child),
        ),
      );

  const samplePromos = [
    Promo(id: 1, title: 'Баннер один', text: 'Описание первого баннера', href: '/go/promo/1'),
    Promo(id: 2, title: 'Баннер два', text: 'Описание второго баннера', href: '/go/promo/2'),
    Promo(id: 3, title: 'Баннер три', text: 'Описание третьего баннера', href: '/go/promo/3'),
  ];

  testWidgets('один баннер рендерится с увеличенной высотой и без индикаторов', (tester) async {
    final seen = <int>[];
    await tester.pumpWidget(
      wrap(
        PromoBanners(
          loader: () async => [samplePromos.first],
          onSeen: (ids) async => seen.addAll(ids),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Баннер один'), findsOneWidget);
    expect(seen, [1]);

    final box = tester.getSize(find.byType(PageView));
    expect(box.height, PromoBanners.bannerHeight);
    expect(find.byType(AnimatedContainer), findsNothing);
  });

  /// Продвигает часы на [interval], затем прокручивает анимацию перелистывания PageView.
  Future<void> advanceSlide(WidgetTester tester, Duration interval) async {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(interval);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('несколько баннеров автоматически листаются по таймеру и зацикливаются вперёд', (tester) async {
    final seen = <int>[];
    await tester.pumpWidget(
      wrap(
        PromoBanners(
          interval: const Duration(seconds: 2),
          loader: () async => samplePromos,
          onSeen: (ids) async => seen.addAll(ids),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(seen, [1]);

    // Проходит 2 с — карусель сама пролистывает на второй баннер.
    await advanceSlide(tester, const Duration(seconds: 2));
    expect(seen, [1, 2]);

    // Ещё 2 с — на третий.
    await advanceSlide(tester, const Duration(seconds: 2));
    expect(seen, [1, 2, 3]);

    // Ещё 2 с — плавно возвращается вперёд к первому, не дублируя показ.
    await advanceSlide(tester, const Duration(seconds: 2));
    expect(seen, [1, 2, 3]);
    expect(find.text('Баннер один'), findsWidgets);
  });

  testWidgets('удержание пальца ставит таймер на паузу, отпускание возобновляет', (tester) async {
    final seen = <int>[];
    await tester.pumpWidget(
      wrap(
        PromoBanners(
          interval: const Duration(seconds: 2),
          loader: () async => samplePromos,
          onSeen: (ids) async => seen.addAll(ids),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(seen, [1]);

    // Пользователь зажимает баннер на 3 секунды — слайд не должен переключиться.
    final center = tester.getCenter(find.byType(PageView));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(seconds: 3));
    expect(seen, [1]);

    // Отпускает — таймер возобновляется и листает дальше.
    await gesture.up();
    await tester.pump();
    await advanceSlide(tester, const Duration(seconds: 2));
    expect(seen, [1, 2]);
  });

  testWidgets('ручной горизонтальный свайп листает к следующему баннеру и засчитывает показ', (tester) async {
    final seen = <int>[];
    await tester.pumpWidget(
      wrap(
        PromoBanners(
          interval: const Duration(seconds: 5),
          loader: () async => samplePromos,
          onSeen: (ids) async => seen.addAll(ids),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(seen, [1]);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(seen, [1, 2]);
  });

  testWidgets('скрытая вкладка (TickerMode=false) останавливает таймер', (tester) async {
    final seen = <int>[];
    await tester.pumpWidget(
      wrap(
        TickerMode(
          enabled: false,
          child: PromoBanners(
            interval: const Duration(seconds: 2),
            loader: () async => samplePromos,
            onSeen: (ids) async => seen.addAll(ids),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));

    // Пока вкладка неактивна, автоскролл не срабатывает и лишние показы не отправляются.
    expect(seen, [1]);
  });
}
