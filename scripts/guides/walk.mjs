#!/usr/bin/env node
// Recorre una guía ya armada (`guide.mjs build`) en Chrome sin ventana, en el
// ancho de un computador y en el de un teléfono, en claro y en oscuro. Deja una
// hoja con todos los pasos de cada uno y nombra los que quedan cortados.
//
//   node scripts/guides/walk.mjs <carpeta> [dónde dejar las hojas]
import { spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const [folder, where] = process.argv.slice(2);
if (!folder) {
  console.error("Uso: walk.mjs <carpeta> [dónde dejar las hojas]");
  process.exit(64);
}
const card = JSON.parse(readFileSync(join(root, "docs/guides", folder, "guia.json"), "utf8"));
const page = join(dirname(card.imagenes.replace(/^~/, homedir())), "index.html");
const temporary = mkdtempSync(join(tmpdir(), "recorrido-"));
const out = resolve(where ?? temporary);
mkdirSync(out, { recursive: true });

const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const port = 9300 + Math.floor(Math.random() * 600);
const chrome = spawn("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", [
  "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
  `--user-data-dir=${join(temporary, "chrome")}`, `--remote-debugging-port=${port}`, "about:blank",
], { stdio: "ignore" });

let tab;
for (let i = 0; i < 60 && !tab; i++) {
  await wait(250);
  const open = await fetch(`http://127.0.0.1:${port}/json`).then((r) => r.json()).catch(() => []);
  tab = open.find((one) => one.type === "page");
}
if (!tab) throw new Error("Chrome no abrió.");
const socket = new WebSocket(tab.webSocketDebuggerUrl);
await new Promise((done) => (socket.onopen = done));
const waiting = new Map();
let last = 0;
socket.onmessage = ({ data }) => {
  const { id, result } = JSON.parse(data);
  waiting.get(id)?.(result);
  waiting.delete(id);
};
const send = (method, params = {}) => new Promise((done) => {
  waiting.set(++last, done);
  socket.send(JSON.stringify({ id: last, method, params }));
});
const ask = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true })).result.value;
const photo = async () => (await send("Page.captureScreenshot", { format: "png" })).data;
const size = (width, height) => send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });
await send("Page.enable");

for (const [name, width, height, shown, columns] of [["computador", 1280, 800, 620, 4], ["telefono", 390, 844, 240, 10]]) {
  for (const scheme of ["light", "dark"]) {
    await size(width, height);
    await send("Emulation.setEmulatedMedia", { features: [
      { name: "prefers-color-scheme", value: scheme }, { name: "prefers-reduced-motion", value: "reduce" },
    ] });
    await send("Page.navigate", { url: `file://${page}` });
    await wait(1500);
    const steps = [await photo()];
    for (let i = 0; i < (await ask("window.__tour.N")); i++) {
      await ask(`window.__tour.go(${i})`);
      await wait(600);
      steps.push(await photo());
      const [aside, below] = await ask(`(() => {
        const panel = document.querySelector("#panel");
        return [document.documentElement.scrollWidth - innerWidth, panel.scrollHeight - panel.clientHeight];
      })()`);
      if (scheme === "light" && (aside > 0 || below > 0)) {
        console.log(`· ${name}, paso ${i + 1}: ${aside > 0 ? `${aside} px a lo ancho` : `el texto no cabe por ${below} px`}`);
      }
    }
    const sheet = join(temporary, "hoja.html");
    writeFileSync(sheet, `<style>body{margin:6px;background:#888;display:grid;gap:8px;grid-template-columns:repeat(${columns},${shown}px)}img{width:100%;display:block}</style>${
      steps.map((step) => `<img src="data:image/png;base64,${step}">`).join("")}`);
    const tall = Math.round((shown * height) / width) + 8;
    await size(columns * (shown + 8) + 4, Math.ceil(steps.length / columns) * tall + 4);
    await send("Page.navigate", { url: `file://${sheet}` });
    await wait(1200);
    const file = join(out, `${folder}-${name}${scheme === "dark" ? "-oscuro" : ""}.png`);
    writeFileSync(file, Buffer.from(await photo(), "base64"));
    console.log(file);
  }
}
socket.close();
chrome.kill();
