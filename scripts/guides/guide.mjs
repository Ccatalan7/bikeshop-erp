#!/usr/bin/env node
// Arma y publica las guías del ERP. Cómo se usa: docs/guides/README.md.
//
//   node scripts/guides/guide.mjs screens   <carpeta>            imágenes y textos de hoy
//   node scripts/guides/guide.mjs build     <carpeta>            index.html al lado de sus imágenes
//   node scripts/guides/guide.mjs published <carpeta> <versión>  anota lo que quedó publicado
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const [command, folder, version] = process.argv.slice(2);
const home = join(root, "docs/guides", folder ?? "");
const stop = (why) => {
  console.error(why);
  process.exit(64);
};
if (!folder || !existsSync(join(home, "guia.json"))) {
  stop("Uso: guide.mjs screens|build|published <carpeta> [versión]");
}

const card = JSON.parse(readFileSync(join(home, "guia.json"), "utf8"));
const expand = (path) => path.replace(/^~/, homedir());
const images = expand(card.imagenes);

// La página es la plantilla con cada fuente en su lugar: «HISTORIA» entre
// asteriscos es historia.js, y «BASE», base.css.
function page() {
  const sources = join(home, "fuente");
  let html = readFileSync(join(sources, "plantilla.html"), "utf8").trimEnd();
  for (const name of readdirSync(sources).filter((name) => /\.(js|css)$/.test(name)).sort()) {
    const mark = `/*${name.replace(/\.\w+$/, "").toUpperCase()}*/`;
    if (html.split(mark).length !== 2) stop(`plantilla.html tiene que nombrar ${mark} una vez.`);
    html = html.split(mark).join(readFileSync(join(sources, name), "utf8").trimEnd());
  }
  return `${html}\n`;
}

// Una sola huella para todo lo que se escribe a mano: la prueba
// `guides_stay_current_test.dart` la calcula igual.
function fingerprint() {
  const sources = join(home, "fuente");
  const hash = createHash("sha256");
  for (const name of readdirSync(sources).sort()) hash.update(readFileSync(join(sources, name)));
  return hash.digest("hex");
}

const tests = join("test/guides", folder.replaceAll("-", "_"));
const run = (file, args, env = {}) =>
  execFileSync(file, args, { cwd: root, stdio: "inherit", env: { ...process.env, ...env } });

if (command === "screens") {
  const out = mkdtempSync(join(tmpdir(), "guia-"));
  for (const file of readdirSync(join(root, tests)).filter((name) => name.endsWith("_test.dart"))) {
    run("bash", ["scripts/dev/capture_widget.sh", join(tests, file), "--out", out, "--scale", "2"], {
      GUIDE_PHOTOS: expand(card.fotos),
    });
  }
  run(join(root, ".fvm/flutter_sdk/bin/flutter"), ["test", tests], { GUIDE_SCREENS: "update" });
  mkdirSync(images, { recursive: true });
  const story = readFileSync(join(home, "fuente/historia.js"), "utf8");
  for (const file of readdirSync(out).filter((name) => name.endsWith(".png"))) {
    const name = file.replace(".png", "");
    const png = readFileSync(join(out, file));
    let [width, height] = [png.readUInt32BE(16), png.readUInt32BE(20)];
    const resize = width > 2160 ? ["-resize", "2000", "0"] : [];
    if (resize.length) [width, height] = [2000, Math.round((height * 2000) / width)];
    run("cwebp", ["-quiet", "-q", "85", ...resize, join(out, file), "-o", join(images, `${name}.webp`)]);
    // La página ubica cada recuadro según el tamaño de la imagen.
    const says = story.match(new RegExp(`"${name}": \\[(\\d+), (\\d+),`));
    if (!says) console.log(`· ${name} [${width}, ${height}]: no está en historia.js`);
    else if (Math.abs(says[1] / says[2] - width / height) > 0.004) {
      console.log(`· ${name} cambió de forma: historia.js dice [${says[1]}, ${says[2]}] y ahora es [${width}, ${height}]`);
    }
  }
  console.log(`Imágenes en ${images}. Falta mirarlas y corregir lo que dice la guía.`);
} else if (command === "build") {
  const file = join(dirname(images), "index.html");
  writeFileSync(file, page());
  console.log(file);
} else if (command === "published") {
  if (!version) stop("Falta la versión que devolvió la publicación.");
  card.publicada = {
    version,
    dia: new Date().toLocaleDateString("sv-SE", { timeZone: "America/Santiago" }),
    huella: fingerprint(),
  };
  writeFileSync(join(home, "guia.json"), `${JSON.stringify(card, null, 2)}\n`);
  console.log(`${card.titulo}: publicada ${version}.`);
} else {
  stop(`No existe «${command}».`);
}
