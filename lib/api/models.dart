/// Данные сайта NAMO, которые показывают нативные экраны.
library;

/// Карточка автора в каталоге, ленте и «Похожих авторах».
class AuthorCard {
  AuthorCard({
    required this.id,
    required this.name,
    required this.line,
    required this.extra,
    required this.terms,
    required this.photo,
    required this.badges,
    this.hasVideo = false,
  });

  final String id;
  final String name;

  /// «Модель, Худжанд».
  final String line;

  /// Дополнительные строки: «рост 176 см».
  final List<String> extra;

  /// «Оплата или бартер».
  final String terms;

  /// Квадратная обложка карточки `(/img/<id>/0.jpg?…&w=560&sq=1).`
  final String photo;
  final List<String> badges;
  final bool hasVideo;

  bool get isTop => badges.any((b) => b.toUpperCase() == 'ТОП');
  bool get isVerified => badges.any((b) => b.toLowerCase().startsWith('провер'));

  String get kindWord => line.split(',').first.trim();
  String get city => line.contains(',') ? line.split(',').skip(1).join(',').trim() : '';

  /// Квадрат 480 px для сетки: карточка на телефоне ~170 dp, 560 px — лишние 25% трафика.
  String get gridPhoto => _withWidth(photo, 480, square: true);

  /// Обложка без квадратной обрезки, крупнее — для ленты на весь экран.
  String get tallPhoto => _withWidth(photo, 1000);

  /// Размер фото на сайте: 200, 480, 560, 1000 или 1200 (site/app.py WIDTHS).
  static String _withWidth(String src, int w, {bool square = false}) {
    if (src.isEmpty) return src;
    final u = Uri.parse(src);
    final q = Map<String, String>.from(u.queryParameters)..['w'] = '$w';
    if (square) {
      q['sq'] = '1';
    } else {
      q.remove('sq');
    }
    return u.replace(queryParameters: q).toString();
  }


  /// «18 лет, рост 161. Оплата или бартер».
  String get summary {
    final parts = [...extra.map(_lowerFirst)];
    final head = parts.join(', ');
    if (head.isEmpty) return terms;
    if (terms.isEmpty) return _upperFirst(head);
    return '${_upperFirst(head)}. $terms';
  }

  static String _lowerFirst(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);
  static String _upperFirst(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class CatalogPage {
  CatalogPage(this.items, this.total, this.hasMore);
  final List<AuthorCard> items;
  final int total;
  final bool hasMore;
}

/// Фото или видео в галерее анкеты.
class MediaItem {
  MediaItem({required this.image, this.full, this.video});
  final String image;
  final String? full;
  final String? video;
  bool get isVideo => video != null;
}

/// Строка «Параметры» анкеты: подпись и значение.
class SpecItem {
  SpecItem(this.label, this.value);
  final String label;
  final String value;
}

/// Блок под анкетой: «Портфолио», «Instagram», «Отзывы брендов»…
class FactBlock {
  FactBlock(this.title, {this.rows = const [], this.text = ''});
  final String title;
  final List<SpecItem> rows;
  final String text;
}

class TrustItem {
  TrustItem(this.title, this.text);
  final String title;
  final String text;
}

/// «Связаться»: куда идти и сколько стоит разговор.
class ContactAction {
  ContactAction({
    required this.href,
    this.payUrl,
    this.payToken,
    this.payTitle = 'Оплата',
    this.payDone = '',
    this.amount = 0,
    this.label = 'Связаться',
    this.note = '',
    this.cost = '',
    this.title = '',
    this.form = const {},
  });

  /// Сколько стоит новый разговор, словами сайта: «1 контакт: подписка от 90 сомони в месяц или 15 сомони за контакт».
  final String cost;

  /// Заголовок блока с сайта: «🎁 Подарок новой анкете: ТОП за полцены до …», «Анкета в ТОПе до …».
  final String title;

  /// Скрытые поля формы оплаты (например, sub — какая анкета идёт в ТОП).
  final Map<String, String> form;

  final String href;
  final String? payUrl;

  /// Готовый ключ оплаты (`data-pay-token`), когда счёт уже создан (например, размещение анкеты).
  final String? payToken;
  final String payTitle;
  final String payDone;
  final int amount;
  final String label;
  final String note;
}

class AuthorProfile {
  AuthorProfile({
    required this.id,
    required this.name,
    required this.sub,
    required this.badges,
    required this.media,
    required this.spec,
    required this.about,
    required this.trust,
    required this.facts,
    required this.similar,
    required this.contact,
    required this.reportUrl,
    required this.note,
    required this.kindUrl,
  });

  final String id;
  final String name;

  /// «Модель, Турсунзаде».
  final String sub;
  final List<String> badges;
  final List<MediaItem> media;
  final List<SpecItem> spec;
  final String about;
  final List<TrustItem> trust;
  final List<FactBlock> facts;
  final List<AuthorCard> similar;
  final ContactAction? contact;
  final String? reportUrl;

  /// «Анкету посмотрели 31 раз.»
  final String note;
  final String kindUrl;

  bool get isVerified => badges.any((b) => b.toLowerCase().startsWith('провер'));

  String? specValue(String label) {
    for (final s in spec) {
      if (s.label.toLowerCase() == label.toLowerCase()) return s.value;
    }
    return null;
  }

  /// Главные цифры для модели: возраст, рост, вес, одежда, обувь.
  late final ModelParams _params = ModelParams.parse(specValue('Параметры') ?? '');

  List<SpecItem> get keyStats {
    final age = specValue('Возраст');
    final years = age == null ? _params.age : (RegExp(r'\d+').firstMatch(age)?.group(0) ?? age);
    return [
      if (years.isNotEmpty) SpecItem('Возраст', years),
      if (_params.height.isNotEmpty) SpecItem('Рост', _params.height),
      if (_params.weight.isNotEmpty) SpecItem('Вес', _params.weight),
      if (_params.clothes.isNotEmpty) SpecItem('Одежда', _params.clothes),
      if (_params.shoes.isNotEmpty) SpecItem('Обувь', _params.shoes),
    ];
  }

  /// Остальные параметры (без «Условий»; «Параметры» — если в цифры разобрано не всё).
  List<SpecItem> get otherSpec => spec
      .where((s) => s.label != 'Условия' && s.label != 'Возраст' && !(s.label == 'Параметры' && _params.complete))
      .toList();
}

/// Строка «Параметры» анкеты: люди пишут её как угодно — «Рост 161, размер одежды S-M», «1.77 размер L», «170 рост 52вес».
class ModelParams {
  const ModelParams({
    this.age = '',
    this.height = '',
    this.weight = '',
    this.clothes = '',
    this.shoes = '',
    this.complete = false,
  });

  final String age;
  final String height;
  final String weight;
  final String clothes;
  final String shoes;

  /// Всё, что написано, попало в цифры: исходную строку можно не показывать.
  final bool complete;

  static RegExp _re(String s) => RegExp(s, caseSensitive: false);

  static const _meters = r'(1[.,]\d{2}|2[.,][01]\d|\d{3})(?!\d)';
  static const _size = r'(?:[2-5]\s?[xх][lл]|[xх]{0,3}[lл]|[xх]{0,3}s|[mм]|[3-6]\d)(?![a-zа-яё0-9])';

  static final _age = [_re(r'(?<!\d)(\d{2})\s*(?:год|года|лет)(?![а-яё])'), _re(r'возраст\D{0,3}(\d{2})(?!\d)')];
  static final _height = [
    _re('рост\\D{0,4}$_meters'),
    _re(r'(?<![\d.,])(1[.,]\d{2}|\d{3})\s*(?:см\s*)?рост'),
    _re(r'(?<![\d.,])(1[.,][4-9]\d|1[4-9]\d|20\d)(?!\d)'),
  ];
  static final _weight = [
    _re(r'вес\D{0,3}(\d{2,3})(?!\d)'),
    _re(r'(?<!\d)(\d{2,3})\s*(?:кг\s*)?вес'),
    _re(r'(?<!\d)(\d{2,3})\s*кг'),
  ];
  static final _clothes = _re('(?:одежд[а-яё]*|размер)[\\s:"«\\-–]{0,4}($_size(?:\\s*[-–/,.и ]\\s*$_size)?)');
  static final _shoes = _re(r'обув[а-яё]*(?:ъ)?[\s:\-–]{0,3}(\d{2}(?:[.,]5(?!\d))?(?:\s*[-–/, ]\s*\d{2}(?:[.,]5(?!\d))?(?!\d))?)');

  static ModelParams parse(String raw) {
    if (raw.trim().isEmpty) return const ModelParams();
    var rest = raw;

    /// Первое подходящее число; найденное вычёркиваем из остатка.
    String take(List<RegExp> forms, bool Function(int) ok) {
      for (final re in forms) {
        for (final m in re.allMatches(rest)) {
          final v = m.group(1)!;
          final n = RegExp(r'[.,]').hasMatch(v) ? (double.parse(v.replaceAll(',', '.')) * 100).round() : int.parse(v);
          if (!ok(n)) continue;
          rest = rest.replaceRange(m.start, m.end, ' ; ');
          return '$n';
        }
      }
      return '';
    }

    String takeText(RegExp re) {
      final m = re.firstMatch(rest);
      if (m == null) return '';
      rest = rest.replaceRange(m.start, m.end, ' ; ');
      return m.group(1)!.trim();
    }

    // Обувь и одежда раньше роста: их числа не спутаем с остальными.
    final shoes = takeText(_shoes).replaceAll(RegExp(r'\s*[-–/ ]\s*|,\s+|,(?=\d{2})'), '–');
    final clothes = takeText(_clothes)
        .toUpperCase()
        .replaceAll('М', 'M')
        .replaceAll('Х', 'X')
        .replaceAll('Л', 'L')
        .replaceAll(RegExp(r'\s*[-–/,.И]\s*|(?<=[A-Z0-9])\s+(?=[A-Z0-9])'), '–');
    final age = take(_age, (n) => n >= 14 && n <= 80);
    final weight = take(_weight, (n) => n >= 35 && n <= 180);
    final height = take(_height, (n) => n >= 140 && n <= 215);

    final left = rest.replaceAll(_re(r'размер[а-яё]*|одежд[а-яё]*|обув[а-яё]*|рост|вес|возраст|см|кг|год[а-я]*|лет|(?<![а-яё])и(?![а-яё])'), '');
    return ModelParams(
      age: age,
      height: height,
      weight: weight,
      clothes: clothes,
      shoes: shoes,
      complete: !RegExp(r'[0-9A-Za-zА-Яа-яЁё]').hasMatch(left),
    );
  }
}

/// Объявление бренда (/requests).
class BrandRequest {
  BrandRequest({
    required this.id,
    required this.brand,
    required this.logo,
    required this.initials,
    required this.who,
    required this.task,
    required this.facts,
    required this.badges,
    required this.replyUrl,
    required this.meta,
    this.isUrgent = false,
  });

  final String id;
  final String brand;
  final String? logo;
  final String initials;

  /// «Модели, девушки».
  final String who;
  final String task;
  final List<SpecItem> facts;
  final List<String> badges;
  final String replyUrl;

  /// «1 отзыв».
  final String meta;

  /// Срочное объявление бренда (`<span class="badge badge-red">Срочно</span>`).
  final bool isUrgent;

  String get detailsUrl => '/b/$id';
}

/// Отклик автора на объявление (кабинет автора, «Мои отклики»).
class MyReply {
  MyReply({
    required this.title,
    required this.what,
    required this.status,
    required this.code,
    required this.date,
    required this.href,
  });
  final String title;
  final String what;
  final String status;
  final String code;
  final String date;
  final String href;
}

/// Строка списка чатов.
class ChatRow {
  ChatRow({
    required this.id,
    required this.name,
    required this.role,
    required this.last,
    required this.when,
    required this.unread,
    this.photo,
  });

  final int id;
  final String name;

  /// «автор» / «бренд», с пометкой «разговор завершён».
  final String role;
  final String last;
  final String when;
  final int unread;
  final String? photo;
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.who,
    required this.text,
    required this.hm,
    required this.day,
    required this.dayName,
    this.label = '',
    this.photo = '',
    this.video = '',
    this.audio = '',
    this.file = '',
    this.lost = false,
    this.masked = 0,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: (j['id'] as num?)?.toInt() ?? 0,
    who: '${j['who'] ?? 'peer'}',
    text: '${j['text'] ?? ''}',
    hm: '${j['hm'] ?? ''}',
    day: '${j['day'] ?? ''}',
    dayName: '${j['day_name'] ?? ''}',
    label: '${j['label'] ?? ''}',
    photo: '${j['photo'] ?? ''}',
    video: '${j['video'] ?? ''}',
    audio: '${j['audio'] ?? ''}',
    file: '${j['file'] ?? ''}',
    lost: j['lost'] == true,
    masked: (j['masked'] as num?)?.toInt() ?? 0,
  );

  final int id;

  /// me | peer | namo | system
  final String who;
  final String text;
  final String hm;
  final String day;
  final String dayName;
  final String label;
  final String photo;
  final String video;
  final String audio;
  final String file;
  final bool lost;
  final int masked;

  bool get mine => who == 'me';
  bool get service => who == 'namo' || who == 'system';
  String? get attachment {
    for (final s in [photo, video, audio, file]) {
      if (s.isNotEmpty) return s;
    }
    return null;
  }
}

class ChatFeed {
  ChatFeed({
    required this.messages,
    required this.status,
    required this.read,
    required this.deal,
    this.dealDay,
    required this.needPay,
    required this.peerTyping,
  });

  final List<ChatMessage> messages;
  final String status;
  final int read;

  /// none | sent | ask | agreed | review | rated | closed
  final String deal;

  /// День предложения или съёмки (ГГГГ-ММ-ДД), если он есть.
  final String? dealDay;
  final bool needPay;
  final bool peerTyping;
}

/// Шапка открытого чата (со страницы `/me/chats/<id>).`
class ChatHead {
  ChatHead({required this.name, required this.role, this.photo, this.profileUrl, this.dealDay = ''});
  final String name;
  final String role;
  final String? photo;
  final String? profileUrl;
  final String dealDay;
}

/// Пункт меню кабинета: подпись, подсказка и адрес.
class CabinetLink {
  CabinetLink(this.title, this.href, {this.hint = '', this.actionLabel = ''});
  final String title;
  final String href;
  final String hint;
  final String actionLabel;
}

/// Блок «ТОП в каталоге» (места 1–5 и 6–10, остаток мест и кнопки оплаты).
class TopOffer {
  const TopOffer({
    required this.title,
    this.notes = const [],
    this.actions = const [],
  });

  final String title;
  final List<String> notes;
  final List<ContactAction> actions;
}

class Kpi {
  Kpi(this.label, this.value, {this.hint = ''});
  final String label;
  final String value;
  final String hint;
}

/// Кабинет вошедшего пользователя.
class Me {
  Me({
    required this.role,
    required this.name,
    required this.status,
    required this.statusCode,
    required this.photo,
    required this.profileUrl,
    required this.kpis,
    required this.tips,
    required this.replies,
    required this.payTop,
    this.topOffer,
    this.payProfile,
    this.contactsLeft,
    required this.hasProfile,
    this.tipsNote = '',
    this.createHint = '',
    this.botTwin = false,
    this.phoneAsk = '',
  });

  /// creator | brand | none (роль ещё не выбрана)
  final String role;
  final String name;
  final String status;
  final String statusCode;
  final String? photo;

  /// `/p/<id>` — своя анкета, если есть.
  final String? profileUrl;
  final List<Kpi> kpis;
  final List<CabinetLink> tips;
  final List<MyReply> replies;

  /// Первая кнопка «Поднять в ТОП» (обратная совместимость).
  final ContactAction? payTop;

  /// Полный блок ТОП со всеми группами мест (1–5, 6–10) и числом свободных мест.
  final TopOffer? topOffer;

  /// Баннер «Анкета одобрена: осталось выбрать срок» / «Продлить» со страницы `/me/creator`.
  final CabinetLink? payProfile;

  /// Сколько контактов осталось у бренда (если отображается на `/me/brand`).
  final int? contactsLeft;
  final bool hasProfile;

  /// Почему анкету сейчас нельзя изменить («Анкета на проверке…») — вместо советов, что добавить.
  final String tipsNote;

  /// Текст под «Создайте анкету»: сайт сам ставит туда цену размещения.
  final String createHint;

  /// В боте есть анкета с номером этого аккаунта, а Telegram не подключён: предлагаем сделать один аккаунт.
  final bool botTwin;

  /// «Подтвердите номер»: что написал сайт. Пусто — подтверждать нечего.
  final String phoneAsk;

  bool get isBrand => role == 'brand';
  bool get isCreator => role == 'creator';
}

/// Значения фильтров каталога (как в форме /catalog).
class CatalogFilter {
  const CatalogFilter({
    this.kind = '',
    this.q = '',
    this.city = '',
    this.gender = '',
    this.fmt = '',
    this.budget = '',
    this.sort = '',
    this.hMin = '',
    this.hMax = '',
    this.ageMin = '',
    this.ageMax = '',
    this.verified = false,
    this.answers = false,
    this.price = false,
    this.top = false,
    this.free = '',
  });

  final String kind;
  final String q;
  final String city;
  final String gender;
  final String fmt;
  final String budget;
  final String sort;
  final String hMin;
  final String hMax;
  final String ageMin;
  final String ageMax;
  final bool verified;
  final bool answers;
  final bool price;
  final bool top;

  /// «Свободны в день»: ГГГГ-ММ-ДД, без занятых в этот день.
  final String free;

  CatalogFilter copyWith({
    String? kind,
    String? q,
    String? city,
    String? gender,
    String? fmt,
    String? budget,
    String? sort,
    String? hMin,
    String? hMax,
    String? ageMin,
    String? ageMax,
    bool? verified,
    bool? answers,
    bool? price,
    bool? top,
    String? free,
  }) => CatalogFilter(
    kind: kind ?? this.kind,
    q: q ?? this.q,
    city: city ?? this.city,
    gender: gender ?? this.gender,
    fmt: fmt ?? this.fmt,
    budget: budget ?? this.budget,
    sort: sort ?? this.sort,
    hMin: hMin ?? this.hMin,
    hMax: hMax ?? this.hMax,
    ageMin: ageMin ?? this.ageMin,
    ageMax: ageMax ?? this.ageMax,
    verified: verified ?? this.verified,
    answers: answers ?? this.answers,
    price: price ?? this.price,
    top: top ?? this.top,
    free: free ?? this.free,
  );

  Map<String, String> toQuery() => {
    if (kind.isNotEmpty) 'kind': kind,
    if (q.trim().isNotEmpty) 'q': q.trim(),
    if (city.isNotEmpty) 'city': city,
    if (gender.isNotEmpty) 'g': gender,
    if (fmt.isNotEmpty) 'fmt': fmt,
    if (budget.isNotEmpty) 'budget': budget,
    if (sort.isNotEmpty) 'sort': sort,
    if (hMin.isNotEmpty) 'h_min': hMin,
    if (hMax.isNotEmpty) 'h_max': hMax,
    if (ageMin.isNotEmpty) 'age_min': ageMin,
    if (ageMax.isNotEmpty) 'age_max': ageMax,
    if (verified) 'verified': '1',
    if (answers) 'answers': '1',
    if (price) 'price': '1',
    if (top) 'top': '1',
    if (free.isNotEmpty) 'free': free,
  };

  int get extraCount =>
      [gender, budget, hMin, hMax, ageMin, ageMax, free].where((s) => s.isNotEmpty).length +
      [verified, answers, price, top].where((b) => b).length;
}

/// Варианты фильтров со страницы каталога: категории, города, сортировки.
class CatalogOptions {
  CatalogOptions({required this.kinds, required this.cities, required this.sorts, required this.budgets});
  final List<SpecItem> kinds; // label → value (kind)
  final List<String> cities;
  final List<SpecItem> sorts; // label → value
  final List<SpecItem> budgets;

  static final fallback = CatalogOptions(
    kinds: [
      SpecItem('Все', ''),
      SpecItem('Модели', 'model'),
      SpecItem('Блогеры', 'blogger'),
      SpecItem('SMM-специалисты', 'smm'),
      SpecItem('Ведущие, фотографы, визажисты, дизайнеры', 'pro'),
    ],
    cities: const ['Душанбе', 'Худжанд', 'Турсунзаде'],
    sorts: [SpecItem('По рейтингу NAMO', 'rating'), SpecItem('Новые', 'new'), SpecItem('Популярные', 'popular')],
    budgets: const [],
  );
}

/// Событие из «Уведомлений» кабинета: текст, дата, время, куда ведёт и новое ли оно.
class NotificationItem {
  const NotificationItem({
    required this.text,
    required this.date,
    this.time = '',
    required this.href,
    required this.isNew,
  });
  final String text;

  /// «15.12.2026», как на сайте.
  final String date;

  /// «14:32», если сайт отдаёт время в тексте `<time>` или в атрибутах `datetime`/`title`.
  final String time;
  final String href;
  final bool isNew;
}

/// Сделка в чате: код и день (ГГГГ-ММ-ДД) — ответ на «Предложить дату» и «Договорились».
class DealState {
  const DealState(this.code, this.day);
  final String code;
  final String? day;

  /// Лента отдаёт {code, day}; прежний сайт — просто строку.
  static DealState from(Object? raw) {
    if (raw is Map) {
      final d = raw['day'];
      return DealState('${raw['code'] ?? 'none'}', d is String && d.isNotEmpty ? d : null);
    }
    return DealState(raw is String && raw.isNotEmpty ? raw : 'none', null);
  }
}

/// Календарь автора для бренда: какие дни заняты (без причины), off — сейчас не берёт заказы.
class AuthorDays {
  const AuthorDays({required this.from, required this.to, required this.busy, this.off = false});
  final DateTime from;
  final DateTime to;
  final Set<String> busy;
  final bool off;
}

/// Свой календарь автора: дни, отмеченные самим (self), и дни съёмок из чата (deal — их не снять).
class MyCalendar {
  const MyCalendar({required this.from, required this.to, required this.self, required this.deal});
  final DateTime from;
  final DateTime to;
  final Set<String> self;
  final Set<String> deal;
}

/// Рекламный баннер над каталогом (/api/promos). id == null — заглушка приложения.
class Promo {
  const Promo({this.id, required this.title, this.text = '', this.image, required this.href});
  final int? id;
  final String title;
  final String text;
  final String? image;
  final String href;

  static Promo? fromJson(Map<String, dynamic> j) {
    final id = (j['id'] as num?)?.toInt();
    final title = '${j['title'] ?? ''}'.trim();
    final href = '${j['href'] ?? ''}'.trim();
    if (id == null || title.isEmpty || href.isEmpty) return null;
    final img = j['image'];
    return Promo(id: id, title: title, text: '${j['text'] ?? ''}'.trim(), image: img is String && img.isNotEmpty ? img : null, href: href);
  }
}

/// Автор в шапке таблицы сравнения (`/compare`).
class CompareAuthor {
  const CompareAuthor({
    required this.id,
    required this.name,
    required this.initials,
    required this.photo,
    required this.href,
    this.contact,
  });

  final String id;
  final String name;
  final String initials;
  final String photo;
  final String href;
  final ContactAction? contact;

  CompareAuthor copyWith({ContactAction? contact}) => CompareAuthor(
        id: id,
        name: name,
        initials: initials,
        photo: photo,
        href: href,
        contact: contact ?? this.contact,
      );
}

/// Строка проверки в ячейке «Что проверено» сравнения.
class CompareCheck {
  const CompareCheck({required this.text, required this.ok});
  final String text;
  final bool ok;
}

/// Одна ячейка сравнения: текст, список «ключ — значение» (цены/соцсети) или галочки проверок.
class CompareCell {
  const CompareCell({
    this.text = '',
    this.pairs = const [],
    this.checks = const [],
    this.bestLabel = '',
  });

  final String text;
  final List<SpecItem> pairs;
  final List<CompareCheck> checks;
  final String bestLabel;

  bool get isEmpty =>
      (text.isEmpty || text == '—' || text == '-') && pairs.isEmpty && checks.isEmpty;
}

/// Строка параметра в сравнении авторов.
class CompareRow {
  const CompareRow({required this.label, required this.cells});
  final String label;
  final List<CompareCell> cells;
}

/// Результат разбора `/compare?ids=...`.
class CompareData {
  const CompareData({
    required this.ids,
    required this.authors,
    required this.rows,
  });

  final String ids;
  final List<CompareAuthor> authors;
  final List<CompareRow> rows;
}
