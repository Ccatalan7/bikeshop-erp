#!/usr/bin/env python3
"""Abre la compilación del ERP en un navegador sin ventana y falla si no se ve
la pantalla de entrada.

    python3 scripts/erp_web/check_it_starts.py build/web_erp

Las pruebas no abren la página: el 2026-12-30 un cambio del último paso la dejó
en el logo para siempre, con todo lo demás en verde. Corre en la compuerta, y
otra vez sobre la compilación que se publica.

Espera hasta que se lea lo que leería un lector de pantalla. Que el motor de
Flutter haya partido no alcanza: también parte si el programa se cae antes de
dibujar (queda el logo) o si falta el pedazo de la entrada.

Un navegador que no abre ni una página en blanco no dice nada del ERP: se prueba
con el siguiente y, si ninguno abre, avisa y deja pasar. `CHROME` dice cuál usar
en vez de los de siempre.
"""

import contextlib
import functools
import http.server
import json
import os
import queue
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

BROWSERS = (
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    'google-chrome',
    'chromium',
    'chromium-browser',
    'microsoft-edge',
)
# El botón de lib/shared/screens/login_screen.dart.
WANTED = 'Iniciar Sesión'
# Una página buena toma tres segundos; el plazo crece en un equipo muy ocupado.
SECONDS = float(os.environ.get('CHROME_SECONDS', 120))

BLANK, REPORT = '/__en_blanco', '/__se_ve'
# La página cuenta cada tanto lo que se lee en ella. Flutter arma ese árbol sólo
# si alguien lo pide. Va antes que todo: así avisa aunque el resto venga roto.
EYES = b"""<head><script>
setInterval(function () {
  var button = document.querySelector('flt-semantics-placeholder');
  if (button) button.click();
  var read = document.querySelectorAll('flt-semantics, #en-blanco');
  fetch('/__se_ve', {method: 'POST', body: JSON.stringify([].map.call(
    read, function (node) {
      return node.getAttribute('aria-label') ||
          (node.querySelector('flt-semantics') ? '' : node.textContent);
    }))});
}, 250);
</script>"""
BLANK_PAGE = b'<!DOCTYPE html><head></head><p id="en-blanco">abre</p>'
# El motor sale de la compilación y no de Google, y el navegador no llega a nada
# de afuera (`ALONE`). Así el resultado es sólo del ERP: no depende de la red del
# equipo, y una página que se queda esperando algo ajeno no pasa.
ENGINE = (b'_flutter.buildConfig = {', b'_flutter.buildConfig = {"useLocalCanvasKit":true,')
ALONE = '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'

reports = queue.Queue()


class Page(http.server.SimpleHTTPRequestHandler):
    """Como Firebase: una dirección de la app devuelve `index.html`."""

    def do_GET(self):
        found = self.translate_path(self.path)
        if self.path == BLANK:
            page = BLANK_PAGE
        elif os.path.isfile(found) and not found.endswith('/index.html'):
            super().do_GET()
            return
        else:
            with open(os.path.join(self.directory, 'index.html'), 'rb') as index:
                page = index.read().replace(*ENGINE, 1)
        self.answer(page.replace(b'<head>', EYES, 1))

    def handle(self):
        # El navegador se cierra apenas se vio lo que se buscaba.
        with contextlib.suppress(ConnectionError):
            super().handle()

    def do_POST(self):
        said = self.rfile.read(int(self.headers['Content-Length']))
        if self.path == REPORT:
            reports.put(json.loads(said))
        self.answer(b'')

    def answer(self, body):
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


@contextlib.contextmanager
def scratch():
    """Una carpeta que se va sola aunque el navegador siga soltando archivos.
    `TemporaryDirectory(ignore_cleanup_errors=True)` pide Python 3.10, y el de un
    Mac es 3.9."""
    folder = tempfile.mkdtemp()
    try:
        yield folder
    finally:
        shutil.rmtree(folder, ignore_errors=True)


def look(browser, address, wanted, seconds):
    """Lo que se lee en la página, apenas esté `wanted` o cuando se acabe el
    plazo; lo que dijo el navegador, y si se cerró solo."""
    with scratch() as profile, \
            open(f'{profile}/dicho', 'w+', errors='replace') as said:
        with contextlib.suppress(queue.Empty):
            while True:
                reports.get_nowait()
        process = subprocess.Popen(
            [browser, '--headless=new', '--no-sandbox', '--no-first-run',
             '--disable-dev-shm-usage', '--enable-unsafe-swiftshader',
             '--enable-logging=stderr', ALONE, f'--user-data-dir={profile}',
             '--window-size=390,844', address],
            stdout=said, stderr=said, start_new_session=True)
        seen, closed, end = [], False, time.monotonic() + seconds
        while wanted not in seen and time.monotonic() < end:
            closed = process.poll() is not None
            try:
                seen = reports.get(timeout=0.3)
            except queue.Empty:
                if closed:
                    break
        # Con todos sus procesos. En un Mac, un grupo ya terminado no se deja.
        with contextlib.suppress(OSError):
            os.killpg(process.pid, signal.SIGKILL)
        process.wait()
        said.seek(0)
        return list(dict.fromkeys(filter(None, seen))), said.read(), closed


def main():
    if len(sys.argv) != 2 or not os.path.isfile(f'{sys.argv[1]}/main.dart.js'):
        sys.exit(__doc__)
    build = sys.argv[1]
    server = http.server.ThreadingHTTPServer(
        ('127.0.0.1', 0), functools.partial(Page, directory=build))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    address = f'http://127.0.0.1:{server.server_address[1]}'

    chosen = os.environ.get('CHROME')
    for browser in [chosen] if chosen else BROWSERS:
        if not shutil.which(browser):
            continue
        start = time.monotonic()
        blank, said, _ = look(browser, address + BLANK, 'abre', SECONDS)
        if 'abre' not in blank:
            print(f'{browser} no abre ni una página en blanco: '
                  f'{" ".join(said.split())[-300:]}')
            continue
        # Lo que tardó la página en blanco dice qué tan ocupado está el equipo.
        patience = min(600, max(SECONDS, 30 * (time.monotonic() - start)))
        for _ in range(2):
            seen, said, closed = look(
                browser, f'{address}/login', WANTED, patience)
            if WANTED in seen:
                print(f'{build}: parte, y se ve «{WANTED}»')
                return
            # Otra vez sólo si el navegador se cayó.
            if not closed:
                break
        sys.exit('\n'.join([
            f'{build} no parte: no se ve «{WANTED}» en {browser}.',
            f'Se ve: {" · ".join(seen[:12]) or "nada, sólo el logo"}',
            *[line for line in said.splitlines() if 'Uncaught' in line][:8]]))

    print('::warning title=La página del ERP no se abrió::Ningún navegador '
          'de este equipo funciona, así que nadie comprobó que parta.')


if __name__ == '__main__':
    main()
