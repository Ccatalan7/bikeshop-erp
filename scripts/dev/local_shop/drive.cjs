// Recorre el ERP web `--local` con el taller inventado de up.py: toca por texto,
// saca fotos y muestra las llamadas. Ninguna petición sale del equipo.
//
//   node scripts/dev/local_shop/drive.cjs '{"route":"/taller/pegas"}' \
//     '[["tap","Hoy",{"exact":true}],["shot","hoy"],["read","Falta"]]'
//
// Opciones: route, width, height, touch, dark. Pasos: tap, type, key, click, wheel,
// wait, back, forward, shot, read. «back» y «forward» son los del navegador (y el
// gesto de volver del iPhone). Las fotos quedan en .tmp/local_shop/shots/.
const fs = require('fs'), path = require('path');
const ROOT = path.resolve(__dirname, '../../..'), OUT = path.join(ROOT, '.tmp/local_shop'), SHOTS = path.join(OUT, 'shots');
const { chromium } = require(path.join(ROOT, 'node_modules/playwright'));
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': '*' };

async function open({ route = '/', width = 1440, height = 900, touch = false, dark = false } = {}) {
  const session = JSON.parse(fs.readFileSync(path.join(OUT, 'session.json')));
  fs.mkdirSync(SHOTS, { recursive: true });
  const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 2, hasTouch: touch, isMobile: touch, locale: 'es-CL', timezoneId: 'America/Santiago' });
  await context.addInitScript(([s, night]) => {
    localStorage.setItem('sb-127-auth-token', JSON.stringify(s));
    if (night && !localStorage.getItem('flutter.theme_mode')) localStorage.setItem('flutter.theme_mode', JSON.stringify('dark'));
  }, [session, dark]);
  const page = await context.newPage(), calls = [], failures = [];
  page.on('pageerror', (e) => failures.push('error ' + e.message.slice(0, 200)));
  // Tiempo real: se contesta la suscripción y nunca llega nada.
  await page.routeWebSocket(/realtime\/v1\/websocket/, (ws) => ws.onMessage((raw) => {
    try {
      const m = JSON.parse(raw), list = Array.isArray(m), [join, ref, topic, event] = list ? m : [m.join_ref, m.ref, m.topic, m.event];
      if (!['phx_join', 'heartbeat', 'phx_leave', 'access_token'].includes(event)) return;
      const payload = { status: 'ok', response: { postgres_changes: [] } };
      ws.send(JSON.stringify(list ? [join, ref, topic, 'phx_reply', payload] : { topic, event: 'phx_reply', payload, ref, join_ref: join }));
    } catch (_) { /* un mensaje que no es del canal */ }
  }));
  // Los datos van al REST de up.py; sesión y archivos se contestan aquí.
  await page.route('http://127.0.0.1:54321/**', async (r) => {
    const q = r.request(), url = new URL(q.url());
    if (q.method() === 'OPTIONS') return r.fulfill({ status: 204, headers: CORS });
    if (url.pathname.startsWith('/rest/v1/')) {
      const headers = { ...q.headers(), authorization: 'Bearer ' + session.access_token };
      delete headers.host; delete headers['accept-encoding'];
      const name = url.pathname.slice(9);
      const res = await fetch('http://127.0.0.1:54399/' + name + url.search, { method: q.method(), headers, body: ['GET', 'HEAD'].includes(q.method()) ? undefined : q.postData() ?? undefined });
      const body = Buffer.from(await res.arrayBuffer());
      if (q.method() !== 'GET') calls.push(`${q.method()} ${name} ${res.status}`);
      if (res.status >= 400) failures.push(`${res.status} ${name} ${body.toString().slice(0, 160)}`);
      const out = { ...CORS };
      for (const k of ['content-type', 'content-range', 'preference-applied']) if (res.headers.get(k)) out[k] = res.headers.get(k);
      return r.fulfill({ status: res.status, headers: out, body });
    }
    if (url.pathname.startsWith('/auth/v1/user')) return r.fulfill({ status: 200, headers: CORS, json: session.user });
    if (url.pathname.startsWith('/auth/v1/token')) return r.fulfill({ status: 200, headers: CORS, json: session });
    if (url.pathname.startsWith('/storage/v1/object/list')) return r.fulfill({ status: 200, headers: CORS, json: [] });
    return r.fulfill({ status: 404, headers: CORS, json: { message: 'fuera del recorrido' } });
  });
  await page.goto('http://localhost:54334' + route, { waitUntil: 'domcontentloaded' });
  // Flutter entrega la semántica (el texto que se toca y se lee) al pedírsela.
  const gate = page.locator('flt-semantics-placeholder');
  await gate.waitFor({ state: 'attached', timeout: 90000 }); await page.waitForTimeout(6000);
  await gate.evaluate((e) => e.click()).catch(() => {}); await page.waitForTimeout(3000);
  const nodes = () => page.evaluate(() => [...document.querySelectorAll('[id^="flt-semantic-node"]')].map((n) => {
    const b = n.getBoundingClientRect();
    return { text: (n.getAttribute('aria-label') || n.innerText || '').trim(), leaf: !n.querySelector('[id^="flt-semantic-node"]'), x: b.left, y: b.top, w: b.width, h: b.height };
  }).filter((n) => n.text && n.w > 4 && n.h > 4));
  // El más chico que contiene el texto: el botón y no la tarjeta que lo envuelve.
  const tap = async (text, { exact = false, index = 0, wait = 900 } = {}) => {
    const hit = (await nodes()).filter((n) => (exact ? n.text === text : n.text.includes(text))).sort((a, b) => a.w * a.h - b.w * b.h)[index];
    if (!hit) throw new Error(`no encontré «${text}»`);
    const [x, y] = [hit.x + hit.w / 2, hit.y + hit.h / 2];
    await (touch ? page.touchscreen.tap(x, y) : page.mouse.click(x, y)); await page.waitForTimeout(wait);
  };
  const shot = async (name) => { await page.waitForTimeout(500); await page.screenshot({ path: path.join(SHOTS, name + '.png') }); console.log('foto', path.join(SHOTS, name + '.png')); };
  return { browser, page, tap, shot, nodes, calls, failures };
}

async function main() {
  const options = JSON.parse(process.argv[2] || '{}'), steps = JSON.parse(process.argv[3] || '[]');
  const v = await open(options);
  try {
    for (const [what, a, b] of steps) {
      if (what === 'tap') await v.tap(a, b);
      else if (what === 'shot') await v.shot(a);
      else if (what === 'wait') await v.page.waitForTimeout(a);
      else if (what === 'type') { await v.page.keyboard.type(a, { delay: 25 }); await v.page.waitForTimeout(700); }
      else if (what === 'key') { await v.page.keyboard.press(a); await v.page.waitForTimeout(500); }
      else if (what === 'click') { await (options.touch ? v.page.touchscreen.tap(a, b) : v.page.mouse.click(a, b)); await v.page.waitForTimeout(900); }
      else if (what === 'wheel') { await v.page.mouse.wheel(0, a); await v.page.waitForTimeout(700); }
      else if (what === 'back' || what === 'forward') {
        await v.page.evaluate((by) => history.go(by), what === 'back' ? -1 : 1);
        await v.page.waitForTimeout(a ?? 1500);
        console.log(what, new URL(v.page.url()).pathname);
      }
      else if (what === 'read') console.log((await v.nodes()).filter((n) => n.leaf && (!a || new RegExp(a, 'i').test(n.text))).map((n) => `${Math.round(n.x)},${Math.round(n.y)} ${Math.round(n.w)}x${Math.round(n.h)} ${n.text.replace(/\n/g, ' / ').slice(0, 120)}`).join('\n'));
      else throw new Error(`paso desconocido: ${what}`);
    }
  } catch (e) { console.error('ERROR', e.message); process.exitCode = 1; await v.shot('error').catch(() => {}); }
  if (v.calls.length) console.log('llamadas', v.calls.slice(-12).join(' | '));
  if (v.failures.length) console.log('fallas', [...new Set(v.failures)].slice(0, 8).join('\n'));
  await v.browser.close();
}
module.exports = { open };
if (require.main === module) main().catch((e) => { console.error('ERROR', e.message); process.exit(1); });
