import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/namo_api.dart';
import '../api/site_form.dart';
import '../api/site_http.dart' show SiteException;
import '../config.dart';
import '../nav.dart';
import '../page/site_page.dart';
import '../pay/pay_flow.dart';
import '../ui/kit.dart';
import 'author_screen.dart';
import '../ui/dialogs.dart';

/// «Моя анкета»: автор правит анкету с телефона.
///
/// Работает поверх формы сайта `/add/<вид>?edit=<id>`: те же поля, те же
/// проверки. После «Сохранить» новая версия уходит модератору, а в каталоге
/// до одобрения остаётся прежняя — как на сайте.
class MyProfileScreen extends StatefulWidget {
  const MyProfileScreen({super.key, this.query = const {}});

  /// Параметры адреса, с которым сюда пришли: `wish=1` — после «Откликнуться», `edit=<id>` — по ссылке на правку.
  final Map<String, String> query;

  @override
  State<MyProfileScreen> createState() => _MyProfileScreenState();
}

/// Фото или видео, выбранное в телефоне и загруженное на сайт.
class _Pick {
  _Pick(this.bytes, this.name, {this.video = false});
  final Uint8List bytes;
  final String name;
  final bool video;
  String? id;
  String? error;
  bool get loading => id == null && error == null;
}

class _MyProfileScreenState extends State<MyProfileScreen> {
  MyProfileState? _state;
  SiteForm? _form;
  Uri? _webPage;
  List<MediaItem> _current = const [];
  String? _publicId;
  List<_Pick>? _picks; // null — фото не меняем, остаются прежние
  bool? _visible;
  String? _error;
  bool _saving = false;
  bool _dropping = false;
  final _scroll = ScrollController();

  /// Сообщение сайта для этого захода; при обновлении экрана уже не нужно.
  late bool _wish = widget.query['wish'] == '1';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      var st = await NamoApi.myProfile(query: {if (_wish) 'wish': '1'});
      _wish = false;
      SiteForm? form;
      Uri? page;
      final edit = st.editUrl;
      if (edit != null && edit.startsWith('/add/')) {
        final r = await NamoApi.profileForm(edit, reply: widget.query['reply']);
        form = r.form;
        page = r.page.path == '/me/creator/profile' ? null : r.page;
      }
      // Пришли изменить анкету, а сайт сейчас не даёт: он объяснит почему.
      if (form == null && page == null && st.code.isNotEmpty && st.notice.isEmpty && (edit != null || widget.query['edit'] != null)) {
        if (edit == null || edit.startsWith('/add/')) st = await NamoApi.myProfile(query: const {'noedit': '1'});
      }
      final pub = st.publicUrl ?? Session.instance.me?.profileUrl;
      final id = pub == null ? null : RegExp(r'/p/(\d+)').firstMatch(pub)?.group(1);
      if (id != null) {
        unawaited(NamoApi.profile(id).then((p) {
          if (mounted) setState(() => _current = p.media);
        }).catchError((_) {}));
      }
      unawaited(NamoApi.profileVisible().then((v) {
        if (mounted) setState(() => _visible = v);
      }).catchError((_) {}));
      if (!mounted) return;
      setState(() {
        _state = st;
        _form = form;
        _webPage = page;
        _publicId = id;
        _picks = form != null && form.staged.isNotEmpty ? null : _picks;
      });
    } on NeedLogin {
      if (mounted) Navigator.of(context).maybePop();
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  // ─────────────── фото ───────────────

  int get _max => _form?.maxMedia ?? 10;

  Future<void> _addMedia() async {
    final picks = _picks ?? [];
    final left = _max - picks.length;
    if (left <= 0) {
      toast(context, 'В анкете может быть до $_max файлов.');
      return;
    }
    if (_picks == null && _current.isNotEmpty) {
      final ok = await confirmDialog(
        context,
        icon: Icons.photo_library_outlined,
        title: 'Новые фото заменят прежние',
        text:
            'Сейчас в анкете файлов: ${_current.length}. Сайт принимает набор фото целиком: '
            'выберите все фото, которые должны быть в анкете. Первое станет обложкой.',
        ok: 'Выбрать фото',
      );
      if (!ok || !mounted) return;
    }
    final source = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.studio,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: Brand.ink),
              title: const Text('Снять фото'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: Brand.ink),
              title: const Text('Выбрать фото и видео'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picker = ImagePicker();
    List<XFile> files;
    try {
      if (source == 'camera') {
        final f = await picker.pickImage(source: ImageSource.camera, maxWidth: 2048, maxHeight: 2048, imageQuality: 88);
        files = f == null ? [] : [f];
      } else {
        files = await picker.pickMultipleMedia(maxWidth: 2048, maxHeight: 2048, imageQuality: 88, limit: left);
      }
    } on PlatformException {
      if (mounted) toast(context, 'Нет доступа к камере или фото. Разрешите его в настройках телефона.');
      return;
    }
    if (files.isEmpty || !mounted) return;
    final added = <_Pick>[];
    for (final f in files.take(left)) {
      final lower = f.name.toLowerCase();
      final video = lower.endsWith('.mp4') || lower.endsWith('.mov') || lower.endsWith('.m4v') || (f.mimeType ?? '').startsWith('video/');
      added.add(_Pick(await f.readAsBytes(), f.name, video: video));
    }
    setState(() => _picks = [...picks, ...added]);
    for (final p in added) {
      unawaited(_upload(p));
    }
  }

  Future<void> _upload(_Pick p) async {
    final form = _form;
    if (form == null) return;
    setState(() => p.error = null);
    try {
      final id = await NamoApi.uploadMedia(form.stage, p.name.isEmpty ? (p.video ? 'video.mp4' : 'photo.jpg') : p.name, p.bytes,
          video: p.video);
      if (mounted) setState(() => p.id = id);
    } on SiteException catch (e) {
      if (mounted) setState(() => p.error = e.message);
    }
  }

  // ─────────────── сохранение ───────────────

  Future<void> _save() async {
    final form = _form;
    if (form == null || _saving) return;
    final picks = _picks;
    if (picks != null && picks.any((p) => p.loading)) {
      toast(context, 'Подождите: фото ещё загружаются.');
      return;
    }
    if (picks != null && picks.any((p) => p.error != null)) {
      toast(context, 'Уберите фото, которые не загрузились, или загрузите их снова.');
      return;
    }
    if (picks != null && picks.isEmpty) {
      toast(context, 'Добавьте хотя бы одно фото или верните прежние.');
      return;
    }
    final agree = form['agree'];
    if (agree != null && !agree.checked) {
      setState(() => agree.error = 'Нужно согласие с правилами размещения.');
      _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final staged = picks?.map((p) => p.id!).toList() ?? form.staged;
      final r = await NamoApi.saveProfile(form, staged);
      if (!mounted) return;
      if (r.errors != null) {
        setState(() => _form = r.errors);
        toast(context, r.errors!.summary.isNotEmpty ? r.errors!.summary : 'Исправьте отмеченные поля.');
        _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
        return;
      }
      await showNamoDialog<void>(
        context,
        icon: Icons.check_rounded,
        iconColor: Ui.green,
        iconBg: Ui.greenSoft,
        title: 'Отправили на проверку',
        text:
            'Модератор проверит анкету, обычно за два часа, с 9:00 до 21:00. '
            'Пока он проверяет, бренды видят прежнюю версию.',
        actions: const [DialogAction('Хорошо', null, kind: BtnKind.dark)],
      );
      unawaited(Session.instance.refresh());
      if (mounted) Navigator.of(context).maybePop();
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleVisible(bool v) async {
    final old = _visible;
    setState(() => _visible = v);
    try {
      await NamoApi.setProfileVisible(v);
      if (mounted) toast(context, v ? 'Анкета снова в каталоге и поиске.' : 'Анкета скрыта из каталога и поиска.');
    } on SiteException catch (e) {
      if (mounted) {
        setState(() => _visible = old);
        toast(context, e.message);
      }
    }
  }

  void _asBrand() {
    final id = _publicId;
    if (id == null) {
      toast(context, 'Анкета ещё не опубликована.');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AuthorScreen(id: id)));
  }

  Future<void> _edit(String title, List<FormFieldDef> fields) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Brand.studio,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _FieldsSheet(title: title, fields: fields),
    );
    setState(() {});
  }

  // ─────────────── экран ───────────────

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
        title: Text('Моя анкета', style: BrandText.display(size: 22, weight: 800)),
        actions: [
          if (_publicId != null)
            TextButton(
              onPressed: _asBrand,
              child: Text('Как видит бренд', style: BrandText.body(size: 15, weight: 700, color: Brand.red)),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: _body(),
      bottomNavigationBar: _form == null
          ? null
          : Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: Brand.line))),
              padding: const EdgeInsets.fromLTRB(Ui.pad, 12, Ui.pad, 12),
              child: SafeArea(top: false, child: Btn('Сохранить', onPressed: _save, busy: _saving)),
            ),
    );
  }

  Widget _body() {
    final st = _state;
    if (st == null) {
      return _error != null ? ErrorView(message: _error!, onRetry: _load) : const Loading();
    }
    final form = _form;
    if (form == null) return _noForm(st);
    return RefreshIndicator(
      color: Brand.red,
      onRefresh: _load,
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(Ui.pad, 4, Ui.pad, 32),
        children: [
          if (st.notice.isNotEmpty) _Notice(st.notice, color: Brand.ink2, bg: Brand.sheet),
          if (st.code.isNotEmpty && st.code != 'published') _StatusCard(state: st),
          if (form.notice.isNotEmpty) _Notice(form.notice, color: Brand.red, bg: Ui.redSoft),
          if (form.allErrors.isNotEmpty) _Notice(form.allErrors, color: Brand.red, bg: Ui.redSoft),
          _head('Фото', top: 8),
          _photos(form),
          ..._sections(form),
          if (st.termActions.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Divider(height: 1, color: Brand.line),
            _head('Срок в каталоге', top: 18),
            if (st.listingText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(st.listingText, style: BrandText.body(size: 14.5, color: Brand.ink2)),
              ),
            for (var i = 0; i < st.termActions.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              Btn(
                st.termActions[i].label,
                kind: BtnKind.outline,
                height: 48,
                onPressed: () => _startTerm(st.termActions[i]),
              ),
            ],
          ],
          if (_visible != null) ...[
            const SizedBox(height: 18),
            const Divider(height: 1, color: Brand.line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Принимаю предложения', style: BrandText.body(size: 17, weight: 700, color: Brand.ink)),
                        const SizedBox(height: 2),
                        Text('Выключите, и анкета скроется из каталога и поиска',
                            style: BrandText.body(size: 14, color: Brand.ink3)),
                      ],
                    ),
                  ),
                  Switch(
                    value: _visible!,
                    activeThumbColor: Colors.white,
                    activeTrackColor: Ui.green,
                    onChanged: _toggleVisible,
                  ),
                ],
              ),
            ),
          ],
          if (form['agree'] != null) _AgreeBox(field: form['agree']!, onChanged: () => setState(() {})),
        ],
      ),
    );
  }

  Future<void> _startTerm(ContactAction action) async {
    await PayFlow.start(context, action, navigateOnDone: false);
    if (mounted) await _load();
  }

  Future<void> _pay(ContactAction pay) async {
    final token = pay.payToken;
    if (token == null || token.isEmpty) return;
    final st = await PayFlow.openToken(
      context,
      token,
      title: pay.payTitle,
      amount: pay.amount,
      payDone: pay.payDone,
    );
    if (!mounted) return;
    if (st == 'paid' || st == 'closed' || st == 'notfound') {
      await _load();
    }
  }

  Future<void> _drop(ProfileDropAction drop) async {
    if (_dropping) return;
    final q = drop.confirm.indexOf('? ');
    final title = q > 0 ? drop.confirm.substring(0, q + 1) : drop.confirm;
    final text = q > 0 ? drop.confirm.substring(q + 2).trim() : '';
    final ok = await confirmDialog(
      context,
      icon: Icons.delete_outline_rounded,
      title: title,
      text: text,
      ok: drop.confirmOk,
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _dropping = true);
    try {
      final st = await NamoApi.dropUnpaidProfile(drop.id, action: drop.action);
      if (!mounted) return;
      setState(() => _state = st);
      toast(context, st.notice.isNotEmpty ? st.notice : 'Удаляем анкету: оплачивать её не нужно.');
      unawaited(Session.instance.refresh());
    } on NeedLogin {
      if (mounted) Navigator.of(context).maybePop();
    } on SiteException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _dropping = false);
    }
  }

  Widget _noForm(MyProfileState st) {
    final edit = st.editUrl;
    final pay = st.pay;
    final drop = st.drop;
    final terms = st.termActions;
    final hasPayToken = pay != null && (pay.payToken ?? '').isNotEmpty;
    return RefreshIndicator(
      color: Brand.red,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(Ui.pad),
        children: [
          if (st.notice.isNotEmpty) _Notice(st.notice, color: Brand.ink2, bg: Brand.sheet),
          if (st.code.isNotEmpty)
            _StatusCard(state: st)
          else ...[
            Text('Анкеты пока нет', style: BrandText.display(size: 24, weight: 900)),
            const SizedBox(height: 8),
            Text(
              Session.instance.me?.createHint.isNotEmpty == true
                  ? Session.instance.me!.createHint
                  : 'По ней бренды найдут вас в каталоге.',
              style: BrandText.body(size: 16),
            ),
          ],
          const SizedBox(height: 20),
          if (st.code == 'unpaid' || st.code == 'expired') ...[
            if (terms.isNotEmpty)
              for (var i = 0; i < terms.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                Btn(
                  terms[i].label,
                  kind: i == 0 ? BtnKind.red : BtnKind.outline,
                  onPressed: () => _startTerm(terms[i]),
                ),
              ]
            else if (st.code == 'unpaid' && hasPayToken)
              Btn(
                pay.label.isNotEmpty
                    ? pay.label
                    : (pay.amount > 0 ? 'Оплатить ${pay.amount} сомони' : 'Оплатить'),
                onPressed: () => _pay(pay),
              )
            else
              Btn('Обновить', kind: BtnKind.outline, onPressed: _load),
            if (drop != null) ...[
              const SizedBox(height: 10),
              Btn(drop.label, kind: BtnKind.outline, busy: _dropping, onPressed: () => _drop(drop)),
            ],
          ] else if (edit != null && !edit.startsWith('/add/'))
            Btn('Открыть бота', onPressed: () => Nav.open(context, edit))
          else if (st.createUrl != null || st.code.isEmpty)
            Btn('Создать анкету', onPressed: () async {
              await Nav.open(context, '/add', title: 'Анкета');
              await _load();
            })
          else if (_webPage != null)
            Btn('Открыть на сайте', kind: BtnKind.outline, onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SitePageScreen(url: _webPage!, title: 'Моя анкета')));
              await _load();
            }),
        ],
      ),
    );
  }

  Widget _head(String text, {double top = 26}) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 10),
        child: Text(text, style: BrandText.display(size: 19, weight: 800)),
      );

  Widget _photos(SiteForm form) {
    final picks = _picks;
    const h = 172.0;
    const w = 132.0;
    Widget cover(Widget child, bool first) => ClipRRect(
          borderRadius: BorderRadius.circular(Ui.radius),
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(fit: StackFit.expand, children: [
              child,
              if (first)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Brand.studio, borderRadius: BorderRadius.circular(6)),
                    child: Text('Обложка', style: BrandText.body(size: 12.5, weight: 700, color: Brand.ink)),
                  ),
                ),
            ]),
          ),
        );
    final addTile = GestureDetector(
      onTap: _addMedia,
      child: CustomPaint(
        painter: _Dashed(),
        child: SizedBox(
          width: w,
          height: h,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add_rounded, size: 34, color: Brand.ink2),
              const SizedBox(height: 4),
              Text('Добавить', style: BrandText.body(size: 15, color: Brand.ink2)),
            ],
          ),
        ),
      ),
    );

    Widget strip;
    if (picks == null) {
      final items = _current.where((m) => m.image.isNotEmpty).toList();
      strip = SizedBox(
        height: h,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) {
            if (i == items.length) return addTile;
            final m = items[i];
            return cover(
              Stack(fit: StackFit.expand, children: [
                NetImage(m.image),
                if (m.isVideo) const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 36)),
              ]),
              i == 0,
            );
          },
        ),
      );
    } else {
      strip = SizedBox(
        height: h,
        child: ReorderableListView.builder(
          scrollDirection: Axis.horizontal,
          buildDefaultDragHandles: false,
          itemCount: picks.length,
          onReorderItem: (a, b) => setState(() => picks.insert(b, picks.removeAt(a))),
          footer: Padding(padding: const EdgeInsets.only(left: 10), child: addTile),
          itemBuilder: (context, i) {
            final p = picks[i];
            return Padding(
              key: ObjectKey(p),
              padding: const EdgeInsets.only(right: 10),
              child: ReorderableDelayedDragStartListener(
                index: i,
                child: cover(
                  Stack(fit: StackFit.expand, children: [
                    p.video
                        ? const ColoredBox(color: Brand.ink, child: Icon(Icons.videocam_rounded, color: Colors.white, size: 36))
                        : Image.memory(p.bytes, fit: BoxFit.cover, cacheWidth: 400),
                    if (p.loading) const ColoredBox(color: Color(0x66000000), child: Loading(color: Colors.white)),
                    if (p.error != null)
                      ColoredBox(
                        color: const Color(0xCC000000),
                        child: InkWell(
                          onTap: () => _upload(p),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Center(
                              child: Text('${p.error}\nНажмите, чтобы повторить',
                                  textAlign: TextAlign.center,
                                  style: BrandText.body(size: 12, color: Colors.white)),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Material(
                        color: Brand.studio,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => setState(() => picks.remove(p)),
                          child: const Padding(
                            padding: EdgeInsets.all(5),
                            child: Icon(Icons.close_rounded, size: 18, color: Brand.ink),
                          ),
                        ),
                      ),
                    ),
                  ]),
                  i == 0,
                ),
              ),
            );
          },
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        strip,
        const SizedBox(height: 10),
        Text(
          picks == null
              ? 'Первое фото увидят в ленте и поиске.'
              : 'Первое фото увидят в ленте и поиске. Удержите и перетащите, чтобы поменять порядок. '
                  'Эти фото заменят прежние.',
          style: BrandText.body(size: 14, color: Brand.ink3),
        ),
        if (picks != null && _current.isNotEmpty)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
            onPressed: () => setState(() => _picks = null),
            child: Text('Вернуть прежние фото', style: BrandText.body(size: 14, weight: 700, color: Brand.red)),
          ),
        if (form.mediaError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(form.mediaError, style: BrandText.body(size: 14, weight: 600, color: Brand.red)),
          ),
      ],
    );
  }

  /// Разделы как в макете. Поля, которых в макете нет, — в «Ещё о вас» по группам сайта.
  List<Widget> _sections(SiteForm form) {
    final used = <String>{'agree'};
    List<FormFieldDef> take(Iterable<String> names) {
      final out = <FormFieldDef>[];
      for (final n in names) {
        final f = form[n];
        if (f != null && used.add(n)) out.add(f);
      }
      return out;
    }

    Widget row(String title, List<FormFieldDef> fields, {String? value, IconData? trailing, String? sheetTitle}) {
      if (fields.isEmpty) return const SizedBox.shrink();
      return _Row(
        title: title,
        fields: fields,
        value: value,
        trailing: trailing,
        onTap: () => _edit(sheetTitle ?? title, fields),
      );
    }

    final out = <Widget>[];

    // Основное
    final name = take(['name']);
    final city = take(['city']);
    final gender = take(['gender']);
    out
      ..add(_head('Основное'))
      ..add(row('Имя', name))
      ..add(_Row(title: 'Кто вы', fields: const [], value: form.kindWord, onTap: null))
      ..add(row('Город', city))
      ..add(row(gender.isNotEmpty ? gender.first.label : 'Пол', gender));

    // Параметры
    final age = take(['age']);
    final height = take(['m_h']);
    final weight = take(['m_w', 'm_extra']);
    if (age.isNotEmpty || height.isNotEmpty) {
      String ageHeight() {
        final a = age.isEmpty ? '' : age.first.value.trim();
        final h = height.isEmpty ? '' : height.first.value.trim();
        return [
          if (a.isNotEmpty) '$a ${_years(a)}',
          if (h.isNotEmpty) '$h см',
        ].join(', ');
      }

      out
        ..add(_head('Параметры'))
        ..add(row(height.isEmpty ? 'Возраст' : 'Возраст и рост', [...age, ...height], value: ageHeight()))
        ..add(row('Вес', weight, value: weight.isEmpty || weight.first.value.trim().isEmpty ? null : '${weight.first.value.trim()} кг'));
    }

    // О себе
    final about = take(['about']);
    if (about.isNotEmpty) {
      out
        ..add(_head('О себе'))
        ..add(_InlineText(field: about.first, onChanged: () => setState(() {})));
    }

    // Условия
    final fmt = take(['fmt']);
    if (fmt.isNotEmpty) {
      out
        ..add(_head('Условия'))
        ..add(_InlinePills(field: fmt.first, onChanged: () => setState(() {})));
    }

    // Телефон и соцсети — видит только команда NAMO
    final privateFields = take(['phone', 'ig', 'ig_n', 'tt', 'tt_n', 'tg', 'tg_n', 'yt', 'yt_n', 'links', 'phone_share']);
    if (privateFields.isNotEmpty) {
      out
        ..add(const SizedBox(height: 18))
        ..add(_Row(
          title: 'Телефон и соцсети',
          fields: privateFields,
          value: 'Видит только команда NAMO',
          trailing: Icons.lock_outline_rounded,
          error: form.groupErrors['_social'],
          onTap: () => _edit('Телефон и соцсети', privateFields),
        ));
    }

    // Остальное — группами сайта
    final groups = <String, List<FormFieldDef>>{};
    for (final f in form.fields.values) {
      if (used.contains(f.name)) continue;
      groups.putIfAbsent(f.group.isEmpty ? 'Другое' : f.group, () => []).add(f);
    }
    if (groups.isNotEmpty) {
      out.add(_head('Ещё о вас'));
      groups.forEach((g, fields) {
        final filled = fields.where((f) => !f.isEmpty).length;
        out.add(row(g, fields, value: filled == 0 ? 'Не указано' : 'Заполнено: $filled из ${fields.length}'));
      });
    }
    return out;
  }

  static String _years(String a) {
    final n = int.tryParse(a);
    if (n == null) return '';
    final m10 = n % 10, m100 = n % 100;
    if (m10 == 1 && m100 != 11) return 'год';
    if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'года';
    return 'лет';
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.fields, required this.onTap, this.value, this.trailing, this.error});

  final String title;
  final List<FormFieldDef> fields;
  final String? value;
  final IconData? trailing;
  final String? error;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final errors = [if (error != null && error!.isNotEmpty) error!, ...fields.where((f) => f.error.isNotEmpty).map((f) => f.error)];
    final shown = value ?? fields.map((f) => f.display).where((s) => s.isNotEmpty).join(', ');
    final missing = shown.isEmpty && fields.any((f) => f.required);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Brand.line))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: BrandText.body(size: 14, color: Brand.ink3)),
                  const SizedBox(height: 2),
                  Text(
                    missing ? 'Не заполнено' : (shown.isEmpty ? 'Не указано' : shown),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: BrandText.body(
                      size: 17,
                      weight: 700,
                      color: missing ? Brand.red : (shown.isEmpty ? Brand.ink3 : Brand.ink),
                    ),
                  ),
                  for (final e in errors)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(e, style: BrandText.body(size: 13.5, weight: 600, color: Brand.red)),
                    ),
                ],
              ),
            ),
            if (onTap != null) Icon(trailing ?? Icons.chevron_right_rounded, color: trailing != null ? Brand.ink : Brand.ink3),
          ],
        ),
      ),
    );
  }
}

class _InlineText extends StatelessWidget {
  const _InlineText({required this.field, required this.onChanged});
  final FormFieldDef field;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          initialValue: field.value,
          minLines: 3,
          maxLines: 8,
          maxLength: field.maxLength > 0 ? field.maxLength : null,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) {
            field.value = v;
            if (field.error.isNotEmpty) {
              field.error = '';
              onChanged();
            }
          },
          style: BrandText.body(size: 16, color: Brand.ink),
          decoration: _deco(field.hint.isEmpty ? 'Опыт, с кем работали, что умеете' : field.hint, field.error),
        ),
      ],
    );
  }
}

class _InlinePills extends StatelessWidget {
  const _InlinePills({required this.field, required this.onChanged});
  final FormFieldDef field;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < field.options.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: Btn(
                  field.options[i].label,
                  icon: field.value == field.options[i].value ? Icons.check_rounded : null,
                  kind: field.value == field.options[i].value ? BtnKind.dark : BtnKind.outline,
                  height: 50,
                  onPressed: () {
                    field
                      ..value = field.options[i].value
                      ..error = '';
                    onChanged();
                  },
                ),
              ),
            ],
          ],
        ),
        if (field.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(field.error, style: BrandText.body(size: 14, weight: 600, color: Brand.red)),
          ),
      ],
    );
  }
}

class _AgreeBox extends StatelessWidget {
  const _AgreeBox({required this.field, required this.onChanged});
  final FormFieldDef field;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              field
                ..checked = !field.checked
                ..error = '';
              onChanged();
            },
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: field.checked,
                  activeColor: Brand.ink,
                  onChanged: (v) {
                    field
                      ..checked = v == true
                      ..error = '';
                    onChanged();
                  },
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      field.label.isEmpty ? 'Соглашаюсь с правилами размещения и политикой конфиденциальности.' : field.label,
                      style: BrandText.body(size: 14, color: Brand.ink2),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Row(children: [
            TextButton(
              onPressed: () => Nav.open(context, '/rules', title: 'Правила'),
              child: Text('Правила', style: BrandText.body(size: 14, weight: 700, color: Brand.ink)),
            ),
            TextButton(
              onPressed: () => Nav.open(context, '/privacy', title: 'Политика'),
              child: Text('Политика конфиденциальности', style: BrandText.body(size: 14, weight: 700, color: Brand.ink)),
            ),
          ]),
          if (field.error.isNotEmpty) Text(field.error, style: BrandText.body(size: 14, weight: 600, color: Brand.red)),
        ],
      ),
    );
  }
}

InputDecoration _deco(String hint, String error, {Widget? prefix}) => InputDecoration(
      hintText: hint,
      hintStyle: BrandText.body(size: 16, color: Brand.ink3),
      errorText: error.isEmpty ? null : error,
      errorMaxLines: 3,
      filled: true,
      fillColor: Brand.sheet,
      counterText: '',
      prefixIcon: prefix,
      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.radius), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ui.radius),
        borderSide: const BorderSide(color: Brand.ink, width: 1.4),
      ),
    );

/// Лист правки нескольких полей.
class _FieldsSheet extends StatefulWidget {
  const _FieldsSheet({required this.title, required this.fields});
  final String title;
  final List<FormFieldDef> fields;

  @override
  State<_FieldsSheet> createState() => _FieldsSheetState();
}

class _FieldsSheetState extends State<_FieldsSheet> {
  Widget _field(FormFieldDef f) {
    // Одно поле с тем же названием, что у листа, — подпись не повторяем.
    final label = widget.fields.length == 1 && f.label.toLowerCase().startsWith(widget.title.toLowerCase())
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(f.label, style: BrandText.body(size: 14, weight: 700, color: Brand.ink)),
          );
    final hint = f.hint.isNotEmpty && f.kind != FieldKind.text && f.kind != FieldKind.tel
        ? Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(f.hint, style: BrandText.body(size: 13.5, color: Brand.ink3)))
        : const SizedBox.shrink();
    void clear() {
      if (f.error.isNotEmpty) setState(() => f.error = '');
    }

    switch (f.kind) {
      case FieldKind.checkbox:
        return CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: Brand.ink,
          value: f.checked,
          onChanged: (v) => setState(() => f
            ..checked = v == true
            ..error = ''),
          title: Text(f.label, style: BrandText.body(size: 15, color: Brand.ink)),
          subtitle: f.error.isEmpty ? null : Text(f.error, style: BrandText.body(size: 13, color: Brand.red)),
        );
      case FieldKind.radio || FieldKind.select:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label,
            hint,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in f.options)
                  Pill(o.label, selected: f.value == o.value, onTap: () => setState(() => f
                    ..value = o.value
                    ..error = '')),
                if (f.custom)
                  Pill('Другой вариант', selected: f.value == FormFieldDef.otherValue, onTap: () => setState(() => f
                    ..value = FormFieldDef.otherValue
                    ..error = '')),
              ],
            ),
            if (f.custom && f.value == FormFieldDef.otherValue)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextFormField(
                  initialValue: f.other,
                  autofocus: f.other.isEmpty,
                  onChanged: (v) => f.other = v,
                  style: BrandText.body(size: 16, color: Brand.ink),
                  decoration: _deco('Ваш вариант', ''),
                ),
              ),
            if (f.error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(f.error, style: BrandText.body(size: 13.5, color: Brand.red)),
              ),
          ],
        );
      case FieldKind.textarea:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          label,
          hint,
          TextFormField(
            initialValue: f.value,
            minLines: 3,
            maxLines: 8,
            maxLength: f.maxLength > 0 ? f.maxLength : null,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (v) {
              f.value = v;
              clear();
            },
            style: BrandText.body(size: 16, color: Brand.ink),
            decoration: _deco('', f.error),
          ),
        ]);
      case FieldKind.text || FieldKind.tel:
        final tel = f.kind == FieldKind.tel;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          label,
          TextFormField(
            initialValue: f.value,
            maxLength: f.maxLength > 0 ? f.maxLength : null,
            keyboardType: tel
                ? TextInputType.phone
                : f.numeric
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.text,
            textCapitalization: f.name == 'name' ? TextCapitalization.words : TextCapitalization.none,
            autocorrect: !f.name.startsWith(RegExp(r'ig|tt|tg|yt|links')),
            onChanged: (v) {
              f.value = v;
              clear();
            },
            style: BrandText.body(size: 16, color: Brand.ink, weight: 500),
            decoration: _deco(
              f.hint,
              f.error,
              prefix: tel
                  ? Padding(
                      padding: const EdgeInsets.only(left: 16, right: 8),
                      child: Text('+992', style: BrandText.body(size: 16, weight: 700, color: Brand.ink)),
                    )
                  : null,
            ),
          ),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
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
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(Ui.pad, 10, Ui.pad, 10),
                  itemCount: widget.fields.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 18),
                  itemBuilder: (_, i) => _field(widget.fields[i]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Ui.pad, 6, Ui.pad, Ui.pad),
                child: Btn('Готово', onPressed: () => Navigator.pop(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.state});
  final MyProfileState state;

  @override
  Widget build(BuildContext context) {
    final bad = state.code == 'fix' || state.code == 'rejected' || state.code == 'unpaid' || state.code == 'expired';
    return _Notice(
      [state.status, state.text].where((s) => s.isNotEmpty).join('\n'),
      color: bad ? Brand.red : Brand.ink2,
      bg: bad ? Ui.redSoft : Brand.sheet,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {required this.color, required this.bg});
  final String text;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Ui.radius)),
      child: Text(text, style: BrandText.body(size: 14.5, color: color, weight: 600)),
    );
  }
}

class _Dashed extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Brand.ink3
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Ui.radius)));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => false;
}
