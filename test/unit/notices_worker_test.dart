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

function worker(pages = [], { focuses = true, before = [], sticks = false } = {}) {
  const on = {}, shown = [], opened = [], told = [], closed = [];
  const self = {
    location: { origin: 'https://erp.example' },
    skipWaiting() {},
    addEventListener: (name, run) => { on[name] = run; },
    registration: {
      showNotification: async (title, options) => { shown.push({ title, ...options, after: closed.length }); },
      getNotifications: async ({ tag }) => {
        if (sticks) throw new Error('no');
        return before.filter((one) => one === tag).map((one) => ({ close: () => closed.push(one) }));
      },
    },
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
  return { shown, opened, told, closed, fire };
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
  await one.fire('push', { notification: { title: 'Persona', tag: '7' } });
  assert.equal(one.shown.length, 3);

  // Uno por chat: saca los anteriores de ése, no los de otro, y después muestra.
  const chats = worker([], { before: ['7', '8', '7'] });
  await chats.fire('push', { notification: { title: 'Persona', tag: '7' } });
  assert.deepEqual([chats.closed.length, chats.shown.length], [2, 0]);
  await chats.fire('push', push({ title: 'Otra', body: 'Hola', tag: '8' }));
  assert.deepEqual(chats.closed, ['7', '7', '8']);
  assert.equal(chats.shown[0].after, 3);
  // No se dejó, o no trae etiqueta: igual se muestra.
  const stuck = worker([], { before: ['7'], sticks: true });
  await stuck.fire('push', push({ title: 'Persona', tag: '7' }));
  await stuck.fire('push', push({ title: 'Persona' }));
  assert.deepEqual([stuck.shown.length, stuck.closed.length], [2, 0]);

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
