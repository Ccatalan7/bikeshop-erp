#!/usr/bin/env python3
"""Termina una compilación del ERP para la web, antes de publicarla o mirarla.

    python3 scripts/erp_web/finish_build.py build/web_erp

1. Pone el archivo que retira el service worker viejo de Flutter
   (`flutter_service_worker.js`, al lado de éste, dice por qué).
2. Saca de `assets/FontManifest.json` las letras del sitio. El motor baja todas
   las que nombra ese archivo antes de la primera pantalla, y Oswald y Barlow
   (0,3 MB) sólo hacen falta en el sitio y en un par de fichas: las pide
   `lib/shared/utils/site_fonts_web.dart` cuando se usan. La tienda no pasa por
   aquí: para ella son las de su primera pantalla.
3. Junta los pedazos diminutos del programa en uno solo. dart2js deja un archivo
   por cada combinación de áreas que comparte algo, y con doce áreas son
   cientos, casi todos de menos de 2 KB: la primera pantalla pedía 145. Cada
   pedazo sólo se registra al leerse, y el programa no vuelve a pedir el que ya
   está. Si éste no llegara, pide los sueltos, que siguen ahí.
4. Anota en `index.html` los pedazos grandes que lleva la primera pantalla
   («Entrar» y el Inicio): el navegador los pide junto con `main.dart.js` y no
   después de haberlo leído entero.
"""

import json
import pathlib
import re
import shutil
import sys

ON_DEMAND = ('Oswald', 'Barlow')
# Los `deferred as` de lib/shared/routes/app_router.dart que se ven primero.
FIRST_SCREEN = ('entry', 'home')
PROGRAM = '<link rel="preload" href="main.dart.js" as="script">'
# Bajo este tamaño (sin comprimir) un pedazo va en el de los diminutos.
TINY = 10_000
TINY_FILE = 'main.dart.js_tiny.part.js'


def read_parts(program):
    """Los archivos de los pedazos, y cuáles pide cada `deferred as`, según la
    lista que deja dart2js."""
    libraries = re.search(r'deferredLibraryParts:\{(.*?)\}', program, re.S)
    uris = re.search(r'deferredPartUris:\[(.*?)\]', program, re.S)
    if not libraries or not uris:
        sys.exit('main.dart.js no trae la lista de sus pedazos')
    files = re.findall(r'"([^"]+)"', uris[1])
    return files, {
        name: [files[int(part)] for part in re.findall(r'\d+', numbers)]
        for name, numbers in re.findall(r'([\w$]+)"?:\[([\d,\s]*)\]',
                                        libraries[1])
    }


def join_tiny(build, files):
    """Los que quedaron en TINY_FILE."""
    tiny = [name for name in dict.fromkeys(files)
            if (build / name).stat().st_size < TINY]
    source_map = re.compile(r'^//# sourceMappingURL=.*$', re.M)
    (build / TINY_FILE).write_text('\n'.join(
        source_map.sub('', (build / name).read_text(encoding='utf-8')).strip()
        for name in tiny) + '\n', encoding='utf-8')
    return tiny


def update_page(page, wanted):
    """La página trae los diminutos antes de partir, y pide [wanted] junto con
    el programa. Volver a correrlo la deja igual."""
    html = page.read_text(encoding='utf-8')
    if html.count(PROGRAM) != 1:
        sys.exit(f'{page} ya no pide el programa con {PROGRAM}')
    links = [PROGRAM.replace('main.dart.js', name)
             for name in [TINY_FILE, *wanted]]
    html = html.replace(PROGRAM, '\n  '.join(
        [PROGRAM, *(link for link in links if link not in html)]))
    tag = f'<script src="{TINY_FILE}"></script>'
    if tag not in html:
        # Antes del guion que arranca Flutter, que va escrito en la página. Se
        # busca la etiqueta sola en su línea: el arranque nombra «<script>» en
        # uno de sus mensajes, y ahí adentro la página no parte (2026-12-30).
        tags = [match.start() for match in re.finditer(
            r'^[ \t]*<script>[ \t]*$',
            html[:max(html.find('_flutter.loader.load('), 0)], re.M)]
        if not tags:
            sys.exit(f'{page} no trae el arranque de Flutter')
        html = f'{html[:tags[-1]]}  {tag}\n{html[tags[-1]:]}'
    page.write_text(html, encoding='utf-8')


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    build = pathlib.Path(sys.argv[1])
    here = pathlib.Path(__file__).resolve().parent
    shutil.copyfile(here / 'flutter_service_worker.js',
                    build / 'flutter_service_worker.js')

    manifest = build / 'assets' / 'FontManifest.json'
    fonts = json.loads(manifest.read_text(encoding='utf-8'))
    kept = [font for font in fonts if font['family'] not in ON_DEMAND]
    missing = [name for name in ON_DEMAND
               if name not in {font['family'] for font in fonts}]
    # Correrlo dos veces sobre la misma compilación no es un error; que cambien
    # de nombre en pubspec.yaml, sí: volverían a bajar todos.
    if missing and len(kept) != len(fonts):
        sys.exit(f'No están en {manifest}: {", ".join(missing)}')
    for font in fonts:
        if font['family'] not in ON_DEMAND:
            continue
        for face in font['fonts']:
            if not (build / 'assets' / face['asset']).is_file():
                sys.exit(f"Falta la letra {face['asset']}")
    manifest.write_text(json.dumps(kept, separators=(',', ':')),
                        encoding='utf-8')

    files, parts = read_parts(
        (build / 'main.dart.js').read_text(encoding='utf-8'))
    missing = [name for name in FIRST_SCREEN if name not in parts]
    if missing:
        sys.exit(f'El programa no tiene el pedazo {", ".join(missing)}')
    tiny = join_tiny(build, files)
    first = [name for name in files if name not in tiny
             and any(name in parts[library] for library in FIRST_SCREEN)]
    update_page(build / 'index.html', first)
    print(f'{build}: {len(fonts) - len(kept)} letras quedan para cuando se '
          f'usen; {len(tiny)} de {len(files)} pedazos van en uno; la primera '
          f'pantalla pide {len(first)} más')


if __name__ == '__main__':
    main()
