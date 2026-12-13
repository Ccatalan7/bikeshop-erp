// Lo común del vigilante de reportes y de la herramienta `report.mjs`:
// configuración y las llamadas a las funciones `private.problem_report_*`
// (20261205003000), siempre por `scripts/db/query.sh` —el único camino de SQL
// del repositorio: transacción, plazo, identidad del proyecto y bitácora—.

import { execFileSync } from "node:child_process";
import { randomBytes, randomUUID } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { hostname } from "node:os";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const REPO = resolve(dirname(fileURLToPath(import.meta.url)), "..", "..");
export const SUPABASE_URL = "https://xzdvtzdqjeyqxnkqprtf.supabase.co";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

// Una sesión en la nube (20261211192000) toma su reporte con `report.mjs
// claim` y lo anota aquí: cada comando de shell de Claude Code es un proceso
// nuevo, así que `show`, `progress` y `finish` lo leen de este archivo.
export const CLOUD_SESSION_FILE = resolve(REPO, ".tmp/reports/cloud-session.json");

export function cloudSession() {
  try {
    const saved = JSON.parse(readFileSync(CLOUD_SESSION_FILE, "utf8"));
    return UUID.test(saved?.reportId ?? "") && UUID.test(saved?.tenantId ?? "") ? saved : null;
  } catch {
    return null;
  }
}

function defaultWorker() {
  if (process.env.CLAUDE_CODE_REMOTE === "true") {
    return `nube:${process.env.CLAUDE_CODE_REMOTE_SESSION_ID || randomUUID()}`;
  }
  return hostname();
}

/** El taller y el nombre de este equipo. El taller nunca va en el repositorio. */
export function reportConfig() {
  const saved = cloudSession();
  const tenantId = process.env.VINABIKE_REPORTS_TENANT_ID || saved?.tenantId || "";
  if (!UUID.test(tenantId)) {
    throw new Error("Falta VINABIKE_REPORTS_TENANT_ID (el plist del vigilante o el prompt de la tarea en la nube lo define).");
  }
  const worker = (process.env.VINABIKE_REPORTS_WORKER || saved?.worker || defaultWorker()).slice(0, 80);
  return { tenantId: tenantId.toLowerCase(), worker };
}

/** La llave pública del proyecto, del llavero (la misma de la sesión de prueba). */
export function publishableKey() {
  return execFileSync("security", [
    "find-generic-password", "-s", "Vinabike ERP Supabase publishable key", "-a", "supabase", "-w",
  ]).toString().trim();
}

/**
 * Un literal SQL que ningún texto puede cerrar: comillas dólar con una
 * etiqueta al azar que el texto no contiene.
 */
export function literal(value) {
  if (value === null || value === undefined) return "null";
  const text = String(value);
  let tag;
  do {
    tag = `r${randomBytes(6).toString("hex")}`;
  } while (text.includes(tag));
  return `$${tag}$${text}$${tag}$`;
}

export function uuidLiteral(value) {
  if (!UUID.test(String(value ?? ""))) throw new Error(`No es un id: ${value}`);
  return `'${String(value).toLowerCase()}'::uuid`;
}

/**
 * Corre una sentencia que escribe (las funciones del reporte escriben) y
 * devuelve la primera columna de la primera fila, ya leída como JSON.
 */
export function callReportFunction(sql) {
  const output = execFileSync(
    resolve(REPO, "scripts/db/query.sh"),
    ["production", "--write", "--format", "json", "--sql", sql],
    {
      cwd: REPO,
      env: { ...process.env, VINABIKE_DB_WRITE_CONFIRM: "production" },
      stdio: ["ignore", "pipe", "pipe"],
      maxBuffer: 16 * 1024 * 1024,
    },
  ).toString();
  const start = output.indexOf("[");
  if (start < 0) throw new Error(`query.sh no devolvió filas: ${output.slice(0, 300)}`);
  const rows = JSON.parse(output.slice(start));
  const first = rows[0];
  if (!first) return null;
  const value = Object.values(first)[0];
  return value ?? null;
}

/**
 * Lee una función del reporte que no escribe (los pantallazos): el camino de
 * sólo lectura de `query.sh`, sin la confirmación de escritura.
 */
export function readReportFunction(sql) {
  const output = execFileSync(
    resolve(REPO, "scripts/db/query.sh"),
    ["production", "--format", "json", "--sql", sql],
    {
      cwd: REPO,
      env: process.env,
      stdio: ["ignore", "pipe", "pipe"],
      maxBuffer: 32 * 1024 * 1024,
    },
  ).toString();
  const start = output.indexOf("[");
  if (start < 0) throw new Error(`query.sh no devolvió filas: ${output.slice(0, 300)}`);
  const rows = JSON.parse(output.slice(start));
  const first = rows[0];
  if (!first) return null;
  return Object.values(first)[0] ?? null;
}

/**
 * Los pantallazos que la persona adjuntó en la conversación del reporte
 * (20261213010000), guardados en `.tmp/reports/reporte-<N>/`. Devuelve las
 * rutas, en el orden en que el asistente los numeró («Pantallazo 2»).
 */
export function saveReportImages({ tenantId }, report) {
  const images = Array.isArray(report?.images) ? report.images : [];
  if (images.length === 0) return [];
  const folder = resolve(REPO, ".tmp/reports", `reporte-${Number(report.reportNo)}`);
  mkdirSync(folder, { recursive: true });
  const saved = [];
  for (const image of images) {
    const number = Number(image?.number);
    if (!Number.isInteger(number) || number < 1 || number > 400) continue;
    const value = readReportFunction(
      `select private.problem_report_image_v1(${uuidLiteral(tenantId)}, ${uuidLiteral(report.id)}, ${number}) as image`,
    );
    if (!value || typeof value.data !== "string") continue;
    const extension = value.mediaType === "image/png" ? "png" : "jpg";
    const file = resolve(folder, `pantallazo-${number}.${extension}`);
    writeFileSync(file, Buffer.from(value.data, "base64"));
    saved.push(file);
  }
  return saved;
}

export function claimReport({ tenantId, worker }, leaseMinutes) {
  return callReportFunction(
    `select private.problem_report_claim_v1(${uuidLiteral(tenantId)}, ${literal(worker)}, ${Number(leaseMinutes)}) as report`,
  );
}

export function getReport({ tenantId }, reportId) {
  return callReportFunction(
    `select private.problem_report_get_v1(${uuidLiteral(tenantId)}, ${uuidLiteral(reportId)}) as report`,
  );
}

export function progressReport({ tenantId, worker }, reportId, kind, text) {
  return callReportFunction(
    `select private.problem_report_progress_v1(${uuidLiteral(tenantId)}, ${uuidLiteral(reportId)}, ` +
      `${literal(worker)}, ${literal(kind)}, ${literal(text)}) as report`,
  );
}

export function finishReport({ tenantId, worker }, reportId, status, reply, version) {
  return callReportFunction(
    `select private.problem_report_finish_v1(${uuidLiteral(tenantId)}, ${uuidLiteral(reportId)}, ` +
      `${literal(worker)}, ${literal(status)}, ${literal(reply)}, ${literal(version ?? null)}) as report`,
  );
}

export function releaseReport({ tenantId, worker }, reportId, reason) {
  return callReportFunction(
    `select private.problem_report_release_v1(${uuidLiteral(tenantId)}, ${uuidLiteral(reportId)}, ` +
      `${literal(worker)}, ${literal(reason)}) as report`,
  );
}

/**
 * Abre un reporte que llegó por WhatsApp, ya en revisión a nombre de esta
 * sesión (20261205110000): el vigilante de siempre no lo toma dos veces.
 */
export function openWhatsAppReport({ tenantId, worker }, reporterId, kind, title, statement, leaseMinutes) {
  return callReportFunction(
    `select private.problem_report_open_from_whatsapp_v1(${uuidLiteral(tenantId)}, ` +
      `${uuidLiteral(reporterId)}, ${literal(kind)}, ${literal(title)}, ${literal(statement)}, ` +
      `${literal(worker)}, ${Number(leaseMinutes)}) as report`,
  );
}

// La sesión necesita una cuenta de Claude: la ficha de larga duración del
// llavero (`claude setup-token`, guardada como «Vinabike Claude Code token»)
// o el inicio de sesión de la CLI (`claude auth login`). Sin ninguna, no se
// lanza nada: lo que espera, espera sin gastar intentos.
export function claudeToken() {
  try {
    return execFileSync("security", [
      "find-generic-password", "-s", "Vinabike Claude Code token", "-a", "claude", "-w",
    ], { stdio: ["ignore", "pipe", "ignore"] }).toString().trim();
  } catch {
    return "";
  }
}

export function claudeAuthReady(claudeBin) {
  if (process.env.CLAUDE_CODE_OAUTH_TOKEN || claudeToken()) return true;
  try {
    const status = JSON.parse(execFileSync(claudeBin, ["auth", "status"], {
      stdio: ["ignore", "pipe", "ignore"],
      timeout: 30_000,
    }).toString());
    return status?.loggedIn === true;
  } catch {
    return false;
  }
}

export function claudeTokenEnv() {
  if (process.env.CLAUDE_CODE_OAUTH_TOKEN) return {};
  const token = claudeToken();
  return token ? { CLAUDE_CODE_OAUTH_TOKEN: token } : {};
}

/** Los reportes que este equipo dejó en revisión (al partir, ninguno es suyo de verdad). */
export function reportsLeftInReview({ tenantId, worker }) {
  const rows = callReportFunction(
    `select coalesce(jsonb_agg(report.id), '[]'::jsonb) as ids from public.problem_reports report ` +
      `where report.tenant_id = ${uuidLiteral(tenantId)} and report.status = 'in_review' ` +
      `and report.claimed_by = ${literal(worker)}`,
  );
  return Array.isArray(rows) ? rows : [];
}
