#!/usr/bin/env node
// Evalua una expresion Dart dentro de la app de prueba, en el alcance de una
// de sus librerias, por el servicio de la VM de la sesion de
// `native_session.sh`.
//
//   node scripts/dev/app_eval.mjs <uri de la libreria> <archivo con la expresion>
//   node scripts/dev/app_eval.mjs <uri de la libreria> --value '<expresion>' [--out archivo]
//
//   node scripts/dev/app_eval.mjs \
//     package:vinabike_erp/shared/services/supplier_store_browser_reader.dart \
//     /ruta/al/scratchpad/expresion.dart
//
// Para que sirve: probar una pieza que solo existe dentro de la app (el
// navegador sin ventana, un servicio con la sesion iniciada) sin pasar por la
// pantalla ni por el asistente. El 2026-12-13 cada pregunta al asistente para
// probar la lectura de un portal costaba unos 40 s y plata del modelo; la
// misma lectura llamada desde aca tardo 3 s y no costo nada.
//
// Como se usa:
//  - La expresion es UNA expresion Dart. Para varias sentencias, una funcion
//    asincrona llamada al tiro: `(() async { ...; })()`.
//  - Ve lo que la libreria ve: sus clases, sus funciones y sus imports.
//  - Puede correr en medio de un cuadro. Lo que cambia la pantalla (un campo,
//    un `setState`, una pagina) va dentro de `Future(() { ... })`: suelto, el
//    2026-12-29 dejo un panel en «Algo salio mal» y parecia una falla suya.
//  - Lo que devuelve es una referencia, no el valor: para leer un resultado,
//    la expresion lo imprime con `debugPrint('MARCA ...')` y se busca con
//    `scripts/dev/native_session.sh out 40 MARCA`.
//  - Con `--value` (2026-12-31) la expresion es un Future: se espera y se
//    muestra lo que da, entero aunque sea largo. `--out` lo deja en un archivo,
//    para lo que no debe pasar por la terminal. Asi se trajo un adjunto del
//    correo del taller con la sesion de la app:
//      app_eval.mjs package:vinabike_erp/modules/mail/providers/gmail_provider.dart \
//        --value 'Future.value(Supabase.instance.client.auth.currentSession != null)'
//  - Corre contra produccion y con la sesion de quien abrio la app: solo
//    lecturas, y nada que mueva plata, le escriba a un cliente o borre.
//
// La direccion sale del log de la sesion; se puede dar otra con
// NATIVE_SESSION_LOG.
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const options = process.argv.slice(2);
const taken = (name) => {
  const at = options.indexOf(name);
  return at < 0 ? null : options.splice(at, 2)[1];
};
const outFile = taken('--out');
const valueOf = taken('--value');
const [libraryUri, expressionFile] = options;
if (!libraryUri || !(expressionFile || valueOf)) {
  console.error(
    'uso: node scripts/dev/app_eval.mjs <uri de la libreria> <archivo con la expresion>\n' +
      "     node scripts/dev/app_eval.mjs <uri de la libreria> --value '<expresion>' [--out archivo]",
  );
  process.exit(2);
}

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const runLog =
  process.env.NATIVE_SESSION_LOG ?? resolve(repoRoot, '.tmp/native-session/run.log');

let log;
try {
  log = readFileSync(runLog, 'latin1');
} catch {
  console.error(`no hay log de sesion en ${runLog}: scripts/dev/native_session.sh start`);
  process.exit(2);
}
const addresses = [...log.matchAll(/available at: (http:\/\/127\.0\.0\.1:\d+\/[^\s/]+\/)/g)];
if (addresses.length === 0) {
  console.error('el log de la sesion no trae la direccion del servicio de la VM');
  process.exit(2);
}
const socketUrl = `${addresses.at(-1)[1].replace(/^http/, 'ws')}ws`;
// En una sola linea: el compilador de la sesion lee la expresion hasta el
// primer salto de linea y lo demas lo da por perdido («Can't find '}'»).
const oneLine = (source) =>
  source
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith('//'))
    .join(' ');
// La respuesta vuelve por lo que la app imprime, en pedazos: un `print` largo
// llega cortado.
const mark = `EVAL${Date.now()}`;
const expression = valueOf
  ? oneLine(`(${oneLine(valueOf)}).then((value) { final text = value.toString();
      for (var i = 0; i < text.length; i += 700) { print('${mark}#' + text.substring(i, i + 700 > text.length ? text.length : i + 700).replaceAll('\\n', '${mark}N')); }
      print('${mark}END ok'); }, onError: (Object error) { print('${mark}END ' + error.toString()); })`)
  : oneLine(readFileSync(expressionFile, 'utf8'));

const socket = new WebSocket(socketUrl);
const pending = new Map();
let nextId = 1;
let printed = '';
let answered;
const answer = new Promise((done) => (answered = done));

function call(method, params = {}) {
  const id = String(nextId++);
  socket.send(JSON.stringify({ jsonrpc: '2.0', id, method, params }));
  return new Promise((resolveCall, rejectCall) => {
    pending.set(id, { resolveCall, rejectCall });
  });
}

socket.addEventListener('message', (event) => {
  const message = JSON.parse(event.data);
  const written = message.params?.event;
  if (written?.kind === 'WriteEvent') {
    printed += Buffer.from(written.bytes, 'base64').toString();
    const end = printed.match(new RegExp(`${mark}END (.*)`));
    if (end) answered(end[1].trim());
    return;
  }
  const waiter = pending.get(message.id);
  if (!waiter) return;
  pending.delete(message.id);
  if (message.error) waiter.rejectCall(new Error(JSON.stringify(message.error)));
  else waiter.resolveCall(message.result);
});

socket.addEventListener('error', () => {
  console.error('no se pudo conectar al servicio de la VM: ¿sigue viva la sesion?');
  process.exit(2);
});

socket.addEventListener('open', async () => {
  try {
    if (valueOf) await call('streamListen', { streamId: 'Stdout' });
    const vm = await call('getVM');
    const isolateRef = vm.isolates.find((entry) => /main/.test(entry.name)) ?? vm.isolates[0];
    const isolate = await call('getIsolate', { isolateId: isolateRef.id });
    const library = isolate.libraries.find((entry) => entry.uri === libraryUri);
    if (!library) throw new Error(`esa libreria no esta cargada en la app: ${libraryUri}`);
    const result = await call('evaluate', {
      isolateId: isolateRef.id,
      targetId: library.id,
      expression,
    });
    // Un error de compilacion o una excepcion llegan como resultado, no como
    // falla del llamado.
    const failed = result.type === '@Error' || result.type === 'Error';
    if (valueOf && !failed) {
      const late = setTimeout(() => answered('no contesto en 40 segundos'), 40_000);
      const how = await answer;
      clearTimeout(late);
      if (how !== 'ok') throw new Error(how);
      const text = [...printed.matchAll(new RegExp(`${mark}#(.*)`, 'g'))]
        .map((piece) => piece[1].replace(/\r$/, ''))
        .join('')
        .replaceAll(`${mark}N`, '\n');
      if (outFile) writeFileSync(outFile, text);
      else console.log(text);
      return;
    }
    console.log(
      [result.type, result.kind, result.valueAsString ?? result.message]
        .filter(Boolean)
        .join(' '),
    );
    if (failed) process.exitCode = 1;
  } catch (error) {
    console.error(String(error).slice(0, 2000));
    process.exitCode = 1;
  } finally {
    socket.close();
  }
});
