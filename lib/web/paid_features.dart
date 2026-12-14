import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Прячет платные функции сайта внутри приложения (см. AppConfig.hidePaidFeatures).
///
/// Сайт не меняется: скрипт убирает из страниц ссылки и кнопки оплаты и тексты
/// с ценами и реквизитами. Сами адреса /pay/… и SmartPay блокирует LinkPolicy.
///
/// Где это на сайте (talent-board-v2/site):
/// - templates/dash_brand_requests.html: «К оплате: …», «Объявление прошло
///   проверку. Оплатите N сомони…», кнопка «Оплатить N сомони», «Модератор
///   проверяет чек», «Если оплата прошла…» (после возврата с оплаты);
/// - templates/dash_brand.html + dash.py: «Оплатите контакт», «Чек на проверке»,
///   «Контактов на счёте», «Потрачено на контакты»;
/// - templates/page_rules.html: абзацы о платных контактах, чеках и возврате.
/// Если на сайте появятся новые платные места — добавить их сюда (_hide/_replace).
abstract final class PaidFeatures {
  static UserScript get script => UserScript(
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        source: r'''
(function () {
  if (window.__namoPaid) return;
  window.__namoPaid = true;
  var root = document.documentElement;
  // На этих страницах есть платные тексты: показываем их после очистки, чтобы цена не мелькнула.
  var sensitive = /^\/(me|rules)(\/|$)/.test(location.pathname);

  try {
    var css = new CSSStyleSheet();
    css.replaceSync(
      'a[href*="/pay/"],a[href*="smartpay.tj"],form[action*="/pay/"]{display:none!important}' +
      'html.namo-scrub body{visibility:hidden!important}');
    document.adoptedStyleSheets = document.adoptedStyleSheets.concat([css]);
  } catch (e) {}
  if (sensitive) root.classList.add('namo-scrub');

  var _hide = [
    /^К оплате:/, /^Оплатите контакт/, /^Чек на проверке/, /^Контактов на сч[её]те/,
    /^Потрачено на контакты/, /^Модератор проверяет чек/, /^Если оплата прошла/,
    /^Если контакт переда[её]т модератор/, /^Пока чек не отправлен/, /^Если модератор подтвердил оплату/
  ];
  var _replace = [
    [/^Объявление прошло проверку\. Оплатите/, 'Объявление прошло проверку и ожидает публикации.'],
    [/^Контакты, оплата и возврат$/, 'Контакты']
  ];
  var norm = function (t) { return (t || '').replace(/\s+/g, ' ').trim(); };
  var hide = function (el) { el.style.setProperty('display', 'none', 'important'); };

  var scrub = function () {
    var nodes = document.querySelectorAll('p, h2, .todo');
    for (var i = 0; i < nodes.length; i++) {
      var el = nodes[i];
      if (el.__namoDone) continue;
      var t = norm(el.textContent);
      for (var h = 0; h < _hide.length; h++) {
        if (_hide[h].test(t)) { hide(el); break; }
      }
      for (var r = 0; r < _replace.length; r++) {
        if (_replace[r][0].test(t)) { el.textContent = _replace[r][1]; break; }
      }
      el.__namoDone = true;
    }
    // «Удалить объявление? Оплачивать не придётся.» — без упоминания оплаты.
    var confirms = document.querySelectorAll('[data-confirm*="Оплачивать"]');
    for (var c = 0; c < confirms.length; c++) {
      confirms[c].setAttribute('data-confirm',
        confirms[c].getAttribute('data-confirm').replace(/\s*Оплачивать не придётся\.?/, ''));
    }
    // Блок «Требует действия» без видимых пунктов не показываем.
    var boxes = document.querySelectorAll('.todos');
    for (var b = 0; b < boxes.length; b++) {
      var any = false;
      for (var k = 0; k < boxes[b].children.length; k++) {
        if (boxes[b].children[k].style.display !== 'none') { any = true; break; }
      }
      if (!any) hide(boxes[b]);
    }
  };

  var reveal = function () { root.classList.remove('namo-scrub'); };
  var ready = function () {
    try { scrub(); } finally { reveal(); }
    if (!sensitive || !window.MutationObserver) return;
    // Части кабинета подгружаются скриптами сайта — чистим и их, не чаще раза в кадр.
    var queued = false;
    new MutationObserver(function () {
      if (queued) return;
      queued = true;
      requestAnimationFrame(function () { queued = false; scrub(); });
    }).observe(document.body, { childList: true, subtree: true });
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', ready);
  else ready();
  setTimeout(reveal, 2500); // страховка: страница не должна остаться скрытой
})();
''',
      );
}
