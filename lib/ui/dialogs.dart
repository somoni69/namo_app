import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'kit.dart';

/// Кнопка в окне: подпись, что вернуть и как выглядит.
class DialogAction<T> {
  const DialogAction(this.label, this.value, {this.kind = BtnKind.red});
  final String label;
  final T value;
  final BtnKind kind;
}

/// Шторка NAMO снизу: ручка, значок в круге, заголовок, текст и кнопки во всю ширину столбиком
/// (главная сверху, «Отмена» под ней). Смахивается вниз и закрывается нажатием мимо.
Future<T?> showNamoDialog<T>(
  BuildContext context, {
  required String title,
  String text = '',
  IconData? icon,
  Color iconColor = Brand.ink,
  Color iconBg = Brand.sheet,
  Widget? content,
  required List<DialogAction<T>> actions,
  bool dismissible = true,
}) {
  HapticFeedback.lightImpact();
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8C000000),
    elevation: 0,
    builder: (ctx) => _NamoDialog<T>(
      title: title,
      text: text,
      icon: icon,
      iconColor: iconColor,
      iconBg: iconBg,
      content: content,
      actions: actions,
    ),
  );
}

/// Да/нет в шторке: главное действие сверху, «Отмена» в рамке под ним. Опасное действие — красным.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String text = '',
  required String ok,
  String cancel = 'Отмена',
  IconData? icon,
  bool danger = false,
}) async {
  final r = await showNamoDialog<bool>(
    context,
    title: title,
    text: text,
    icon: icon,
    iconColor: danger ? Brand.red : Brand.ink,
    iconBg: danger ? Ui.redSoft : Brand.sheet,
    actions: [
      DialogAction(cancel, false, kind: BtnKind.outline),
      DialogAction(ok, true, kind: danger ? BtnKind.red : BtnKind.dark),
    ],
  );
  return r == true;
}

class _NamoDialog<T> extends StatelessWidget {
  const _NamoDialog({
    required this.title,
    required this.text,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.content,
    required this.actions,
  });

  final String title;
  final String text;
  final IconData? icon;
  final Color iconColor;
  final Color iconBg;
  final Widget? content;
  final List<DialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // Главная кнопка сверху, «Отмена» (первая в списке) — последней.
    final ordered = [...actions.skip(1), if (actions.isNotEmpty) actions.first];
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Brand.studio,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(color: Brand.line, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
                const SizedBox(height: 22),
                if (icon != null) ...[
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
                      child: Icon(icon, color: iconColor, size: 30),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: BrandText.display(size: 22, weight: 800).copyWith(height: 1.2),
                ),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: BrandText.body(size: 15.5, color: Brand.ink2).copyWith(height: 1.4),
                  ),
                ],
                if (content != null) ...[const SizedBox(height: 18), content!],
                const SizedBox(height: 24),
                for (var i = 0; i < ordered.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  Btn(
                    ordered[i].label,
                    kind: ordered[i].kind,
                    height: 54,
                    onPressed: () => Navigator.of(context).pop(ordered[i].value),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
