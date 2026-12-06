#!/usr/bin/env node
// La herramienta de la sesión de Claude Code que atiende un reporte.
// El vigilante la lanza con VINABIKE_REPORT_ID, VINABIKE_REPORTS_TENANT_ID y
// VINABIKE_REPORTS_WORKER en el entorno. Procedimiento: docs/development/PROBLEM_REPORTS.md
//
//   node scripts/reports/report.mjs show
//   node scripts/reports/report.mjs progress cause_found "El diagnóstico se guarda sin pedir la fecha"
//   node scripts/reports/report.mjs finish resolved "Listo: ..." 1.0.75
//
// progress: cause_found | fix_tested | published | note   (≤ 300 caracteres)
// finish:   resolved | answered | needs_owner | failed     (respuesta ≤ 2000)
//
// Una sesión que lanzó el puente de WhatsApp (whatsapp_bridge.mjs) parte sin
// reporte: si los mensajes son un problema del ERP, lo abre con
//
//   node scripts/reports/report.mjs open-whatsapp <broken|data_mismatch|missing|idea> "<título>" "<el problema>"
//
// y desde ahí show, progress y finish encuentran ese reporte solos.

import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

import {
  REPO,
  finishReport,
  getReport,
  openWhatsAppReport,
  progressReport,
  reportConfig,
} from "./lib.mjs";

const [command, ...args] = process.argv.slice(2);
const whatsappSession = process.env.VINABIKE_WHATSAPP_SESSION_ID ?? "";
const whatsappSessionFile = /^[0-9a-f-]{36}$/i.test(whatsappSession)
  ? resolve(REPO, ".tmp/reports", `whatsapp-session-${whatsappSession}.json`)
  : "";

function fail(message) {
  console.error(message);
  process.exit(64);
}

function sessionReportId() {
  if (process.env.VINABIKE_REPORT_ID) return process.env.VINABIKE_REPORT_ID;
  if (whatsappSessionFile && existsSync(whatsappSessionFile)) {
    return JSON.parse(readFileSync(whatsappSessionFile, "utf8")).reportId ?? "";
  }
  return "";
}

const config = reportConfig();

try {
  if (command === "open-whatsapp") {
    if (!whatsappSessionFile) fail("open-whatsapp sólo lo usa una sesión que lanzó el puente de WhatsApp.");
    if (sessionReportId()) fail("Esta sesión ya abrió su reporte: sigue con show, progress y finish.");
    const [kind, title, statement] = args;
    if (!["broken", "data_mismatch", "missing", "idea"].includes(kind) || !title || !statement) {
      fail('Uso: report.mjs open-whatsapp <broken|data_mismatch|missing|idea> "<título>" "<el problema>"');
    }
    const reporterId = process.env.VINABIKE_WHATSAPP_REPORTER_ID ?? "";
    const report = openWhatsAppReport(config, reporterId, kind, title, statement, 180);
    writeFileSync(whatsappSessionFile, JSON.stringify({ reportId: report.id, reportNo: report.reportNo }));
    console.log(`Reporte ${report.reportNo} abierto para ${report.reporterName}. Sigue con show, progress y finish.`);
    process.exit(0);
  }

  const reportId = sessionReportId();
  if (!reportId) {
    fail(whatsappSessionFile
      ? "Todavía no hay reporte: si es un problema del ERP, ábrelo con open-whatsapp."
      : "Falta VINABIKE_REPORT_ID: esta herramienta la usa la sesión que lanzó el vigilante.");
  }
  if (command === "show") {
    console.log(JSON.stringify(getReport(config, reportId), null, 2));
  } else if (command === "progress") {
    const [kind, text] = args;
    if (!["cause_found", "fix_tested", "published", "note"].includes(kind) || !text) {
      fail('Uso: report.mjs progress <cause_found|fix_tested|published|note> "<texto>"');
    }
    const report = progressReport(config, reportId, kind, text);
    console.log(`Paso anotado (${kind}). Pasos: ${report.timeline.length}.`);
  } else if (command === "finish") {
    const [status, reply, version] = args;
    if (!["resolved", "answered", "needs_owner", "failed"].includes(status) || !reply) {
      fail('Uso: report.mjs finish <resolved|answered|needs_owner|failed> "<respuesta>" [versión]');
    }
    if (version && !/^\d{1,3}\.\d{1,3}\.\d{1,4}$/.test(version)) fail("La versión va como 1.0.75");
    const report = finishReport(config, reportId, status, reply, version || null);
    console.log(`Reporte ${report.reportNo} cerrado como ${report.status}. Ya se avisó.`);
  } else {
    fail("Uso: report.mjs show | progress <paso> \"<texto>\" | finish <estado> \"<respuesta>\" [versión]");
  }
} catch (error) {
  const detail = String(error?.stderr ?? error?.message ?? error).trim().slice(0, 1200);
  fail(`No se pudo: ${detail}`);
}
