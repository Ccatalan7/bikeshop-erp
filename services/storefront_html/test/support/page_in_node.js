// A visitor of the store in Node: a page's real HTML, its own scripts over it
// and what the browser keeps from one page to the next (localStorage and
// sessionStorage). It draws nothing and measures nothing: it is for what a
// page decides, writes and asks, where a browser would be too much.
//
//   const visitor = new Visitor({ userAgent, local, session });
//   const page = await visitor.open(url, { html, scripts, answer });
//   page.find('[data-act=google]').click();
//   await page.until(() => page.left);          // { how: 'assign', url }
'use strict';
const vm = require('node:vm');

const VOID = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr']);
const RAW = new Set(['script', 'style', 'textarea', 'title', 'noscript']);
const NAMED = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0' };

function decode(text) {
  return text.replace(/&(?:#(\d+)|#x([0-9a-f]+)|([a-z]+));/gi, (whole, dec, hex, name) => (
    dec ? String.fromCodePoint(Number(dec)) : hex ? String.fromCodePoint(parseInt(hex, 16)) : NAMED[name.toLowerCase()] ?? whole));
}

// ---- the tree -------------------------------------------------------------

class Element {
  constructor(tag, attributes = {}) {
    this.tag = tag.toLowerCase();
    this.tagName = tag.toUpperCase();
    this.attributes = attributes;
    this.nodes = []; // elements and texts
    this.parentNode = null;
    this.handlers = {};
    this.style = { setProperty() {} };
    this.offsetWidth = 0;
    const own = this;
    this.dataset = new Proxy({}, {
      get: (_, key) => own.attributes[dataName(key)],
      set: (_, key, value) => { own.attributes[dataName(key)] = String(value); return true; },
      has: (_, key) => dataName(key) in own.attributes,
      deleteProperty: (_, key) => { delete own.attributes[dataName(key)]; return true; },
    });
    this.classList = {
      list: () => (own.attributes.class ?? '').split(/\s+/).filter(Boolean),
      contains: (name) => own.classList.list().includes(name),
      add: (name) => own.classList.toggle(name, true),
      remove: (name) => own.classList.toggle(name, false),
      toggle: (name, on = !own.classList.contains(name)) => {
        own.attributes.class = [...own.classList.list().filter((each) => each !== name), ...(on ? [name] : [])].join(' ');
        return on;
      },
    };
  }

  get children() { return this.nodes.filter((node) => node instanceof Element); }
  get nextElementSibling() { const beside = this.parentNode?.children ?? []; return beside[beside.indexOf(this) + 1] ?? null; }
  get document() { let top = this; while (top.parentNode) top = top.parentNode; return top.owner ?? null; }

  getAttribute(name) { return this.attributes[name] ?? null; }
  setAttribute(name, value) { this.attributes[name] = String(value); }
  removeAttribute(name) { delete this.attributes[name]; }
  hasAttribute(name) { return name in this.attributes; }

  appendChild(child) {
    if (child.parentNode) child.parentNode.removeChild(child);
    child.parentNode = this;
    this.nodes.push(child);
    // A list with nothing picked takes its first option, as a browser does.
    if (this.tag === 'select' && this.picked === undefined) this.picked = 0;
    return child;
  }
  removeChild(child) { this.nodes = this.nodes.filter((node) => node !== child); child.parentNode = null; return child; }

  get textContent() { return this.nodes.map((node) => (node instanceof Element ? node.textContent : node)).join(''); }
  set textContent(text) { this.nodes = [String(text)]; }
  set innerHTML(html) {
    this.nodes = [];
    this.picked = undefined;
    for (const node of parse(html)) { if (node instanceof Element) this.appendChild(node); else this.nodes.push(node); }
  }

  get id() { return this.attributes.id ?? ''; }
  set id(value) { this.attributes.id = String(value); }
  get className() { return this.attributes.class ?? ''; }
  set className(value) { this.attributes.class = String(value); }
  get name() { return this.attributes.name ?? ''; }
  get type() { return this.attributes.type ?? ''; }
  set type(value) { this.attributes.type = String(value); }
  get offsetParent() { return this.shown ? this.parentNode : null; }

  // Whether nothing above it is `hidden` (styles are not read).
  get shown() { for (let at = this; at; at = at.parentNode) if (at.hidden) return false; return true; }

  get checked() { return this.isChecked ?? 'checked' in this.attributes; }
  set checked(on) {
    if (on && this.type === 'radio' && this.name) {
      let top = this; while (top.parentNode) top = top.parentNode;
      for (const other of select(top, `input[name="${this.name}"]`)) other.isChecked = false;
    }
    this.isChecked = !!on;
  }

  get options() { return this.children.filter((child) => child.tag === 'option'); }
  get selectedIndex() { return this.options.length ? this.picked ?? 0 : -1; }
  set selectedIndex(index) { this.picked = index; }
  get value() {
    if (this.tag === 'select') return this.options[this.selectedIndex]?.value ?? '';
    if (this.written !== undefined) return this.written;
    if (this.tag === 'textarea' || this.tag === 'option') return this.attributes.value ?? this.textContent;
    return this.attributes.value ?? (this.type === 'radio' || this.type === 'checkbox' ? 'on' : '');
  }
  set value(value) {
    if (this.tag === 'select') this.picked = this.options.findIndex((option) => option.value === String(value));
    else if (this.tag === 'option') this.attributes.value = String(value);
    else this.written = String(value);
  }

  querySelector(selector) { return select(this, selector)[0] ?? null; }
  querySelectorAll(selector) { return select(this, selector); }
  matches(selector) { return matches(this, selector); }
  closest(selector) { for (let at = this; at; at = at.parentNode) if (matches(at, selector)) return at; return null; }
  contains(other) { for (let at = other; at; at = at.parentNode) if (at === this) return true; return false; }

  addEventListener(type, run) { (this.handlers[type] ??= []).push(run); }
  removeEventListener(type, run) { this.handlers[type] = (this.handlers[type] ?? []).filter((each) => each !== run); }
  // Fires [type] here and up to the window, as a browser bubbles it.
  fire(type, more = {}) {
    const event = { type, target: this, defaultPrevented: false, preventDefault() { this.defaultPrevented = true; }, stopPropagation() {}, ...more };
    for (let at = this; at; at = at.parentNode) for (const run of [...(at.handlers[type] ?? [])]) run.call(at, event);
    const document = this.document;
    for (const run of [...(document?.handlers[type] ?? []), ...(document?.window.handlers[type] ?? [])]) run(event);
    return event;
  }
  // A visitor's click: nothing on what is hidden or disabled.
  click() {
    if (!this.shown) throw new Error('the visitor does not see it');
    if (this.disabled) return;
    if (this.type === 'checkbox' || this.type === 'radio') { this.checked = this.type === 'radio' || !this.checked; this.fire('change'); return; }
    this.fire('click');
  }
  // What a visitor writes in a field.
  write(value) { this.value = value; this.fire('input'); this.fire('change'); }

  focus() { this.document.activeElement = this; }
  blur() { const document = this.document; if (document.activeElement === this) document.activeElement = document.body; }
  showModal() { this.open = true; }
  close() { this.open = false; }
}
for (const flag of ['hidden', 'disabled', 'open']) {
  Object.defineProperty(Element.prototype, flag, {
    get() { return flag in this.attributes; },
    set(on) { if (on) this.attributes[flag] = ''; else delete this.attributes[flag]; },
  });
}

const dataName = (key) => 'data-' + String(key).replace(/[A-Z]/g, (letter) => '-' + letter.toLowerCase());

// The nodes of [html]. The store's pages are written well-formed by Jaspr,
// so there is nothing to repair.
function parse(html) {
  const top = new Element('top');
  let at = top;
  const token = /<!--[\s\S]*?-->|<![^>]*>|<\/([a-z][\w-]*)\s*>|<([a-z][\w-]*)((?:\s+[^\s=>/]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'>]+))?)*)\s*(\/?)>|[^<]+|</gi;
  for (let found = token.exec(html); found; found = token.exec(html)) {
    const [whole, closes, opens, written, alone] = found;
    if (whole.startsWith('<!')) continue;
    if (closes) { if (at.parentNode && at.tag === closes.toLowerCase()) at = at.parentNode; continue; }
    if (!opens) { at.nodes.push(decode(whole)); continue; }
    const attributes = {};
    for (const each of written.matchAll(/([^\s=>/]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/g)) {
      attributes[each[1].toLowerCase()] = decode(each[2] ?? each[3] ?? each[4] ?? '');
    }
    const element = new Element(opens, attributes);
    at.appendChild(element);
    if (RAW.has(element.tag)) {
      const end = html.toLowerCase().indexOf(`</${element.tag}`, token.lastIndex);
      element.nodes.push(element.tag === 'textarea' || element.tag === 'title' ? decode(html.slice(token.lastIndex, end)) : html.slice(token.lastIndex, end));
      token.lastIndex = html.indexOf('>', end) + 1;
    } else if (!VOID.has(element.tag) && !alone) at = element;
  }
  for (const node of top.nodes) if (node instanceof Element) node.parentNode = null;
  return top.nodes;
}

// ---- selectors --------------------------------------------------------------

const PART = /([a-z][\w-]*|\*)|#([\w-]+)|\.([\w-]+)|\[([\w-]+)(?:([~*^$]?=)(?:"([^"]*)"|'([^']*)'|([^\]]*)))?\]|:(checked)|:not\(((?:[^()]|\([^)]*\))*)\)/gi;
const HOW = {
  '=': (value, wanted) => value === wanted,
  '~=': (value, wanted) => value.split(/\s+/).includes(wanted),
  '*=': (value, wanted) => value.includes(wanted),
  '^=': (value, wanted) => value.startsWith(wanted),
  '$=': (value, wanted) => value.endsWith(wanted),
};
const compiled = new Map();

// A selector list as lists of steps, each with its tests and what joins it to
// the one before (` ` or `>`). A selector it does not know fails here instead
// of finding nothing.
function compile(list) {
  if (compiled.has(list)) return compiled.get(list);
  const selectors = list.split(/,(?![^[(]*[\])])/).map((selector) => {
    const steps = [];
    for (const [, join, compound] of selector.trim().matchAll(/(^|\s*>\s*|\s+)((?:\[[^\]]*\]|\([^)]*\)|[^\s>[(])+)/g)) {
      const tests = [];
      const rest = compound.replace(PART, (_, tag, id, name, attribute, how, a, b, c, checked, not) => {
        const wanted = a ?? b ?? c;
        if (tag) tests.push((el) => tag === '*' || el.tag === tag.toLowerCase());
        else if (id) tests.push((el) => el.id === id);
        else if (name) tests.push((el) => el.classList.contains(name));
        else if (attribute && !how) tests.push((el) => attribute in el.attributes);
        else if (attribute) tests.push((el) => attribute in el.attributes && HOW[how](el.attributes[attribute], wanted));
        else if (checked) tests.push((el) => el.checked);
        else tests.push((el) => !matches(el, not));
        return '';
      });
      if (rest) throw new Error(`selector not known here: ${list}`);
      steps.push({ child: join.includes('>'), tests });
    }
    return steps;
  });
  compiled.set(list, selectors);
  return selectors;
}

function matches(element, list) {
  const fits = (el, steps, index) => {
    if (!steps[index].tests.every((test) => test(el))) return false;
    if (index === 0) return true;
    for (let up = el.parentNode; up; up = up.parentNode) {
      if (fits(up, steps, index - 1)) return true;
      if (steps[index].child) return false;
    }
    return false;
  };
  return compile(list).some((steps) => fits(element, steps, steps.length - 1));
}

function select(top, list) {
  const found = [];
  const walk = (element) => { for (const child of element.children) { if (matches(child, list)) found.push(child); walk(child); } };
  walk(top);
  return found;
}

// ---- the visitor ------------------------------------------------------------

function storage(initial = {}) {
  const values = new Map(Object.entries(initial));
  return {
    getItem: (key) => values.get(key) ?? null,
    setItem: (key, value) => { values.set(key, String(value)); },
    removeItem: (key) => { values.delete(key); },
    get all() { return Object.fromEntries(values); },
  };
}

class Visitor {
  constructor({ userAgent = '', local = {}, session = {} } = {}) {
    this.userAgent = userAgent;
    this.local = storage(local);
    this.session = storage(session);
  }

  // Opens [url]: [html] is the page as the server sends it, [scripts] its
  // scripts in order and [answer] what the network says, `(request) =>
  // ({ status, body })` or a thrown error for no connection. [hurry] divides
  // every wait.
  async open(url, { html, scripts, answer = () => ({ status: 404 }), hurry = 1 }) {
    const page = new Page(this, url, html, answer, hurry);
    for (const script of scripts) vm.runInContext(script, page.window);
    await page.settle();
    return page;
  }
}

class Page {
  constructor(visitor, url, html, answer, hurry) {
    this.asked = [];
    this.left = null;
    this.measured = [];
    const page = this;
    const at = new URL(url);
    const top = parse(html).find((node) => node instanceof Element && node.tag === 'html');
    const body = top.children.find((node) => node.tag === 'body');
    // The page's own part: its header and menus have scripts of their own.
    const main = select(body, 'main')[0];
    body.nodes = [];
    body.appendChild(main);
    const window = { handlers: {} };
    this.window = window;
    const document = {
      window, handlers: {}, body, documentElement: top, head: new Element('head'), activeElement: body, readyState: 'complete', visibilityState: 'visible', title: '',
      createElement: (tag) => new Element(tag),
      getElementById: (id) => select(top, `[id="${id}"]`)[0] ?? null,
      querySelector: (selector) => select(top, selector)[0] ?? null,
      querySelectorAll: (selector) => select(top, selector),
      get images() { return select(top, 'img'); },
      addEventListener(type, run) { (this.handlers[type] ??= []).push(run); },
    };
    top.owner = document;
    const go = (how) => (to) => { page.left ??= { how, url: new URL(to, page.location.href).href }; };
    this.location = {
      get href() { return at.href; }, get origin() { return at.origin; }, get pathname() { return at.pathname; }, get search() { return at.search; }, get hash() { return at.hash; },
      assign: go('assign'), replace: go('replace'),
    };
    const wait = (run, ms) => setTimeout(run, (ms || 0) / hurry).unref();
    Object.assign(window, {
      window, document, location: this.location,
      history: { state: null, replaceState: (_, __, to) => { at.href = new URL(to, at.href).href; } },
      navigator: { userAgent: visitor.userAgent, locks: { request: (_, ...more) => Promise.resolve().then(more.at(-1)) } },
      localStorage: visitor.local, sessionStorage: visitor.session,
      addEventListener: (type, run) => { (window.handlers[type] ??= []).push(run); },
      removeEventListener: (type, run) => { window.handlers[type] = (window.handlers[type] ?? []).filter((each) => each !== run); },
      matchMedia: () => ({ matches: false, addEventListener() {}, addListener() {} }),
      requestAnimationFrame: (run) => wait(run, 0),
      performance, crypto, URL, URLSearchParams, TextEncoder, AbortController, atob, btoa, console,
      setTimeout: wait, clearTimeout,
      // What the head lets a page measure, kept here instead of sent.
      vinabikeMeasurementAllowed: true,
      gtag: (_, name, more) => page.measured.push([name, more]),
      async fetch(to, { method = 'GET', headers = {}, body: sent } = {}) {
        const target = new URL(to, at.href);
        const request = {
          method, path: target.pathname + target.search, host: target.host,
          token: String(headers.authorization ?? '').replace(/^Bearer /, ''), body: sent ? JSON.parse(sent) : null,
        };
        page.asked.push(request);
        const { status = 200, body: said = null } = await answer(request);
        const text = said === null ? '' : JSON.stringify(said);
        return { ok: status >= 200 && status < 300, status, text: async () => text, json: async () => JSON.parse(text) };
      },
    });
    vm.createContext(window);
  }

  find(selector) {
    const found = this.window.document.querySelector(selector);
    if (!found) throw new Error(`not in the page: ${selector}`);
    return found;
  }
  // The page comes back from the browser's memory (or shows for the first
  // time).
  comesBack() { for (const run of this.window.handlers.pageshow ?? []) run({ type: 'pageshow', persisted: true }); return this.settle(); }

  async until(ready, what = 'the page') {
    for (let tries = 0; tries < 600; tries++) {
      if (ready()) return;
      await new Promise((resolve) => { setTimeout(resolve, 5); });
    }
    throw new Error(`${what}: it never came`);
  }
  // Until the page has nothing left to ask.
  async settle() {
    for (let quiet = 0, asked = -1; quiet < 4;) {
      await new Promise((resolve) => { setTimeout(resolve, 5); });
      if (asked === this.asked.length) quiet++; else { quiet = 0; asked = this.asked.length; }
    }
  }
}

module.exports = { Visitor };
