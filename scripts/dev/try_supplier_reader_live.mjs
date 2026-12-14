#!/usr/bin/env node
// Lee la tienda de un proveedor de verdad, con la sesion del taller, desde la
// app de prueba abierta (`scripts/dev/native_session.sh`), y muestra lo que el
// asistente recibiria.
//
//   node scripts/dev/try_supplier_reader_live.mjs <id del proveedor> <https://sitio> "<busqueda>" ["<otra>"]
//
// Para que sirve: probar un cambio del lector contra TODOS los proveedores con
// cuenta antes de publicarlo. Usa el lector de este checkout, no el que la app
// trae adentro: un asset no entra por reload, y reiniciarla le cambia la
// pantalla a quien la este mirando. Los cambios de Dart si entran con
// `native_session.sh reload`.
//
// El sitio es el de la cuenta, que no siempre es el de la ficha (un mayorista
// tiene otro). No usa ni pide la clave: si la sesion vencio, dice que falta
// iniciar sesion. No anota nada en la base ni gasta modelo.
//
// Los otros nombres de la pieza van despues de un «=», como los manda el
// servidor: "cassette 11v=piñon 11v,pinon 11v".
//
// Una busqueda por vez y sin repetir en fila contra el mismo sitio.
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const [supplierId, origin, ...queries] = process.argv.slice(2);
const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
if (!uuid.test(supplierId ?? '') || !/^https:\/\/[a-z0-9.-]+$/i.test(origin ?? '') ||
    queries.length === 0 || queries.some((query) => /['"$\\\n]/.test(query))) {
  console.error('uso: node scripts/dev/try_supplier_reader_live.mjs <id del proveedor> <https://sitio> "<busqueda>" ...');
  process.exit(64);
}

// El compilador de la sesion lee la expresion hasta el primer salto de linea:
// el archivo viaja con una marca en su lugar.
const NEWLINE = '¶';
function literal(asset) {
  const text = readFileSync(resolve(root, 'assets/browser', asset), 'utf8');
  if (text.includes("'''") || text.includes(NEWLINE)) throw new Error(`${asset} no cabe en un literal`);
  return `r'''${text.replaceAll('\n', NEWLINE)}'''.replaceAll('${NEWLINE}', '\\n')`;
}

// «cassette 11v=piñon 11v» → ('cassette 11v', <String>['piñon 11v'])
function asked(argument) {
  const [query, names = ''] = argument.split('=');
  const others = names.split(',').map((name) => name.trim()).filter(Boolean);
  return `('${query.trim()}', <String>[${others.map((name) => `'${name}'`).join(', ')}])`;
}

// Con el proceso: dos corridas a la vez no comparten la marca.
const mark = `LECTOR-${Date.now().toString(36)}-${process.pid.toString(36)}`;
const expression = `(() async {
  final sources = <String, String>{
    'supplier_store_reader.js': ${literal('supplier_store_reader.js')},
    'supplier_portal_probe.js': ${literal('supplier_portal_probe.js')},
  };
  try {
    final supplier = await Supabase.instance.client.from('suppliers').select('tenant_id,name').eq('id', '${supplierId}').single();
    final reader = SupplierStoreBrowserReader(
      openPage: HeadlessSupplierStorePage.open,
      portalProbe: (id) => SupplierAvailabilityService(Supabase.instance.client, tenantId: supplier['tenant_id'] as String).storeReadingProbe(id),
      loadAsset: (asset) async => sources[asset.split('/').last]!,
    );
    for (final (query, otherNames) in const <(String, List<String>)>[${queries.map(asked).join(', ')}]) {
      final started = DateTime.now();
      final reading = await reader.read(SupplierStoreBrowserTarget(supplierId: '${supplierId}', supplierName: supplier['name'] as String, origin: '${origin}', hasAccount: true), query, otherNames: otherNames);
      final seconds = DateTime.now().difference(started).inMilliseconds / 1000;
      debugPrint('${mark} \${supplier['name']} "$query" \${seconds.toStringAsFixed(1)} s: \${reading.status.name}, \${reading.method}, sesion \${reading.accountSession}, \${reading.offers.length} ofertas');
      for (final offer in reading.offers) {
        debugPrint('${mark}   \${offer.partial ? 'cercano' : 'pedido '} | \${offer.name} | \${offer.sku} | \${offer.price} \${offer.priceNote ?? ''} | stock \${offer.inStock} \${offer.quantity ?? ''}');
      }
    }
  } catch (error) {
    debugPrint('${mark} fallo: \${error.runtimeType}');
  }
  debugPrint('${mark} fin');
})()`;

const log = resolve(root, '.tmp/native-session/app.out');
const from = statSync(log).size;
const folder = mkdtempSync(join(tmpdir(), 'lector-'));
try {
  const file = join(folder, 'expresion.dart');
  writeFileSync(file, expression);
  const library = 'package:vinabike_erp/modules/ai_assistant/services/ai_supplier_store_browser_tool.dart';
  const sent = spawnSync('node', [resolve(root, 'scripts/dev/app_eval.mjs'), library, file], { encoding: 'utf8' });
  if (sent.status !== 0) {
    console.error(sent.stderr || sent.stdout);
    process.exit(sent.status || 1);
  }
} finally {
  rmSync(folder, { recursive: true, force: true });
}

const deadline = Date.now() + 80_000 * queries.length;
let shown = 0;
for (;;) {
  const lines = readFileSync(log).subarray(from).toString('utf8').split('\n')
    .filter((line) => line.includes(`${mark} `))
    .map((line) => line.slice(line.indexOf(mark) + mark.length + 1));
  for (; shown < lines.length; shown += 1) {
    if (lines[shown].trim() === 'fin') process.exit(0);
    console.log(lines[shown]);
  }
  if (Date.now() > deadline) {
    console.error('la app de prueba no contesto a tiempo');
    process.exit(1);
  }
  await new Promise((done) => setTimeout(done, 500));
}
