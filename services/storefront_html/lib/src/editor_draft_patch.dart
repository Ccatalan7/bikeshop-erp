/// `vbDraftPatch(before, after)`: the page on screen taken from the server's
/// drawing [before] to its drawing [after] by changing only what is
/// different, as Shopify's editor swaps a section and Wix's a component.
///
/// Owner, 2026-12-10: «¿por qué todos los cambios tienen como un delay y
/// hacen refresh y flickers a cada rato? así no funcionan otros editores».
/// Every change of the draft loaded the whole page again: it went blank, its
/// photos came in again and its scroll was put back.
///
/// Three trees: what the server drew, what it draws now, and what is on
/// screen, which its scripts have changed since (a carousel's slide, the
/// editor's own marks). Only what differs between the server's two goes to
/// the screen, so nothing a script did is undone. Answers `false`, leaving
/// the page to be loaded whole, where what is on screen no longer follows
/// what the server drew, or where what changed needs a page's script to
/// start (a section that was not there, a slide show's slides).
const draftPatchScript = r'''
(function () {
  function Reload() {}
  var shown = null, shownHtml = null;
  function parse(html) { return new DOMParser().parseFromString(html, 'text/html'); }
  // A part of the page a script of it brings to life when the page opens.
  var ALIVE = '.car,.prod-blk,.brands,.rt,.cat-blk video,video,iframe,[data-cp],.mega';
  function alive(el) { return el.nodeType === 1 && (el.matches(ALIVE) || el.querySelector(ALIVE)); }
  // The editor's own marks, over the page.
  function own(node) {
    return node.nodeType === 1 && node.parentNode === document.body && /^vb-/.test(node.getAttribute('class') || '');
  }
  // The screen's node for each of the server's, in order; what a script or
  // the editor added in between is passed over. Null when one is missing.
  function pairs(server, live) {
    var out = [], at = live.firstChild;
    for (var node = server.firstChild; node; node = node.nextSibling) {
      while (at && !same(node, at)) at = at.nextSibling;
      if (!at) return null;
      out.push(at);
      at = at.nextSibling;
    }
    return out;
  }
  function same(node, live) {
    if (node.nodeType !== live.nodeType || node.nodeName !== live.nodeName || own(live)) return false;
    if (node.nodeType !== 1) return true;
    return (node.id || '') === (live.id || '') &&
      (node.getAttribute('data-block-id') || '') === (live.getAttribute('data-block-id') || '') &&
      (node.nodeName !== 'SCRIPT' || node.textContent === live.textContent);
  }
  function key(node) {
    if (node.nodeType !== 1) return null;
    var id = node.getAttribute('data-block-id');
    return id ? id + '|' + (node.getAttribute('data-bands') || '') : node.id ? '#' + node.id : null;
  }
  // As it is written: a shorthand with a variable in it (`font:400
  // calc(86 * var(--s))/1.05 var(--head)`, a slide's text) reads empty from
  // the browser's own list, so a change of one was never seen.
  function styleOf(el) {
    var out = {}, text = el.getAttribute('style') || '', deep = 0, quote = '', from = 0;
    function put(rule) {
      var cut = rule.indexOf(':');
      if (cut < 0) return;
      var name = rule.slice(0, cut).trim(), value = rule.slice(cut + 1).trim(), strong = /\s*!\s*important$/i;
      if (name) out[name] = value.replace(strong, '') + '|' + (strong.test(value) ? 'important' : '');
    }
    for (var i = 0; i < text.length; i++) {
      var c = text[i];
      if (quote) { if (c === quote) quote = ''; }
      else if (c === '"' || c === "'") quote = c;
      else if (c === '(') deep++;
      else if (c === ')') deep--;
      else if (c === ';' && !deep) { put(text.slice(from, i)); from = i + 1; }
    }
    put(text.slice(from));
    return out;
  }
  function attributes(was, now, live) {
    [].forEach.call(now.attributes, function (a) {
      if (was.getAttribute(a.name) === a.value) return;
      if (a.name === 'class') {
        var old = was.classList, next = now.classList;
        [].forEach.call(old, function (c) { if (!next.contains(c)) live.classList.remove(c); });
        [].forEach.call(next, function (c) { if (!old.contains(c)) live.classList.add(c); });
      } else if (a.name === 'style' && live.style) {
        var before = styleOf(was), after = styleOf(now);
        Object.keys(before).forEach(function (p) { if (!(p in after)) live.style.removeProperty(p); });
        Object.keys(after).forEach(function (p) {
          if (after[p] === before[p]) return;
          var cut = after[p].lastIndexOf('|');
          live.style.setProperty(p, after[p].slice(0, cut), after[p].slice(cut + 1));
        });
      } else {
        live.setAttribute(a.name, a.value);
        if (a.name === 'value' && 'value' in live) live.value = a.value;
      }
    });
    [].forEach.call(was.attributes, function (a) {
      if (now.hasAttribute(a.name)) return;
      if (a.name === 'class') [].forEach.call(was.classList, function (c) { live.classList.remove(c); });
      else if (a.name === 'style' && live.style) Object.keys(styleOf(was)).forEach(function (p) { live.style.removeProperty(p); });
      else live.removeAttribute(a.name);
    });
  }
  // A node of the server's drawing, for the screen; its scripts run.
  function fresh(node, plan) {
    if (alive(node)) throw new Reload();
    var copy = document.importNode(node, true);
    plan.after.push(function () {
      var scripts = copy.nodeName === 'SCRIPT' ? [copy] : copy.querySelectorAll ? copy.querySelectorAll('script') : [];
      [].forEach.call(scripts, function (old) {
        if (old.type && !/javascript|module/.test(old.type)) return;
        var run = document.createElement('script');
        [].forEach.call(old.attributes, function (a) { run.setAttribute(a.name, a.value); });
        run.textContent = old.textContent;
        old.replaceWith(run);
      });
    });
    return copy;
  }
  // What to do is written down first and done at once at the end: a page
  // that has to be loaded whole is not half changed before.
  function plan(was, now, live, p) {
    if (was.isEqualNode(now)) return;
    if (was.nodeType !== 1) {
      p.now.push(function () { if (live.data !== now.data) live.data = now.data; });
      return;
    }
    if (was.nodeName === 'SCRIPT') {
      // Data is data; a script that changed needs its page.
      if (was.type && !/javascript|module/.test(was.type)) p.now.push(function () { live.textContent = now.textContent; });
      else throw new Reload();
      return;
    }
    if (was.nodeName === 'STYLE') {
      p.now.push(function () { if (live.textContent !== now.textContent) live.textContent = now.textContent; });
      return;
    }
    p.now.push(function () { attributes(was, now, live); });
    // A text: the words on screen may be the ones its writer left there,
    // in lines of their own the server never drew. They are put whole.
    if (was.hasAttribute('data-edit-text') && now.hasAttribute('data-edit-text')) {
      if (was.innerHTML !== now.innerHTML) p.now.push(function () {
        if (live.hasAttribute('contenteditable')) return;
        while (live.firstChild) live.removeChild(live.firstChild);
        [].forEach.call(now.childNodes, function (node) { live.appendChild(document.importNode(node, true)); });
      });
      return;
    }
    var olds = [].slice.call(was.childNodes), news = [].slice.call(now.childNodes), lives = pairs(was, live);
    if (!lives) {
      // What is on screen no longer follows the server here: this part is
      // drawn again whole.
      if (alive(was) || alive(now)) throw new Reload();
      p.now.push(function () {
        var kids = news.map(function (node) { return fresh(node, p); });
        while (live.firstChild) live.removeChild(live.firstChild);
        kids.forEach(function (kid) { live.appendChild(kid); });
      });
      return;
    }
    var alike = olds.length === news.length && olds.every(function (old, i) {
      return old.nodeType === news[i].nodeType && old.nodeName === news[i].nodeName && key(old) === key(news[i]);
    });
    if (alike) {
      olds.forEach(function (old, i) { plan(old, news[i], lives[i], p); });
      return;
    }
    // A list that gained, lost or moved some: those that stay keep their
    // place on screen, by their name or for being the same.
    var free = olds.map(function (_, i) { return i; });
    function take(test) {
      for (var k = 0; k < free.length; k++) if (test(olds[free[k]])) return free.splice(k, 1)[0];
      return -1;
    }
    var chosen = news.map(function (node) {
      var name = key(node);
      return name ? take(function (old) { return key(old) === name && old.nodeName === node.nodeName; })
        : take(function (old) { return old.isEqualNode(node); });
    });
    news.forEach(function (node, i) {
      if (chosen[i] >= 0 || key(node)) return;
      chosen[i] = take(function (old) {
        return old.nodeType === node.nodeType && old.nodeName === node.nodeName && !key(old) &&
          (old.nodeType !== 1 || (old.getAttribute('class') || '').split(' ')[0] === (node.getAttribute('class') || '').split(' ')[0]);
      });
    });
    var kids = news.map(function (node, i) {
      if (chosen[i] < 0) return fresh(node, p);
      plan(olds[chosen[i]], node, lives[chosen[i]], p);
      return lives[chosen[i]];
    });
    p.now.push(function () {
      free.forEach(function (i) { lives[i].remove(); });
      var at = live.firstChild;
      kids.forEach(function (kid) {
        while (at && at !== kid && own(at)) at = at.nextSibling;
        if (at === kid) { at = at.nextSibling; return; }
        live.insertBefore(kid, at);
      });
    });
  }
  window.vbDraftPatch = function (before, after) {
    try {
      var was = shown && shownHtml === before ? shown : parse(before), now = parse(after);
      var p = { now: [], after: [] };
      plan(was.head, now.head, document.head, p);
      plan(was.body, now.body, document.body, p);
      p.now.forEach(function (act) { act(); });
      p.after.forEach(function (act) { act(); });
      shown = now;
      shownHtml = after;
      dispatchEvent(new Event('vb-patched'));
      return true;
    } catch (error) {
      shown = shownHtml = null;
      if (!(error instanceof Reload)) console.warn('vbDraftPatch', error && error.message);
      return false;
    }
  };
  // The same, told only what is different: the first `start` letters of the
  // drawing on screen and its last `tail` ones stay, with `middle` between.
  // Null when the page does not keep that drawing (it has not been changed
  // yet, or it is another one).
  window.vbDraftPatchAt = function (start, tail, middle, length) {
    if (shownHtml === null || shownHtml.length !== length) return null;
    return window.vbDraftPatch(shownHtml,
      shownHtml.slice(0, start) + middle + shownHtml.slice(length - tail));
  };
})();
''';
