import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../config.dart';
import 'kit.dart';

/// Дни календаря занятости: ГГГГ-ММ-ДД ↔ дата и подписи по-русски, как на сайте.
abstract final class Days {
  static const _months = [
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря',
  ];
  static const monthsNom = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];
  static const weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  static String iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime? parse(String? s) => s == null ? null : DateTime.tryParse(s);

  /// «18 декабря».
  static String words(String iso) {
    final d = parse(iso);
    return d == null ? iso : '${d.day} ${_months[d.month - 1]}';
  }

  /// «Пт, 18 декабря».
  static String full(String iso) {
    final d = parse(iso);
    return d == null ? iso : '${weekdays[d.weekday - 1]}, ${words(iso)}';
  }
}

/// Как выглядит день в календаре.
enum DayLook { free, busy, self, deal, picked }

/// Месяцы от [from] до [to]: сетка дней по неделям. Дни вне окна — бледные и не нажимаются.
class DayCalendar extends StatelessWidget {
  const DayCalendar({super.key, required this.from, required this.to, required this.look, this.onTap});

  final DateTime from;
  final DateTime to;
  final DayLook Function(String iso) look;
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    final months = <DateTime>[];
    for (
      var m = DateTime(from.year, from.month);
      !m.isAfter(DateTime(to.year, to.month));
      m = DateTime(m.year, m.month + 1)
    ) {
      months.add(m);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final m in months) _month(m)]);
  }

  Widget _month(DateTime m) {
    final first = DateTime(m.year, m.month);
    final days = DateTime(m.year, m.month + 1, 0).day;
    final lead = first.weekday - 1;
    final lo = DateTime(from.year, from.month, from.day);
    final hi = DateTime(to.year, to.month, to.day);
    final todayIso = Days.iso(lo);
    final cells = <Widget>[
      for (final w in Days.weekdays)
        Center(
          child: Text(w, style: BrandText.body(size: 12.5, weight: 600, color: Brand.ink3)),
        ),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++) _day(DateTime(m.year, m.month, d), lo, hi, todayIso),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('${Days.monthsNom[m.month - 1]} ${m.year}', style: BrandText.display(size: 17, weight: 800)),
          ),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: cells,
          ),
        ],
      ),
    );
  }

  Widget _day(DateTime d, DateTime lo, DateTime hi, String todayIso) {
    final iso = Days.iso(d);
    final on = !d.isBefore(lo) && !d.isAfter(hi);
    if (!on) {
      return Center(
        child: Text('${d.day}', style: BrandText.body(size: 15, color: Brand.line)),
      );
    }
    final l = look(iso);
    final (Color bg, Color fg, bool strike) = switch (l) {
      DayLook.free => (Brand.studio, Brand.ink, false),
      DayLook.busy => (Brand.sheet, Brand.ink3, true),
      DayLook.self => (Brand.ink, Colors.white, false),
      DayLook.deal => (Ui.redSoft, Brand.red, false),
      DayLook.picked => (Brand.red, Colors.white, false),
    };
    final today = iso == todayIso;
    return Semantics(
      button: onTap != null,
      selected: l == DayLook.picked || l == DayLook.self,
      label: '${Days.full(iso)}${today ? ', сегодня' : ''}${l == DayLook.busy ? ', занят' : ''}',
      excludeSemantics: true,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap == null ? null : () => onTap!(iso),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: today && l == DayLook.free ? Border.all(color: Brand.ink, width: 1.3) : null,
            ),
            alignment: Alignment.center,
            child: Text(
              '${d.day}',
              style: BrandText.body(
                size: 15,
                weight: l == DayLook.free ? 500 : 700,
                color: fg,
              ).copyWith(decoration: strike ? TextDecoration.lineThrough : null, decorationColor: Brand.ink3),
            ),
          ),
        ),
      ),
    );
  }
}

/// Шторка «Выберите день съёмки»: занятые дни автора зачёркнуты и не выбираются.
Future<String?> pickShootDay(
  BuildContext context, {
  AuthorDays? days,
  String? initial,
  String title = 'Дата съёмки',
  String action = 'Предложить',
  String? hint,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Brand.studio,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _PickSheet(days: days, initial: initial, title: title, action: action, hint: hint),
  );
}

class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.days, required this.initial, required this.title, required this.action, this.hint});
  final AuthorDays? days;
  final String? hint;
  final String? initial;
  final String title;
  final String action;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  late String? _day = widget.initial;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final from = widget.days?.from ?? DateTime(today.year, today.month, today.day);
    final to = widget.days?.to ?? from.add(const Duration(days: 60));
    final busy = widget.days?.busy ?? const <String>{};
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Ui.pad, 0, Ui.pad, 6),
              child: Text(widget.title, style: BrandText.display(size: 22, weight: 900)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Ui.pad, 0, Ui.pad, 12),
              child: Text(
                widget.hint ??
                    (busy.isEmpty ? 'Выберите день — он будет в начале сообщения.' : 'Зачёркнутые дни автор занят.'),
                style: BrandText.body(size: 14.5),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
                child: DayCalendar(
                  from: from,
                  to: to,
                  look: (iso) => iso == _day
                      ? DayLook.picked
                      : busy.contains(iso)
                      ? DayLook.busy
                      : DayLook.free,
                  onTap: (iso) {
                    if (busy.contains(iso)) {
                      toast(context, 'В этот день автор занят. Выберите свободный день.');
                      return;
                    }
                    setState(() => _day = iso);
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, Ui.pad),
              child: Btn(
                _day == null ? widget.action : '${widget.action}: ${Days.full(_day!)}',
                onPressed: _day == null ? null : () => Navigator.pop(context, _day),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
