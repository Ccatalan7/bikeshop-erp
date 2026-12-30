// Cuánto baja y cuánto tarda el ERP web en mostrar su primera pantalla en un teléfono.
//
//   node scripts/dev/web_first_load.cjs https://project-vinabike.web.app
//   node scripts/dev/web_first_load.cjs <la de antes> <la nueva> --red 4g --veces 3
//   node scripts/dev/web_first_load.cjs <compilación --local> --ruta /dashboard --sesion .tmp/local_shop/session.json
//
// Con el mismo navegador hace tres visitas: la primera, la segunda y la que sigue a publicarse
// otra versión (sólo con una carpeta: ahí la sirve esta herramienta, comprimida y con los
// encabezados de firebase.json). «A la vista» es el primer cuadro que ya se parece al final;
// procesador a un cuarto, como un teléfono modesto. Dos compilaciones se comparan en la misma
// corrida, que las alterna: con el Mac cargado, los segundos de una misma página van de 10 a 31.
//
// --red: lento (el «Slow 4G» de Chrome y PageSpeed: 1,4 Mbps y 560 ms por pedido), 4g (9 Mbps y
// 85 ms) o libre. --sesion: la de local_shop (up.py); sus datos no pasan por el freno de red.
// --lecturas: ahora sí pagan el viaje, contesta también el canal en vivo y al final dice qué se
// leyó, cuándo salió y llegó, y qué se pidió más de una vez.
// --fotos carpeta: cómo quedó cada visita.
const fs = require('fs'), path = require('path'), http = require('http'), zlib = require('zlib'), crypto = require('crypto'), util = require('util');
const ROOT = path.resolve(__dirname, '../..');
const { chromium } = require([ROOT, path.resolve(ROOT, '../../..')].map((r) => path.join(r, 'node_modules/playwright')).find(fs.existsSync) ?? 'playwright');

const args = process.argv.slice(2), targets = args.slice(0, [...args, '--'].findIndex((arg) => arg.startsWith('--')));
const option = (name, usual) => (args.includes('--' + name) ? args[args.indexOf('--' + name) + 1] : usual);
if (!targets.length) { console.error('falta la carpeta de la compilación o la dirección'); process.exit(2); }
const NETWORKS = {
  lento: { latency: 562.5, downloadThroughput: (1.6 * 1024 * 1024 / 8) * 0.9, uploadThroughput: (750 * 1024 / 8) * 0.9 },
  '4g': { latency: 85, downloadThroughput: 9e6 / 8, uploadThroughput: 3e6 / 8 },
  libre: null,
};
const network = option('red', 'lento'), route = option('ruta', '/login'), times = Number(option('veces', 1));
const traces = args.includes('--lecturas'), trip = traces ? { lento: 600, '4g': 150, libre: 60 }[option('red', 'lento')] : 0;
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const photos = option('fotos'), session = option('sesion') && JSON.parse(fs.readFileSync(option('sesion'))), cpu = Number(option('procesador', 4));
if (!(network in NETWORKS)) { console.error('--red: ' + Object.keys(NETWORKS).join(', ')); process.exit(2); }

/** La compilación como la entrega Firebase. `publish()` simula que salió otra versión. */
async function serve(root) {
  const site = JSON.parse(fs.readFileSync(path.join(ROOT, 'firebase.json'))).hosting.find((h) => h.target === 'erp');
  const rules = site.headers.flatMap((rule) => rule.headers.filter((h) => h.key === 'Cache-Control').map((h) => [rule.source, h.value]));
  const cacheOf = (url) => rules.findLast(([source]) => (source.startsWith('**/*') ? url.endsWith(source.slice(4)) : url === source))?.[1] ?? 'max-age=3600';
  const TYPES = { '.js': 'text/javascript', '.json': 'application/json', '.html': 'text/html', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.wasm': 'application/wasm' };
  const memory = new Map();
  // Con la calidad de Firebase (la 11: `main.dart.js` da lo mismo que publicado); toma medio
  // minuto, antes de abrir nada.
  const squeeze = util.promisify(zlib.brotliCompress);
  const load = async (file) => {
    const raw = fs.readFileSync(file), packed = /\.(js|json|html|ttf|otf|bin|wasm)$/.test(file);
    const tag = crypto.createHash('sha1').update(raw).digest('hex').slice(0, 12);
    memory.set(file, { packed, tag, body: packed ? await squeeze(raw) : raw });
  };
  await Promise.all(fs.readdirSync(root, { recursive: true }).map((name) => path.join(root, name))
    .filter((file) => fs.statSync(file).isFile() && !/canvaskit|\.(map|symbols)$/.test(file)).map(load));
  let version = 1;
  const server = http.createServer((request, answer) => {
    const url = decodeURIComponent(new URL(request.url, 'http://x').pathname);
    const file = path.extname(url) ? path.join(root, url) : path.join(root, 'index.html');
    if (!memory.has(file)) { answer.writeHead(404); return answer.end(); }
    const { body, tag, packed } = memory.get(file);
    const etag = `"${tag}${/\.(js|html)$/.test(file) ? '-' + version : ''}"`;
    const headers = { etag, 'cache-control': cacheOf(url), 'content-type': TYPES[path.extname(file)] ?? 'application/octet-stream', ...(packed ? { 'content-encoding': 'br' } : {}) };
    const same = request.headers['if-none-match'] === etag;
    answer.writeHead(same ? 304 : 200, same ? headers : { ...headers, 'content-length': body.length });
    answer.end(same ? undefined : body);
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return { url: `http://127.0.0.1:${server.address().port}`, publish: () => { version++; }, close: () => server.close() };
}

/**
 * La sesión inventada de local_shop: sus datos salen de su REST, sin freno de red. Se
 * contestan por DevTools y no con `route`, que le apaga al navegador lo que guarda: la segunda
 * visita volvía a bajar todo.
 */
async function answerData(devtools, session, reads, start) {
  const open = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': '*' };
  const reply = async ({ request: { url: address, method, headers, postData } }) => {
    const url = new URL(address), json = { ...open, 'content-type': 'application/json' };
    if (method === 'OPTIONS') return [204, open, ''];
    if (!url.pathname.startsWith('/rest/v1/')) return [200, json, JSON.stringify(url.pathname.endsWith('/user') ? session.user : session)];
    const sent = Object.fromEntries(Object.entries(headers).filter(([name]) => /^(accept|content-type|prefer|range|range-unit|accept-profile|content-profile)$/i.test(name)));
    const read = await fetch('http://127.0.0.1:54399/' + url.pathname.slice(9) + url.search, { method, headers: { ...sent, authorization: 'Bearer ' + session.access_token }, body: ['GET', 'HEAD'].includes(method) ? undefined : postData });
    const range = read.headers.get('content-range');
    return [read.status, { ...json, ...(range ? { 'content-range': range } : {}) }, Buffer.from(await read.arrayBuffer())];
  };
  devtools.on('Fetch.requestPaused', async (paused) => {
    const read = { name: paused.request.url.replace(/^.*\/v1\/(rpc\/)?|\?.*$/g, ''), left: Date.now() - start };
    if (paused.request.method !== 'OPTIONS') reads.push(read);
    const [status, headers, body] = await reply(paused).catch(() => [502, open, '']);
    if (paused.request.method !== 'OPTIONS') await wait(trip);
    read.arrived = Date.now() - start;
    devtools.send('Fetch.fulfillRequest', { requestId: paused.requestId, responseCode: status, responseHeaders: Object.entries(headers).map(([name, value]) => ({ name, value })), body: Buffer.from(body).toString('base64') }).catch(() => {});
  });
  await devtools.send('Fetch.enable', { patterns: [{ urlPattern: 'http://127.0.0.1:54321/*' }] });
}

/** El canal en vivo: deja entrar a cada uno, como Realtime. Al entrar, el ERP relee. */
const answerLive = (socket) => socket.onMessage(async (raw) => {
  const message = JSON.parse(raw), inList = Array.isArray(message);
  const [joined, ref, topic, event, payload] = inList ? message : [message.join_ref, message.ref, message.topic, message.event, message.payload];
  if (event !== 'phx_join' && event !== 'heartbeat') return;
  await wait(3 * trip);
  const changes = (payload?.config?.postgres_changes ?? []).map((change, index) => ({ ...change, id: index + 1 }));
  const reply = { status: 'ok', response: event === 'phx_join' ? { postgres_changes: changes } : {} };
  socket.send(JSON.stringify(inList ? [joined, ref, topic, 'phx_reply', reply] : { topic, event: 'phx_reply', payload: reply, ref, join_ref: joined }));
});

/** En qué fracción se distingue cada cuadro del último. */
const compare = (judge, frames) => judge.evaluate(async (all) => {
  const pixels = async (data) => {
    const image = new Image(); image.src = 'data:image/jpeg;base64,' + data; await image.decode();
    const canvas = Object.assign(document.createElement('canvas'), { width: 97, height: 211 });
    const paint = canvas.getContext('2d', { willReadFrequently: true });
    paint.drawImage(image, 0, 0, 97, 211);
    return paint.getImageData(0, 0, 97, 211).data;
  };
  const last = await pixels(all.at(-1).data), out = [];
  for (const { at, data } of all) {
    const now = await pixels(data); let far = 0;
    for (let i = 0; i < now.length; i += 4) if (Math.abs(now[i] - last[i]) + Math.abs(now[i + 1] - last[i + 1]) + Math.abs(now[i + 2] - last[i + 2]) > 60) far++;
    out.push([at, far / (now.length / 4)]);
  }
  return out;
}, frames);

async function visit(context, judge, address, photo) {
  const page = await context.newPage(), devtools = await context.newCDPSession(page);
  await devtools.send('Network.enable');
  if (NETWORKS[network]) await devtools.send('Network.emulateNetworkConditions', { offline: false, ...NETWORKS[network] });
  await devtools.send('Emulation.setCPUThrottlingRate', { rate: cpu });
  const files = new Map(), frames = [], reads = [], start = Date.now(); let quietSince = start;
  if (session) await answerData(devtools, session, reads, start);
  devtools.on('Network.responseReceived', (e) => { if (/^http/.test(e.response.url) && !e.response.url.startsWith('http://127.0.0.1:54321')) files.set(e.requestId, { url: e.response.url, bytes: 0 }); });
  devtools.on('Network.loadingFinished', (e) => { const file = files.get(e.requestId); if (file) { quietSince = Date.now(); Object.assign(file, { bytes: e.encodedDataLength, at: quietSince - start }); } });
  devtools.on('Page.screencastFrame', (e) => { quietSince = Date.now(); frames.push({ at: quietSince - start, data: e.data }); devtools.send('Page.screencastFrameAck', { sessionId: e.sessionId }).catch(() => {}); });
  await devtools.send('Page.startScreencast', { format: 'jpeg', quality: 50, maxWidth: 195, maxHeight: 422, everyNthFrame: 1 });
  await page.goto(address, { waitUntil: 'commit', timeout: 180000 });
  await page.locator('flutter-view, flt-glass-pane').first().waitFor({ state: 'attached', timeout: 180000 });
  while (Date.now() - quietSince < 6000 && Date.now() - start < 170000) await page.waitForTimeout(300);
  if (photo) { fs.mkdirSync(path.dirname(photo), { recursive: true }); await page.screenshot({ path: photo }); }
  await devtools.send('Page.stopScreencast').catch(() => {});
  const likeness = await compare(judge, frames);
  let visible = likeness.at(-1)[0];
  for (let i = likeness.length - 1; i >= 0 && likeness[i][1] <= 0.06; i--) visible = likeness[i][0];
  await page.close();
  const all = [...files.values()], mb = (list) => list.reduce((sum, file) => sum + file.bytes, 0) / 1e6;
  const needed = all.filter((file) => file.at <= visible);
  return { segundos: visible / 1000, antes: mb(needed), programa: mb(needed.filter((f) => /main\.dart\.js/.test(f.url))), MB: mb(all), archivos: needed.length, reads };
}

(async () => {
  const sites = [];
  for (const target of targets) sites.push({ target, seen: {}, ...(/^https?:/.test(target) ? { url: target.replace(/\/$/, '') } : await serve(path.resolve(target))) });
  for (let turn = 1; turn <= times; turn++) {
    for (const [index, { url, seen, publish }] of sites.entries()) {
      const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
      const context = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, hasTouch: true, isMobile: true, locale: 'es-CL', timezoneId: 'America/Santiago' });
      const judge = await browser.newPage();
      if (session) {
        await context.addInitScript((s) => localStorage.setItem('sb-127-auth-token', JSON.stringify(s)), session);
        await context.routeWebSocket(/realtime\/v1\/websocket/, traces ? answerLive : (socket) => socket.onMessage(() => {}));
      }
      for (const which of ['primera vez', 'segunda vez', ...(publish ? ['versión nueva'] : [])]) {
        if (which === 'versión nueva') publish();
        const photo = photos && path.join(photos, `${index + 1}-${which.replace(/\s/g, '-')}-${turn}.png`);
        (seen[which] ??= []).push(await visit(context, judge, url + route, photo));
      }
      await browser.close();
    }
  }
  const middle = (list) => [...list].sort((a, b) => a - b)[Math.floor(list.length / 2)];
  const number = (n, digits) => n.toFixed(digits).replace('.', ',');
  console.log(`${route} · red ${network} · ${times} ${times === 1 ? 'vez' : 'veces, la del medio'}`);
  for (const { target, seen, close } of sites) {
    console.log(target);
    for (const [which, visits] of Object.entries(seen)) {
      const [seconds, before, program, files, mb] = ['segundos', 'antes', 'programa', 'archivos', 'MB'].map((key) => middle(visits.map((v) => v[key])));
      console.log(`  ${which.padEnd(14)} a la vista ${number(seconds, 1)} s (${visits.map((v) => number(v.segundos, 1)).join(' · ')}) · hasta ahí baja ${number(before, 2)} MB en ${files} archivos, ${number(program, 2)} del programa · con lo que llega después, ${number(mb, 2)}`);
    }
    if (traces) {
      const { reads } = seen['segunda vez'].at(-1), names = reads.map((read) => read.name);
      const at = (ms) => (ms === undefined ? '—' : number(ms / 1000, 2)).padStart(6);
      console.log(`  lo que leyó la segunda vez (${reads.length}): sale → llega`);
      for (const [index, { name, left, arrived }] of reads.entries()) {
        const times = names.filter((other) => other === name).length;
        console.log(`  ${at(left)} → ${at(arrived)}  ${name}${times > 1 ? `  · ${names.slice(0, index + 1).filter((other) => other === name).length} de ${times}` : ''}`);
      }
    }
    close?.();
  }
})().catch((error) => { console.error(String(error).slice(0, 500)); process.exit(1); });
