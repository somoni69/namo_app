import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_http.dart';
import '../config.dart';
import '../ui/day_calendar.dart';
import '../ui/kit.dart';

/// «Календарь занятости» автора (/me/creator/calendar): нажал на день — занят, ещё раз — свободен.
/// Тот же календарь, что /calendar в боте. День съёмки из чата отсюда не снять — его меняют в чате.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  MyCalendar? _cal;
  String? _error;

  /// Дни, которые сейчас отправляются на сайт: повторное нажатие ждёт ответа.
  final _pending = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await NamoApi.myCalendar();
      if (mounted) setState(() => _cal = c);
    } on NeedLogin {
      if (mounted) setState(() => _error = 'Войдите как автор, чтобы открыть календарь.');
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _toggle(String iso) async {
    final c = _cal;
    if (c == null || _pending.contains(iso)) return;
    if (c.deal.contains(iso)) {
      toast(context, 'В этот день съёмка, о которой вы договорились в чате. Перенесли — поменяйте дату в чате.');
      return;
    }
    final busy = !c.self.contains(iso);
    HapticFeedback.selectionClick();
    // Сразу показываем результат, сайт подтверждает следом.
    setState(() {
      _pending.add(iso);
      _cal = MyCalendar(
        from: c.from,
        to: c.to,
        self: busy ? {...c.self, iso} : ({...c.self}..remove(iso)),
        deal: c.deal,
      );
    });
    try {
      final fresh = await NamoApi.setBusy(iso, busy);
      if (mounted) setState(() => _cal = fresh);
    } on SiteException catch (e) {
      if (mounted) {
        setState(() => _cal = c);
        toast(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _pending.remove(iso));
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
        title: Text('Календарь занятости', style: BrandText.display(size: 22, weight: 800)),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final c = _cal;
    if (c == null) return _error != null ? ErrorView(message: _error!, onRetry: _load) : const Loading();
    final n = c.self.length + c.deal.length;
    return RefreshIndicator(
      color: Brand.red,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Ui.pad, 8, Ui.pad, 36),
        children: [
          Text(
            'Нажмите на день, когда вы заняты: бренды не смогут предложить на него съёмку. Нажмите ещё раз — день снова свободен.',
            style: BrandText.body(size: 16),
          ),
          const SizedBox(height: 16),
          Text(
            n == 0 ? 'Все дни свободны' : 'Занято ${_days(n)}',
            style: BrandText.body(size: 15, weight: 700, color: Brand.ink),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: const [
              _Key(color: Brand.studio, border: true, label: 'Свободен'),
              _Key(color: Brand.ink, label: 'Заняты'),
              _Key(color: Ui.redSoft, label: 'Съёмка из чата'),
            ],
          ),
          const SizedBox(height: 20),
          DayCalendar(
            from: c.from,
            to: c.to,
            look: (iso) => c.deal.contains(iso)
                ? DayLook.deal
                : c.self.contains(iso)
                ? DayLook.self
                : DayLook.free,
            onTap: _toggle,
          ),
          Text(
            'Календарь общий с ботом NAMO: то же видно в боте, команда /calendar. Бренды видят только, что день занят, '
            'без причины. День съёмки отмечается сам, когда вы договорились в чате о дате.',
            style: BrandText.body(size: 13.5, color: Brand.ink3),
          ),
        ],
      ),
    );
  }

  static String _days(int n) {
    final m10 = n % 10, m100 = n % 100;
    final w = m10 == 1 && m100 != 11
        ? 'день'
        : (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14))
        ? 'дня'
        : 'дней';
    return '$n $w';
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.label, this.border = false});
  final Color color;
  final String label;
  final bool border;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(5),
          border: border ? Border.all(color: Brand.line, width: 1.4) : null,
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: BrandText.body(size: 14, color: Brand.ink2)),
    ],
  );
}
