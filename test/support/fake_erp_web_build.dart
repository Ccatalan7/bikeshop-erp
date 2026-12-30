/// Lo que deja una compilación de verdad y lee el último paso de la del ERP
/// (`scripts/erp_web/finish_build.py`), para las pruebas que la fingen con un
/// guion de bash. Va al final del guion; `$output` es la carpeta.
const fakeErpWebBuild = r'''
mkdir -p "$output/assets"
printf '[]' >"$output/assets/FontManifest.json"
printf '<link rel="preload" href="main.dart.js" as="script">\n' >>"$output/index.html"
printf '<script>\n_flutter.loader.load({});\n</script>\n' >>"$output/index.html"
printf ';' >"$output/main.dart.js_1.part.js"
printf 'deferredLibraryParts:{entry:[0],home:[0]},deferredPartUris:["main.dart.js_1.part.js"]\n' >>"$output/main.dart.js"
''';
