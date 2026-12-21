import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:namo_app/api/models.dart';
import 'package:namo_app/screens/compare_screen.dart';

void main() {
  testWidgets('сравнение авторов: 2 колонки, цены по строкам, лучший вариант и проверки', (tester) async {
    final data = CompareData(
      ids: '12,15',
      authors: [
        CompareAuthor(
          id: '12',
          name: 'Дина',
          initials: 'Д',
          photo: '',
          href: '/p/12',
          contact: null,
        ),
        CompareAuthor(
          id: '15',
          name: 'Кимиё',
          initials: 'К',
          photo: '',
          href: '/p/15',
          contact: null,
        ),
      ],
      rows: [
        CompareRow(label: 'Кто', cells: [CompareCell(text: 'Модель'), CompareCell(text: 'Модель')]),
        CompareRow(
          label: 'Цены',
          cells: [
            CompareCell(
              pairs: [
                SpecItem('Сторис', '300'),
                SpecItem('Reels', '700'),
                SpecItem('Съёмка', '1200'),
              ],
              bestLabel: 'Дешевле всех',
            ),
            CompareCell(text: '—'),
          ],
        ),
        CompareRow(
          label: 'Что проверено',
          cells: [
            CompareCell(checks: [
              CompareCheck(text: 'Анкета', ok: true),
              CompareCheck(text: 'Ответы не подтверждены', ok: false),
            ]),
            CompareCell(checks: [
              CompareCheck(text: 'Анкета', ok: true),
              CompareCheck(text: 'Отвечает брендам', ok: true),
            ]),
          ],
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      home: CompareScreen(
        ids: '12,15',
        loader: (_) async => data,
        cardsLoader: (_) async => const [],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Сравнение авторов'), findsOneWidget);
    expect(find.text('Дина'), findsOneWidget);
    expect(find.text('Кимиё'), findsOneWidget);
    expect(find.text('ДДина'), findsNothing);
    expect(find.text('ККимиё'), findsNothing);
    expect(find.text('Сторис'), findsOneWidget);
    expect(find.text('300'), findsOneWidget);
    expect(find.text('Reels'), findsOneWidget);
    expect(find.text('700'), findsOneWidget);
    expect(find.text('Дешевле всех'), findsOneWidget);
    expect(find.text('Ответы не подтверждены'), findsOneWidget);
    expect(find.text('Отвечает брендам'), findsOneWidget);
  });

  testWidgets('сравнение авторов: пустой экран при отсутствии авторов', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CompareScreen(
        ids: '',
        loader: (_) async => const CompareData(ids: '', authors: [], rows: []),
        cardsLoader: (_) async => const [],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Выберите авторов для сравнения'), findsOneWidget);
    expect(find.text('Открыть каталог'), findsOneWidget);
  });
}
