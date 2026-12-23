import 'package:html/dom.dart';

import 'models.dart';

/// Форма анкеты автора с сайта (`/add/<вид>?edit=<id>`, шаблон add.html).
///
/// Поля читаются со страницы как есть, поэтому новые вопросы сайта появятся
/// в приложении сами (в разделе «Ещё»). Отправляется всё, что было в форме,
/// так же, как это сделал бы браузер.
enum FieldKind { text, textarea, select, radio, checkbox, tel }

class FormOption {
  const FormOption(this.label, this.value);
  final String label;
  final String value;
}

class FormFieldDef {
  FormFieldDef({
    required this.name,
    required this.kind,
    required this.label,
    this.hint = '',
    this.options = const [],
    this.custom = false,
    this.value = '',
    this.other = '',
    this.error = '',
    this.maxLength = 0,
    this.numeric = false,
    this.required = false,
    this.checkedValue = '1',
    this.group = '',
  });

  final String name;
  final FieldKind kind;
  final String label;
  final String hint;
  final List<FormOption> options;

  /// У выбора есть «Другой вариант»: своё значение уходит в `<name>_other`.
  final bool custom;
  String value;
  String other;
  String error;
  final int maxLength;
  final bool numeric;
  final bool required;

  /// Значение отмеченного флажка (`agree=1`, `phone_share=yes`).
  final String checkedValue;

  /// Заголовок шага или раздела «Дополнительно», к которому поле относится на сайте.
  final String group;

  static const otherValue = '__other';

  bool get checked => value == checkedValue;
  set checked(bool v) => value = v ? checkedValue : '';

  /// Что показать в строке: подпись выбранного варианта или сам текст.
  String get display {
    switch (kind) {
      case FieldKind.select || FieldKind.radio:
        if (value == otherValue) return other;
        for (final o in options) {
          if (o.value == value) return o.label;
        }
        return value;
      case FieldKind.checkbox:
        return checked ? 'Да' : 'Нет';
      default:
        return value.trim();
    }
  }

  bool get isEmpty => display.trim().isEmpty;

  List<MapEntry<String, String>> get entries {
    switch (kind) {
      case FieldKind.checkbox:
        return checked ? [MapEntry(name, checkedValue)] : const [];
      case FieldKind.radio:
        return value.isEmpty ? const [] : [MapEntry(name, value)];
      case FieldKind.select:
        return [MapEntry(name, value), if (custom) MapEntry('${name}_other', value == otherValue ? other : '')];
      default:
        return [MapEntry(name, value)];
    }
  }
}

class SiteForm {
  SiteForm({
    required this.action,
    required this.title,
    required this.hidden,
    required this.fields,
    required this.staged,
    required this.stage,
    required this.notice,
    required this.summary,
    required this.mediaError,
    required this.mediaNote,
    required this.groupErrors,
    this.maxMedia = 10,
  });

  /// Сколько файлов можно в анкете (data-max у поля фото).
  final int maxMedia;

  /// Куда отправлять: `/add/model`.
  final String action;

  /// «Изменить: Модель».
  final String title;
  final Map<String, String> hidden;
  final Map<String, FormFieldDef> fields;

  /// Фото, уже загруженные к этой форме (после ошибки они не пропадают).
  final List<String> staged;
  final String stage;

  /// Просьба модератора исправить анкету или пояснение к правке.
  final String notice;

  /// «Исправьте отмеченные поля: 2».
  final String summary;
  final String mediaError;

  /// «Сейчас в анкете файлов: 4. Новые файлы заменят все старые…»
  final String mediaNote;

  /// Ошибки групп: `_social` — «Укажите хотя бы одну соцсеть».
  final Map<String, String> groupErrors;

  String get kindWord => title.replaceFirst(RegExp(r'^Изменить:\s*'), '');

  FormFieldDef? operator [](String name) => fields[name];

  String get allErrors => [
        summary,
        mediaError,
        ...groupErrors.values,
        for (final f in fields.values)
          if (f.error.isNotEmpty) '${f.label}: ${f.error}',
      ].where((s) => s.isNotEmpty).join('\n');

  /// Всё, что уйдёт на сайт: скрытые поля, ответы, загруженные фото.
  List<MapEntry<String, String>> body(List<String> stagedNow) => [
        for (final e in hidden.entries) e,
        for (final f in fields.values) ...f.entries,
        for (final n in stagedNow) MapEntry('staged', n),
      ];

  static String _t(Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// null — на странице нет формы анкеты (анкета на проверке, автору нет 18…).
  static SiteForm? parse(Document d) {
    final form = d.querySelector('form[data-add-form]');
    if (form == null) return null;
    final hidden = <String, String>{};
    final staged = <String>[];
    for (final i in form.querySelectorAll('input[type=hidden]')) {
      final n = i.attributes['name'] ?? '';
      if (n.isEmpty) continue;
      if (n == 'staged') {
        staged.add(i.attributes['value'] ?? '');
      } else if (i.parent?.attributes.containsKey('data-staged-box') != true) {
        hidden[n] = i.attributes['value'] ?? '';
      }
    }
    hidden['website'] = ''; // поле-ловушка для роботов: пустое

    final fields = <String, FormFieldDef>{};
    for (final box in form.querySelectorAll('.add-field')) {
      final def = _field(box);
      if (def != null && !fields.containsKey(def.name)) fields[def.name] = def;
    }

    final groupErrors = <String, String>{};
    final socialErr = _t(form.querySelector('[data-group=social] [data-group-err]'));
    if (socialErr.isNotEmpty) groupErrors['_social'] = socialErr;

    final mediaInput = form.querySelector('input[type=file][name=media]');
    final media = mediaInput?.parent?.parent;
    final notice = _t(d.querySelector('.form-page .msg-fix'));
    return SiteForm(
      action: form.attributes['action'] ?? '',
      title: _t(d.querySelector('.form-page h1')),
      hidden: hidden,
      fields: fields,
      staged: staged,
      stage: hidden['stage'] ?? '',
      notice: notice,
      summary: _t(form.querySelector('.err-summary:not([data-err-summary])')),
      mediaError: _t(media?.querySelector('p.err')),
      mediaNote: media == null
          ? ''
          : media
              .querySelectorAll('p.hint')
              .map(_t)
              .firstWhere((s) => s.startsWith('Сейчас в анкете'), orElse: () => ''),
      groupErrors: groupErrors,
      maxMedia: int.tryParse(mediaInput?.attributes['data-max'] ?? '') ?? 10,
    );
  }

  static String _group(Element box) {
    Element? e = box.parent;
    while (e != null) {
      if (e.localName == 'details') return _t(e.querySelector('summary b'));
      if (e.classes.contains('wz-step')) return _t(e.querySelector('.wz-q'));
      e = e.parent;
    }
    return '';
  }

  static FormFieldDef? _field(Element box) {
    if (box.querySelector('input[type=file]') != null) return null;
    final group = _group(box);
    final err = _t(box.querySelector('.err'));
    final hint = _t(box.querySelector('p.hint'));
    String labelFor(Element c) {
      final id = c.attributes['id'];
      final l = id == null ? null : box.querySelector('label[for="$id"]');
      return _t(l).isNotEmpty ? _t(l) : (c.attributes['aria-label'] ?? '');
    }

    final select = box.querySelector('select[name]');
    if (select != null) {
      if (select.attributes.containsKey('disabled')) return null; // страну при правке не меняют
      final name = select.attributes['name']!;
      final opts = <FormOption>[];
      var value = '';
      var custom = false;
      for (final o in select.querySelectorAll('option')) {
        final v = o.attributes['value'] ?? '';
        if (o.attributes.containsKey('selected')) value = v;
        if (v == FormFieldDef.otherValue) {
          custom = true;
          continue;
        }
        if (v.isNotEmpty) opts.add(FormOption(_t(o), v));
      }
      final other = box.querySelector('input[name="${name}_other"]')?.attributes['value'] ?? '';
      return FormFieldDef(
        name: name,
        kind: FieldKind.select,
        label: labelFor(select),
        hint: hint,
        options: opts,
        custom: custom,
        value: value,
        other: other,
        error: err,
        required: select.attributes.containsKey('data-req'),
        group: group,
      );
    }

    final radios = box.querySelectorAll('input[type=radio][name]');
    if (radios.isNotEmpty) {
      var value = '';
      final opts = <FormOption>[];
      for (final r in radios) {
        final v = r.attributes['value'] ?? '';
        if (r.attributes.containsKey('checked')) value = v;
        opts.add(FormOption(_t(r.parent?.querySelector('span')), v));
      }
      return FormFieldDef(
        name: radios.first.attributes['name']!,
        kind: FieldKind.radio,
        label: _t(box.querySelector('legend')),
        options: opts,
        value: value,
        error: err,
        required: radios.first.attributes.containsKey('data-req'),
        group: group,
      );
    }

    final cb = box.querySelector('input[type=checkbox][name]');
    if (cb != null) {
      final v = cb.attributes['value'] ?? '1';
      final span = box.querySelector('span:not(.err)');
      return FormFieldDef(
        name: cb.attributes['name']!,
        kind: FieldKind.checkbox,
        label: _t(span),
        checkedValue: v,
        value: cb.attributes.containsKey('checked') ? v : '',
        error: err,
        required: cb.attributes.containsKey('data-req'),
        group: group,
      );
    }

    final ta = box.querySelector('textarea[name]');
    if (ta != null) {
      return FormFieldDef(
        name: ta.attributes['name']!,
        kind: FieldKind.textarea,
        label: labelFor(ta),
        hint: hint,
        value: ta.text,
        error: err,
        maxLength: int.tryParse(ta.attributes['maxlength'] ?? '') ?? 0,
        required: ta.attributes.containsKey('data-req'),
        group: group,
      );
    }

    final input = box.querySelector('input[name]:not([type=hidden]):not([name\$="_other"]):not([type=password])');
    if (input == null) return null;
    final name = input.attributes['name']!;
    if (name == 'website') return null;
    final mode = input.attributes['inputmode'] ?? '';
    return FormFieldDef(
      name: name,
      kind: input.attributes['type'] == 'tel' ? FieldKind.tel : FieldKind.text,
      label: labelFor(input),
      hint: hint.isNotEmpty ? hint : (input.attributes['placeholder'] ?? ''),
      value: input.attributes['value'] ?? '',
      error: err,
      maxLength: int.tryParse(input.attributes['maxlength'] ?? '') ?? 0,
      numeric: mode == 'numeric' || mode == 'decimal',
      required: input.attributes.containsKey('data-req'),
      group: group,
    );
  }
}

/// Кнопка «Удалить» для анкеты, которая ждёт оплаты (`POST /me/creator/profile/drop`).
class ProfileDropAction {
  const ProfileDropAction({
    required this.id,
    this.action = '/me/creator/profile/drop',
    this.label = 'Удалить',
    this.confirm =
        'Удалить анкету? Оплачивать её не придётся. Разместить анкету снова можно будет в любой момент, после новой проверки.',
    this.confirmOk = 'Да, удалить',
  });

  final String id;
  final String action;
  final String label;
  final String confirm;
  final String confirmOk;
}

/// Шапка страницы «Моя анкета» (/me/creator/profile): статус и ссылка на правку.
class MyProfileState {
  MyProfileState({
    required this.status,
    required this.code,
    required this.text,
    required this.editUrl,
    required this.publicUrl,
    required this.createUrl,
    this.notice = '',
    this.pay,
    this.drop,
    this.termActions = const [],
    this.listingText = '',
  });

  final String status;
  final String code;

  /// «Модератор проверит анкету…», комментарий модератора.
  final String text;

  /// `/add/model?edit=12`, или ссылка на бота, если автору нет 18.
  final String? editUrl;
  final String? publicUrl;
  final String? createUrl;

  /// Сообщение сверху страницы (`p.msg[data-toast]`, например «Удаляем анкету: оплачивать её не нужно.»).
  final String notice;

  /// Оплата размещения новой анкеты по готовому токену (прежняя схема).
  final ContactAction? pay;

  /// Кнопки выбора срока анкеты или продления (`form[action="/me/creator/profile/term"]`, 1/3/12 месяцев).
  final List<ContactAction> termActions;

  /// Текст о сроке публикации («В каталоге до … Продлите заранее…»).
  final String listingText;

  /// Удаление неоплаченной анкеты без оплаты.
  final ProfileDropAction? drop;

  static MyProfileState parse(Document d) {
    String t(Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final panel = d.querySelector('section.panel .block');
    final st = panel?.querySelector('.st');
    final code = (st?.classes.firstWhere((c) => c.startsWith('st-'), orElse: () => '') ?? '').replaceFirst('st-', '');
    String? edit;
    String? create;
    // Только сама страница: в меню сайта «Разместить анкету» (/add) есть и у автора с анкетой.
    for (final a in (d.querySelector('.dash-main') ?? d.body)?.querySelectorAll('a[href]') ?? const <Element>[]) {
      final h = a.attributes['href']!;
      if (edit == null && RegExp(r'^/add/[a-z]+\?edit=\d+').hasMatch(h)) edit = h;
      if (create == null && h == '/add') create = h;
      if (edit == null && code == 'private' && h.startsWith('tg:')) edit = h;
    }
    String? pub;
    for (final a in panel?.querySelectorAll('a[href^="/p/"]') ?? const <Element>[]) {
      pub = a.attributes['href'];
    }
    ContactAction? pay;
    final payEl = panel?.querySelector('a[data-pay-token], a[href^="/pay/"]');
    if (payEl != null) {
      final href = payEl.attributes['href'] ?? '';
      final tok = (payEl.attributes['data-pay-token'] ?? '').isNotEmpty
          ? payEl.attributes['data-pay-token']!
          : (RegExp(r'^/pay/([A-Za-z0-9_-]{20,64})').firstMatch(href)?.group(1) ?? '');
      if (tok.isNotEmpty) {
        pay = ContactAction(
          href: payEl.attributes['data-pay-next'] ?? '/me/creator/profile',
          payToken: tok,
          payTitle: payEl.attributes['data-pay-title'] ?? 'Размещение анкеты',
          payDone: payEl.attributes['data-pay-done'] ?? '',
          amount: int.tryParse(payEl.attributes['data-pay-sum'] ?? '') ?? 0,
          label: t(payEl),
        );
      }
    }
    ProfileDropAction? drop;
    final dropForm = panel?.querySelector('form[action="/me/creator/profile/drop"]');
    final dropId = dropForm?.querySelector('input[name="id"]')?.attributes['value'] ?? '';
    if (dropForm != null && dropId.isNotEmpty) {
      final btnLabel = t(dropForm.querySelector('button'));
      drop = ProfileDropAction(
        id: dropId,
        action: dropForm.attributes['action'] ?? '/me/creator/profile/drop',
        label: btnLabel.isEmpty ? 'Удалить' : btnLabel,
        confirm: dropForm.attributes['data-confirm'] ??
            'Удалить анкету? Оплачивать её не придётся. Разместить анкету снова можно будет в любой момент, после новой проверки.',
        confirmOk: dropForm.attributes['data-confirm-ok'] ?? 'Да, удалить',
      );
    }
    final termActions = <ContactAction>[
      for (final f in panel?.querySelectorAll('form[action="/me/creator/profile/term"]') ?? const <Element>[])
        ContactAction(
          href: f.attributes['data-pay-next'] ?? '/me/creator/profile',
          payUrl: f.attributes['data-pay'] ?? f.attributes['action'],
          payTitle: f.attributes['data-pay-title'] ?? 'Размещение анкеты',
          payDone: f.attributes['data-pay-done'] ?? '',
          amount: int.tryParse(f.attributes['data-pay-sum'] ?? '') ?? 0,
          label: t(f.querySelector('button')),
          form: {
            for (final i in f.querySelectorAll('input[type=hidden]'))
              if ((i.attributes['name'] ?? '').isNotEmpty) i.attributes['name']!: i.attributes['value'] ?? '',
          },
        ),
    ];
    final listingText = panel
            ?.querySelectorAll('p')
            .map(t)
            .firstWhere(
              (s) => s.startsWith('В каталоге до') || s.startsWith('Срок анкеты закончился'),
              orElse: () => '',
            ) ??
        '';
    final notice = t(d.querySelector('.dash-main > p.msg') ?? d.querySelector('p.msg[data-toast]'));
    final text = panel?.querySelectorAll('p').where((p) => p.querySelector('.st') == null && !p.classes.contains('meta') && p.querySelector('a.btn') == null).map(t).join('\n') ?? '';
    return MyProfileState(
      status: t(st),
      code: code,
      text: text,
      editUrl: edit,
      publicUrl: pub,
      createUrl: create,
      notice: notice,
      pay: pay,
      drop: drop,
      termActions: termActions,
      listingText: listingText,
    );
  }
}
