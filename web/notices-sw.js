// Los avisos del ERP con la página cerrada (20261226200000).
//
// El mensaje llega en el formato de Declarative Web Push: un iPhone con iOS
// 18.4 o más lo muestra y lo abre solo. Los demás navegadores lo hacen aquí.
// Safari quita el permiso si llega un aviso y no se muestra nada, así que
// siempre se muestra algo, también con el ERP a la vista.

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', (event) => {
  // El navegador ya lo entendió y lo muestra él: aquí sólo se saca el anterior.
  if (event.notification) {
    event.waitUntil(takeAway(event.notification.tag));
    return;
  }
  let notice = {};
  try {
    notice = event.data.json().notification || {};
  } catch (_) {
    // Sin cuerpo o en otro formato: se muestra igual.
  }
  event.waitUntil(takeAway(notice.tag).then(() =>
    self.registration.showNotification(notice.title || 'Viñabike', {
      body: notice.body || '',
      tag: notice.tag || undefined,
      renotify: Boolean(notice.tag),
      lang: 'es-CL',
      icon: '/icons/Icon-192.png',
      badge: '/icons/Icon-192.png',
      data: { navigate: notice.navigate || '/' },
    }),
  ));
});

// Uno por chat. Con la misma etiqueta un navegador reemplaza el anterior, y un
// iPhone no: los deja apilados (WebKit 258922, abierto en julio de 2026).
async function takeAway(tag) {
  if (!tag) return;
  try {
    const shown = await self.registration.getNotifications({ tag });
    for (const old of shown) old.close();
  } catch (_) {
    // No se dejó: quedan los dos, y el nuevo trae lo del anterior.
  }
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const home = new URL('/', self.location.origin);
  let target = home;
  try {
    target = new URL((event.notification.data || {}).navigate || '/', home);
  } catch (_) {
    // Una dirección rota abre el ERP.
  }
  event.waitUntil(open(target.origin === home.origin ? target : home));
});

async function open(target) {
  const pages = await self.clients.matchAll({
    type: 'window',
    includeUncontrolled: true,
  });
  const page = pages.find((one) => one.visibilityState === 'visible') || pages[0];
  if (page) {
    try {
      await page.focus();
      // La página abre la pantalla sin recargarse ni perder lo escrito.
      page.postMessage({
        type: 'vinabike-notice-opened',
        route: target.pathname + target.search,
      });
      return;
    } catch (_) {
      // No se deja traer al frente: se abre de nuevo.
    }
  }
  await self.clients.openWindow(target.href);
}
