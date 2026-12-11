/// «Ver como cliente»: the page as a visitor's browser shows it, with what
/// the operator has not saved yet. Nothing of the editor is on it (owner,
/// 2026-12-10: «debería ser un preview exactamente como si uno entrara a la
/// página web desde un navegador, pero… sigue mostrando elementos del
/// editor»): the store's own page, whose links and searches open the next
/// one drawn the same way.
const draftPreviewHtml = '<script>$_previewScript</script>';

const _previewScript = r'''
(function () {
  function send(name, args, message) {
    var host = window.flutter_inappwebview;
    if (host && host.callHandler) { host.callHandler.apply(host, [name].concat(args)); return; }
    if (window.parent && window.parent !== window) {
      message.nonce = window.vbDraftNonce || null;
      window.parent.postMessage(message, '*');
    }
  }
  // A link goes where it would in a browser; the editor draws it, so the
  // visit sees what is unsaved and is not counted as one.
  function visit(href) { send('vbDraftVisit', [href], { type: 'vb-draft-visit', href: href }); }
  // After the store's own scripts, which answer some of them themselves.
  addEventListener('click', function (event) {
    if (event.defaultPrevented || event.button !== 0) return;
    var link = event.target.closest && event.target.closest('a[href]');
    var to = link && link.getAttribute('href');
    if (!to || to.charAt(0) === '#' || link.hasAttribute('download')) return;
    event.preventDefault();
    visit(link.href);
  });
  addEventListener('submit', function (event) {
    if (event.defaultPrevented) return;
    var form = event.target;
    event.preventDefault();
    if ((form.getAttribute('method') || 'get').toLowerCase() !== 'get') return;
    var to = new URL(form.getAttribute('action') || location.href, document.baseURI);
    to.search = new URLSearchParams(new FormData(form)).toString();
    visit(to.href);
  });
  // The desktop app's native view gets no pointer moves: the editor says
  // where its pointer is (`vbDraftHover`, fractions of the window; -1: gone)
  // and the page answers it as a browser's: the rules of `:hover`, the
  // events of a mouse and the pointer it wants there.
  var HOVER = 'vb-over', copied = [];
  function copyHover(sheet) {
    if (copied.indexOf(sheet) >= 0) return;
    copied.push(sheet);
    var rules;
    try { rules = sheet.cssRules; } catch (e) { return; }
    walk(sheet, rules);
  }
  function walk(owner, rules) {
    for (var i = rules.length - 1; i >= 0; i--) {
      var rule = rules[i];
      if (rule.selectorText && rule.selectorText.indexOf(':hover') >= 0) {
        var text = rule.cssText, open = text.indexOf('{');
        try { owner.insertRule(rule.selectorText.replace(/:hover/g, '.' + HOVER) + text.slice(open), i + 1); } catch (e) {}
      } else if (rule.cssRules && rule.insertRule) {
        walk(rule, rule.cssRules);
      }
    }
  }
  var over = [];
  function chain(node) {
    var list = [];
    for (var el = node; el && el.nodeType === 1; el = el.parentElement) list.push(el);
    return list;
  }
  function fire(el, type, x, y, bubbles, related) {
    var init = { bubbles: bubbles, cancelable: bubbles, clientX: x, clientY: y, relatedTarget: related || null, view: window };
    el.dispatchEvent(type.indexOf('pointer') === 0
      ? new PointerEvent(type, Object.assign({ pointerType: 'mouse', isPrimary: true }, init)) : new MouseEvent(type, init));
  }
  window.vbDraftHover = function (fx, fy) {
    [].forEach.call(document.styleSheets, copyHover);
    var x = fx * innerWidth, y = fy * innerHeight;
    var node = fx < 0 ? null : document.elementFromPoint(x, y);
    var now = chain(node), was = over;
    over = now;
    var left = was.filter(function (el) { return now.indexOf(el) < 0; });
    var come = now.filter(function (el) { return was.indexOf(el) < 0; });
    left.forEach(function (el) { el.classList.remove(HOVER); });
    come.forEach(function (el) { el.classList.add(HOVER); });
    if (was[0] !== now[0]) {
      if (was[0]) { fire(was[0], 'pointerout', x, y, true, node); fire(was[0], 'mouseout', x, y, true, node); }
      left.forEach(function (el) { fire(el, 'pointerleave', x, y, false, node); fire(el, 'mouseleave', x, y, false, node); });
      if (node) { fire(node, 'pointerover', x, y, true, was[0]); fire(node, 'mouseover', x, y, true, was[0]); }
      come.reverse().forEach(function (el) { fire(el, 'pointerenter', x, y, false, was[0]); fire(el, 'mouseenter', x, y, false, was[0]); });
    }
    if (!node) return '';
    fire(node, 'mousemove', x, y, true);
    var cursor = getComputedStyle(node).cursor || '';
    return cursor === 'auto' || cursor === 'default' ? (node.closest('a[href],button,label,summary,select') ? 'pointer' : '') : cursor;
  };
})();
''';
