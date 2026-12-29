/// How the page's photos arrive (owner, 2026-12-10: «¿podemos optimizar qué
/// tan rápido y fluido aparecen las imágenes en la página web?»). Until
/// then a photo below the window was asked for when the visitor was about to
/// reach it, and it took 300–640 ms to come: scrolling found empty frames
/// that filled one by one, from the top down.
///
/// - **Ahead.** Once the page has loaded and the browser is idle, the photos
///   below come four at a time, the nearest first. Not on a slow connection
///   or one that saves data, nor the ones waiting their turn off the side (a
///   ribbon of photos, a row of products): those, as they come near.
/// - **Softly.** A photo shows whole, with a short fade, when it is here.
///
/// Without JavaScript the photos are the browser's own lazy ones. The
/// editor's page, where they are being changed, has neither
/// (`data-editing`).
///
/// The menus' photos and logos are the exception (`menuPhoto`): they have no
/// address until the visitor reaches for the header, in the editor too.
const photosScript = r'''
(function () {
  var editing = document.body.dataset.editing;
  function softly(img) {
    function here(event) {
      img.classList.remove('ph-wait');
      if (event.type === 'load') img.classList.add('ph-in');
    }
    img.classList.add('ph-wait');
    img.addEventListener('load', here, { once: true });
    img.addEventListener('error', here, { once: true });
  }

  // The menus' photos get their address when the pointer or the focus first
  // comes to the header, a moment before a panel opens; a panel or a level
  // that opens any other way asks for its own.
  function menuPhotos(root) {
    [].forEach.call(root.querySelectorAll('img[data-src]'), function (img) {
      if (!editing) softly(img);
      if (img.dataset.srcset) {
        img.srcset = img.dataset.srcset;
        img.removeAttribute('data-srcset');
      }
      img.src = img.dataset.src;
      img.removeAttribute('data-src');
    });
  }
  window.vinabikeMenuPhotos = menuPhotos;
  var header = document.querySelector('header.top');
  if (header) ['pointerenter', 'focusin'].forEach(function (type) {
    header.addEventListener(type, function () { menuPhotos(header); }, { once: true });
  });

  if (editing) return;
  var photos = [].filter.call(document.images, function (img) {
    // A carousel readies its own slides.
    return img.loading === 'lazy' && !img.complete && !img.closest('[data-car]');
  });
  photos.forEach(softly);

  var net = navigator.connection || {};
  if (net.saveData || /2g|3g/.test(net.effectiveType || '')) return;
  function idle(run) {
    if (window.requestIdleCallback) requestIdleCallback(run, { timeout: 1200 });
    else setTimeout(run, 120);
  }
  // The next ones: on the page (not in a closed menu or the other device's
  // version), in the window's width, from the top.
  function next() {
    return photos.filter(function (img) {
      if (img.complete || img.dataset.asked || !img.getClientRects().length) return false;
      var box = img.getBoundingClientRect();
      return box.left < innerWidth && box.right > 0;
    }).map(function (img) {
      return { img: img, top: img.getBoundingClientRect().top };
    }).sort(function (a, b) { return a.top - b.top; }).slice(0, 4);
  }
  function bring() {
    var some = next();
    if (!some.length) return;
    Promise.all(some.map(function (entry) {
      var img = entry.img;
      return new Promise(function (done) {
        img.dataset.asked = '';
        img.addEventListener('load', done, { once: true });
        img.addEventListener('error', done, { once: true });
        img.loading = 'eager';
        setTimeout(done, 5000);
      });
    })).then(function () { idle(bring); });
  }
  function start() { idle(bring); }
  if (document.readyState === 'complete') start();
  else window.addEventListener('load', start);
})();
''';

/// [photosScript]'s part of the stylesheet. The fade has no end of its own:
/// it ends in whatever the photo is (`.24` behind the brands' names).
const photosCss = '''
img.ph-wait{opacity:0!important}
img.ph-in{animation:ph-in .45s ease-out}
@keyframes ph-in{from{opacity:0}}
@media (prefers-reduced-motion:reduce){img.ph-in{animation:none}}''';
