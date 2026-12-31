// node --test scripts/db/local_rest.test.mjs
// Apaga la base de pruebas del Mac sólo cuando nadie la usa. Colima y Docker son de mentira.
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  utimesSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { setTimeout as pause } from "node:timers/promises";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("local_rest.sh", import.meta.url));

/** Un Mac con la máquina prendida; la base dice cuántos segundos lleva sin que le pregunten. */
function mac(t, { sinceQuery = 9999, containers = "supabase_db_x\nsupabase_rest_x" } = {}) {
  const root = mkdtempSync(join(tmpdir(), "descanso-"));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const bin = join(root, "bin");
  mkdirSync(bin);
  const tool = (name, body) => {
    writeFileSync(join(bin, name), `#!/bin/bash\nR='${root}'\n${body}\n`);
    chmodSync(join(bin, name), 0o755);
  };
  writeFileSync(join(root, "on"), "");
  writeFileSync(join(root, "since"), String(sinceQuery));
  writeFileSync(join(root, "containers"), containers);
  tool("colima", `case "$1" in status) [[ -e "$R/on" ]];; stop) echo stop >> "$R/log"; unlink "$R/on";; esac`);
  tool("docker", `case "$1" in ps) cat "$R/containers";; exec) cat "$R/since";; esac`);
  // El de verdad vería al que vigila la base de este Mac.
  tool("pgrep", "exit 1");
  const env = (extra = {}) => ({
    ...process.env,
    PATH: `${bin}:/usr/bin:/bin`,
    VINABIKE_LOCAL_DB_STATE: join(root, "state"),
    VINABIKE_LOCAL_DB_IDLE_SECONDS: "2",
    VINABIKE_LOCAL_DB_POLL_SECONDS: "0.2",
    ...extra,
  });
  return {
    root,
    env,
    bin,
    noted: join(root, "state", "local-db-used"),
    stopping: join(root, "state", "local-db-stopping"),
    isOn: () => existsSync(join(root, "on")),
    stops: () =>
      existsSync(join(root, "log")) ? readFileSync(join(root, "log"), "utf8").trim().split("\n").length : 0,
    run: (args, extra) => spawnSync("bash", [script, ...args], { encoding: "utf8", env: env(extra), timeout: 20_000 }),
    usedAgo(seconds) {
      mkdirSync(join(root, "state"), { recursive: true });
      writeFileSync(this.noted, "");
      const at = new Date(Date.now() - seconds * 1000);
      utimesSync(this.noted, at, at);
    },
  };
}

test("sin uso la apaga una vez y termina", (t) => {
  const it = mac(t);
  it.usedAgo(60);
  const done = it.run(["watch"]);
  assert.equal(done.status, 0, done.stderr);
  assert.equal(it.isOn(), false);
  assert.equal(it.stops(), 1);
  assert.equal(existsSync(it.stopping), false, "la marca de que se está apagando no queda puesta");
});

for (const [name, options] of [
  ["una consulta en curso", { sinceQuery: 0 }],
  ["un contenedor de otro proyecto", { containers: "supabase_db_x\notra_base" }],
]) {
  test(`con ${name} no la apaga`, async (t) => {
    const it = mac(t, options);
    it.usedAgo(60);
    const watcher = spawn("bash", [script, "watch"], { env: it.env(), stdio: "ignore" });
    t.after(() => watcher.kill());
    await pause(1500);
    assert.equal(watcher.exitCode, null, "sigue vigilando");
    assert.equal(it.stops(), 0);
  });
}

test("quien la usa deja a uno vigilando, y cuenta desde ese uso", async (t) => {
  const it = mac(t);
  it.usedAgo(600);
  assert.equal(it.run(["used"]).status, 0);
  await pause(900);
  assert.equal(it.stops(), 0, "recién usada");
  for (let i = 0; i < 40 && it.isOn(); i++) await pause(200);
  assert.equal(it.stops(), 1, "dos segundos después, sin uso");
});

test("con cero no la apaga nunca", async (t) => {
  const it = mac(t);
  assert.equal(it.run(["used"], { VINABIKE_LOCAL_DB_IDLE_SECONDS: "0" }).status, 0);
  await pause(800);
  assert.equal(it.stops(), 0);
});

test("si se está apagando, quien la va a usar espera", async (t) => {
  const it = mac(t);
  it.usedAgo(60);
  writeFileSync(it.stopping, "");
  const from = Date.now();
  const user = spawn("bash", [script, "used"], {
    env: it.env({ VINABIKE_LOCAL_DB_IDLE_SECONDS: "0" }),
    stdio: "ignore",
  });
  const left = new Promise((resolve) => user.on("exit", resolve));
  await pause(1300);
  assert.equal(user.exitCode, null, "todavía espera");
  rmSync(it.stopping);
  assert.equal(await left, 0);
  assert.ok(Date.now() - from < 6000);
});

test("sin Colima, como en GitHub, no hace nada", (t) => {
  const it = mac(t);
  rmSync(join(it.bin, "colima"));
  assert.equal(it.run(["used"]).status, 0);
  assert.equal(existsSync(it.noted), false);
});
