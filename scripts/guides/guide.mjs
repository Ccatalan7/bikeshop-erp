#!/usr/bin/env node
// Arma y publica las guías del ERP. Cómo se usa: docs/guides/README.md.
//
//   node scripts/guides/guide.mjs screens   <carpeta>            imágenes y textos de hoy
//   node scripts/guides/guide.mjs build     <carpeta>            index.html al lado de sus imágenes
//   node scripts/guides/guide.mjs published <carpeta> <versión>  anota lo que quedó publicado
//   node scripts/guides/guide.mjs assistant <carpeta>            se la cuenta al asistente del ERP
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
  stop("Uso: guide.mjs screens|build|published|assistant <carpeta> [versión]");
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

// Una escena que pide un dibujo que no existe deja su paso en blanco, y no se
// nota hasta llegar a él. Se dibujan todas antes de armar la página.
function everyStepDraws() {
  const sources = ["kit.js", "escenas.js", "historia.js"].map((name) => readFileSync(join(home, "fuente", name), "utf8"));
  const { SCENES, SHEETS, BEATS, IMG } = new Function("esc", `${sources.join("\n")}\nreturn { SCENES, SHEETS, BEATS, IMG };`)(String);
  for (const step of BEATS) {
    const what = step.scene ?? step.sheet ?? step.img;
    if (step.img) {
      if (!IMG[step.img] || !step.hs) stop(`«${step.title}»: falta la pantalla ${what} o qué parte se marca.`);
      continue;
    }
    try {
      const drawn = (step.scene ? SCENES : SHEETS)[what]();
      if (/\b(undefined|NaN)\b/.test(drawn)) throw new Error("le falta una medida o un texto");
    } catch (problem) {
      stop(`«${step.title}» queda en blanco (${what}): ${problem.message}`);
    }
  }
}

// Una sola huella para todo lo que se escribe a mano: la prueba
// `guides_stay_current_test.dart` la calcula igual.
function fingerprint() {
  const sources = join(home, "fuente");
  const hash = createHash("sha256");
  for (const name of readdirSync(sources).sort()) hash.update(readFileSync(join(sources, name)));
  return hash.digest("hex");
}

const today = () => new Date().toLocaleDateString("sv-SE", { timeZone: "America/Santiago" });
const note = () => writeFileSync(join(home, "guia.json"), `${JSON.stringify(card, null, 2)}\n`);

// La guía en ocho renglones, como una ficha del manual del taller: de ahí
// contesta el asistente. Va en cada taller que tiene el botón de esa guía.
function manualEntry(told) {
  const body = told.pasos.join("\n");
  if (body.length > 1600 || told.pasos.length > 8 || told.pasos.some((step) => Buffer.byteLength(step) > 500)) {
    stop("asistente.json: hasta 8 pasos de 500 letras, y 1600 en total. Lo demás no le llega.");
  }
  const text = (value) => `$guia$${value}$guia$`;
  return `begin;
insert into public.shop_manual_entries as entry
  (tenant_id, area, title, body, why, keywords, source_kind, source_note, said_on, fact_key, refreshed_at)
select setting.tenant_id, ${text(told.area)}, ${text(told.titulo)}, ${text(body)}, ${text(told.donde)},
       array(select jsonb_array_elements_text(${text(JSON.stringify(told.palabras))}::jsonb)), 'records',
       ${text(`Guía «${card.titulo}»`)}, public.tenant_business_date(setting.tenant_id), ${text(told.clave)}, now()
  from public.company_settings setting
 where setting.key = ${text(told.ajuste)} and btrim(setting.value) <> ''
on conflict (tenant_id, fact_key) where fact_key is not null do update
   set area = excluded.area, title = excluded.title, body = excluded.body, why = excluded.why,
       keywords = excluded.keywords, source_note = excluded.source_note, said_on = excluded.said_on,
       refreshed_at = excluded.refreshed_at, retired_at = null, retired_by = null;
select 1 / count(*) as contada
  from public.shop_manual_entries entry
 where entry.fact_key = ${text(told.clave)} and entry.body = ${text(body)} and entry.retired_at is null;
commit;
`;
}

const tests = join("test/guides", folder.replaceAll("-", "_"));
// The screens carry the shop's hour, not the one of the Mac that draws them.
const run = (file, args, env = {}) =>
  execFileSync(file, args, { cwd: root, stdio: "inherit", env: { ...process.env, TZ: "America/Santiago", ...env } });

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
  everyStepDraws();
  const file = join(dirname(images), "index.html");
  writeFileSync(file, page());
  console.log(file);
} else if (command === "published") {
  if (!version) stop("Falta la versión que devolvió la publicación.");
  card.publicada = { version, dia: today(), huella: fingerprint() };
  note();
  console.log(`${card.titulo}: publicada ${version}. Falta contársela al asistente (assistant).`);
} else if (command === "assistant") {
  const told = readFileSync(join(home, "asistente.json"));
  const sql = join(mkdtempSync(join(tmpdir(), "guia-")), "asistente.sql");
  writeFileSync(sql, manualEntry(JSON.parse(told)));
  run("bash", ["scripts/db/query.sh", "production", "--write", "--file", sql]);
  card.asistente = {
    version: card.publicada.version,
    dia: today(),
    huella: createHash("sha256").update(told).digest("hex"),
  };
  note();
  console.log(`${card.titulo}: el asistente ya la sabe.`);
} else {
  stop(`No existe «${command}».`);
}
