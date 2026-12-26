import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `web/notices-sw.js` corrido de verdad, con el navegador simulado: siempre
/// muestra algo, y un toque abre la pantalla del aviso y nada fuera del ERP.
void main() {
  test('muestra el aviso y abre lo que tocaron', () {
    final result = Process.runSync('node', ['-e', _script]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('listo'));
  });
}

const _script = r'''
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const vm = require('node:vm');

function worker(pages = [], { focuses = true } = {}) {
  const on = {}, shown = [], opened = [], told = [];
  const self = {
    location: { origin: 'https://erp.example' },
    skipWaiting() {},
    addEventListener: (name, run) => { on[name] = run; },
    registration: { showNotification: async (title, options) => { shown.push({ title, ...options }); } },
    clients: {
      claim: async () => {},
      openWindow: async (url) => { opened.push(url); },
      matchAll: async () => pages.map((visibilityState) => ({
        visibilityState,
        focus: async () => { if (!focuses) throw new Error('no'); },
        postMessage: (data) => told.push({ visibilityState, ...data }),
      })),
    },
  };
  vm.runInNewContext(readFileSync('web/notices-sw.js', 'utf8'), { self, URL, Boolean });
  const fire = async (name, event) => {
    const waits = [];
    on[name]({ ...event, waitUntil: (one) => waits.push(one) });
    await Promise.all(waits);
    return waits.length;
  };
  return { shown, opened, told, fire };
}
const push = (notification) => ({ data: { json: () => ({ web_push: 8030, notification }) } });
const click = (navigate) => ({ notification: { close() {}, data: { navigate } } });

(async () => {
  const one = worker();
  await one.fire('push', push({ title: 'Persona', body: 'Hola', tag: '7', navigate: 'https://erp.example/chat?conversation=7' }));
  assert.equal(one.shown[0].title, 'Persona');
  assert.equal(one.shown[0].tag, '7');
  assert.equal(one.shown[0].data.navigate, 'https://erp.example/chat?conversation=7');
  // Sin cuerpo, o roto: igual se muestra.
  await one.fire('push', { data: null });
  await one.fire('push', { data: { json() { throw new Error('roto'); } } });
  assert.deepEqual(one.shown.slice(1).map((n) => n.title), ['Viñabike', 'Viñabike']);
  // El navegador ya lo muestra él.
  assert.equal(await one.fire('push', { notification: { title: 'Persona' } }), 0);

  // Cerrada: se abre. De otra parte: el ERP.
  await one.fire('notificationclick', click('https://erp.example/chat?conversation=7'));
  await one.fire('notificationclick', click('https://otra.example/x'));
  assert.deepEqual(one.opened, ['https://erp.example/chat?conversation=7', 'https://erp.example/']);

  // Abierta: se trae al frente la que está a la vista, sin recargarla.
  const two = worker(['hidden', 'visible']);
  await two.fire('notificationclick', click('https://erp.example/chat?conversation=7'));
  assert.deepEqual({ ...two.told[0] }, { visibilityState: 'visible', type: 'vinabike-notice-opened', route: '/chat?conversation=7' });
  assert.deepEqual(two.opened, []);

  // No se dejó traer al frente: se abre de nuevo.
  const three = worker(['hidden'], { focuses: false });
  await three.fire('notificationclick', click('https://erp.example/chat'));
  assert.deepEqual(three.opened, ['https://erp.example/chat']);
  console.log('listo');
})().catch((error) => { console.error(error); process.exit(1); });
''';
