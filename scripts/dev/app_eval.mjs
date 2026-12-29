#!/usr/bin/env node
// Evalua una expresion Dart dentro de la app de prueba, en el alcance de una
// de sus librerias, por el servicio de la VM de la sesion de
// `native_session.sh`.
//
//   node scripts/dev/app_eval.mjs <uri de la libreria> <archivo con la expresion>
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
//  - Corre contra produccion y con la sesion de quien abrio la app: solo
//    lecturas, y nada que mueva plata, le escriba a un cliente o borre.
//
// La direccion sale del log de la sesion; se puede dar otra con
// NATIVE_SESSION_LOG.
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const [, , libraryUri, expressionFile] = process.argv;
if (!libraryUri || !expressionFile) {
  console.error(
    'uso: node scripts/dev/app_eval.mjs <uri de la libreria> <archivo con la expresion>',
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
const expression = readFileSync(expressionFile, 'utf8')
  .split('\n')
  .map((line) => line.trim())
  .filter((line) => line && !line.startsWith('//'))
  .join(' ');

const socket = new WebSocket(socketUrl);
const pending = new Map();
let nextId = 1;

function call(method, params = {}) {
  const id = String(nextId++);
  socket.send(JSON.stringify({ jsonrpc: '2.0', id, method, params }));
  return new Promise((resolveCall, rejectCall) => {
    pending.set(id, { resolveCall, rejectCall });
  });
}

socket.addEventListener('message', (event) => {
  const message = JSON.parse(event.data);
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
