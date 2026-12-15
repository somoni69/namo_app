import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Cookie сайта NAMO (сессия `tb` и служебные), в закрытой папке приложения.
///
/// Сайт один, поэтому cookie храним по имени, без домена. Срок действия
/// соблюдаем сами: просроченные не отправляем и стираем.
class CookieStore {
  CookieStore._();
  static final CookieStore instance = CookieStore._();

  final Map<String, _Entry> _items = {};
  File? _file;
  Future<void>? _loading;

  Future<void> _ensure() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/namo_cookies.json');
      if (await _file!.exists()) {
        final raw = jsonDecode(await _file!.readAsString());
        if (raw is Map) {
          raw.forEach((k, v) {
            if (v is Map) _items['$k'] = _Entry.fromJson(Map<String, dynamic>.from(v));
          });
        }
      }
    } catch (_) {
      // повреждённый файл — начинаем с чистого листа
    }
    _dropExpired();
  }

  void _dropExpired() {
    final now = DateTime.now();
    _items.removeWhere((_, e) => e.expires != null && e.expires!.isBefore(now));
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    final keep = {
      for (final e in _items.entries)
        if (e.value.expires != null) e.key: e.value.toJson(), // сессионные cookie живут до закрытия приложения
    };
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(keep), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  /// `name=value; name2=value2` для заголовка Cookie.
  Future<String> header() async {
    await _ensure();
    _dropExpired();
    return _items.entries.map((e) => '${e.key}=${e.value.value}').join('; ');
  }

  Future<String?> value(String name) async {
    await _ensure();
    _dropExpired();
    return _items[name]?.value;
  }

  Future<void> store(List<Cookie> cookies) async {
    if (cookies.isEmpty) return;
    await _ensure();
    for (final c in cookies) {
      final gone = c.maxAge == 0 || c.value.isEmpty || (c.expires != null && c.expires!.isBefore(DateTime.now()));
      if (gone) {
        _items.remove(c.name);
        continue;
      }
      final exp = c.maxAge != null ? DateTime.now().add(Duration(seconds: c.maxAge!)) : c.expires;
      _items[c.name] = _Entry(c.value, exp);
    }
    await _save();
  }

  Future<void> clear() async {
    await _ensure();
    _items.clear();
    await _save();
  }
}

class _Entry {
  _Entry(this.value, this.expires);
  factory _Entry.fromJson(Map<String, dynamic> j) =>
      _Entry('${j['v'] ?? ''}', j['e'] is int ? DateTime.fromMillisecondsSinceEpoch(j['e'] as int) : null);

  final String value;
  final DateTime? expires;

  Map<String, dynamic> toJson() => {'v': value, if (expires != null) 'e': expires!.millisecondsSinceEpoch};
}
