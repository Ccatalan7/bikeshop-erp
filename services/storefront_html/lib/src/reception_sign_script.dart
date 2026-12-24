/// Before painting: `#c=<código>` passes to this tab and leaves the address,
/// so it is not in the history, a screenshot or a shared link.
const receptionSignCapture =
    '(function(){var h=location.hash;if(!h||h.length<3)return;'
    'var c=new URLSearchParams(h.slice(1)).get("c");if(!c)return;'
    'try{sessionStorage.setItem("vb-firma",c)}catch(e){}'
    'window.vinabikeSignCode=c;'
    'history.replaceState(history.state,"",location.pathname+location.search)})();';

/// `/cuenta/firmar`: opens the reception with its code, draws what the finger
/// draws and sends it.
///
/// - The strokes are kept in the pad's own measures, with the ERP's rules
///   (`HandSignatureController`): 8 points and 8 % of the width make a
///   signature, a loose tap does not.
/// - What was drawn stays there until the shop has it: without a connection it
///   is sent again with another tap.
const receptionSignScript = r'''
(function () {
  'use strict';
  var root = document.querySelector('[data-rs]');
  if (!root) return;
  var view = root.querySelector('[data-view]');
  var code = window.vinabikeSignCode || '';
  if (!code) { try { code = sessionStorage.getItem('vb-firma') || ''; } catch (e) { code = ''; } }
  var busy = false, pad = null;

  function post(url, payload) {
    return fetch(url, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload), credentials: 'omit', cache: 'no-store'
    });
  }
  function template(name) {
    view.replaceChildren(root.querySelector('template[' + name + ']').content.cloneNode(true));
    root.dataset.state = name === 'data-gone' ? 'gone' : 'failed';
  }
  function show(answer) {
    if (answer.state === 'gone') { template('data-gone'); return; }
    if (!answer.html) { template('data-failed'); return; }
    view.innerHTML = answer.html;
    root.dataset.state = answer.state;
    var number = root.querySelector('[data-number]');
    number.querySelector('b').textContent = answer.number || '';
    number.hidden = !answer.number;
    pad = answer.state === 'open' ? new Pad(view.querySelector('[data-pad]')) : null;
  }
  function open() {
    if (!code) { template('data-gone'); return; }
    post(root.dataset.url, { token: code })
      .then(function (r) { return r.json(); }).then(show)
      .catch(function () { template('data-failed'); });
  }

  // ---- the pad ---------------------------------------------------------------
  function Pad(box) {
    var canvas = box.querySelector('canvas'), ink = canvas.getContext('2d');
    var strokes = [], dots = 0, pointer = null, width = 0, height = 0;
    function size() {
      var r = canvas.getBoundingClientRect(), k = Math.max(window.devicePixelRatio || 1, 1);
      if (Math.round(r.width) === width && Math.round(r.height) === height) return;
      // Turned halfway: what was drawn was for another box.
      if (width && Math.round(r.width) !== width) { strokes = []; dots = 0; }
      width = Math.round(r.width); height = Math.round(r.height);
      canvas.width = Math.round(width * k); canvas.height = Math.round(height * k);
      ink.setTransform(k, 0, 0, k, 0, 0);
      draw();
    }
    function draw() {
      ink.clearRect(0, 0, width, height);
      ink.strokeStyle = '#0B3558'; ink.lineWidth = 2.6; ink.lineCap = 'round'; ink.lineJoin = 'round';
      strokes.forEach(function (s) {
        ink.beginPath(); ink.moveTo(s[0], s[1]);
        if (s.length === 2) ink.lineTo(s[0] + 0.1, s[1]);
        for (var i = 2; i < s.length; i += 2) {
          var last = i === s.length - 2;
          ink.quadraticCurveTo(s[i - 2], s[i - 1],
            last ? s[i] : (s[i - 2] + s[i]) / 2, last ? s[i + 1] : (s[i - 1] + s[i + 1]) / 2);
        }
        ink.stroke();
      });
      box.classList.toggle('rs-inked', strokes.length > 0);
    }
    function at(event) {
      var r = canvas.getBoundingClientRect();
      return [Math.min(Math.max(event.clientX - r.left, 0), width), Math.min(Math.max(event.clientY - r.top, 0), height)]
        .map(function (n) { return Math.round(n * 10) / 10; });
    }
    function add(event) {
      var s = strokes[strokes.length - 1], p = at(event), n = s.length;
      if (dots >= 3000 || Math.abs(p[0] - s[n - 2]) + Math.abs(p[1] - s[n - 1]) < 1.5) return;
      s.push(p[0], p[1]); dots++;
    }
    canvas.addEventListener('pointerdown', function (event) {
      if (busy || pointer !== null || (event.pointerType === 'mouse' && event.button !== 0)) return;
      if (strokes.length >= 80 || dots >= 3000) return;
      event.preventDefault();
      size();
      pointer = event.pointerId;
      try { canvas.setPointerCapture(pointer); } catch (e) { /* the box is enough */ }
      strokes.push(at(event)); dots++;
      say('');
      draw();
    });
    canvas.addEventListener('pointermove', function (event) {
      if (event.pointerId !== pointer) return;
      var all = event.getCoalescedEvents ? event.getCoalescedEvents() : [];
      (all.length ? all : [event]).forEach(add);
      draw();
    });
    function lift(event) { if (event.pointerId === pointer) pointer = null; }
    canvas.addEventListener('pointerup', lift);
    canvas.addEventListener('pointercancel', lift);
    box.querySelector('[data-clear]').addEventListener('click', function () {
      if (busy) return;
      strokes = []; dots = 0; draw();
    });
    window.addEventListener('resize', size);
    size();
    this.call = function () {
      box.scrollIntoView({ block: 'center', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
      box.classList.add('rs-call');
      setTimeout(function () { box.classList.remove('rs-call'); }, 1600);
    };
    this.value = function () {
      var left = Infinity, right = -Infinity;
      strokes.forEach(function (s) {
        for (var i = 0; i < s.length; i += 2) { left = Math.min(left, s[i]); right = Math.max(right, s[i]); }
      });
      if (dots < 8 || right - left < width * 0.08) return null;
      return {
        width: width, height: height,
        // The dot of an «i» is drawn as the shortest stroke.
        strokes: strokes.map(function (s) { return s.length === 2 ? [s[0], s[1], s[0] + 1, s[1]] : s; })
      };
    };
    this.empty = function () { return strokes.length === 0; };
    this.seen = function () {
      var r = box.getBoundingClientRect();
      return Math.min(r.bottom, window.innerHeight - 90) - Math.max(r.top, 0) > r.height / 2;
    };
  }

  function say(text) {
    var line = view.querySelector('[data-err]');
    if (!line) return;
    line.textContent = text; line.hidden = !text;
  }

  // ---- signing ---------------------------------------------------------------
  function sign(button) {
    if (busy || !pad) return;
    var signature = pad.value();
    if (!signature) {
      // From the top of the page the first tap takes them to the box: that is
      // no mistake.
      var seen = pad.seen();
      pad.call();
      say(!pad.empty() ? 'La firma quedó muy corta.' : seen ? 'Falta la firma en el recuadro.' : '');
      return;
    }
    busy = true;
    say('');
    button.disabled = true; button.textContent = 'Firmando…';
    post(root.dataset.url, {
      token: code, hash: view.querySelector('[data-sign-box]').dataset.hash, signature: signature
    }).then(function (r) {
      return r.json();
    }).then(function (answer) {
      busy = false;
      if (answer.state === 'open' && answer.problem === 'signature_invalid') {
        button.disabled = false; button.textContent = 'Firmar';
        say('La firma quedó muy corta.');
        return;
      }
      if (answer.state === 'unavailable') throw new Error('unavailable');
      show(answer);
      if (answer.state === 'open') { say('El documento cambió. Falta firmarlo de nuevo.'); return; }
      var done = view.querySelector('[data-done]');
      if (done) { done.scrollIntoView({ block: 'center' }); done.focus({ preventScroll: true }); }
    }).catch(function (error) {
      busy = false;
      button.disabled = false; button.textContent = 'Firmar';
      // The shop could not keep it: their connection has nothing to do with it.
      say(error && error.message === 'unavailable'
        ? 'No se pudo guardar. La firma sigue aquí: en un momento, otro toque la manda.'
        : 'No se pudo enviar. La firma sigue aquí: con conexión, otro toque la manda.');
    });
  }

  function pdf(button) {
    var label = button.querySelector('span'), before = label.textContent;
    if (button.disabled) return;
    button.disabled = true; label.textContent = 'Preparando…';
    post(root.dataset.pdfUrl, { token: code }).then(function (r) {
      if (!r.ok) throw new Error('http ' + r.status);
      return r.blob();
    }).then(function (blob) {
      var url = URL.createObjectURL(blob), a = document.createElement('a');
      a.href = url; a.download = button.dataset.fileName || 'recepcion.pdf';
      document.body.appendChild(a); a.click(); a.remove();
      setTimeout(function () { URL.revokeObjectURL(url); }, 60000);
      label.textContent = before;
    }).catch(function () {
      label.textContent = 'No se pudo descargar. Reintentar';
      setTimeout(function () { label.textContent = before; }, 4000);
    }).then(function () { button.disabled = false; });
  }

  root.addEventListener('click', function (event) {
    var button = event.target.closest && event.target.closest('button');
    if (!button || !root.contains(button)) return;
    if (button.hasAttribute('data-sign')) sign(button);
    else if (button.hasAttribute('data-pdf')) pdf(button);
    else if (button.hasAttribute('data-retry')) location.reload();
  });
  open();
})();
''';
