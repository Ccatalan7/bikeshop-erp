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

import { finishReport, getReport, progressReport, reportConfig } from "./lib.mjs";

const [command, ...args] = process.argv.slice(2);
const reportId = process.env.VINABIKE_REPORT_ID ?? "";

function fail(message) {
  console.error(message);
  process.exit(64);
}

if (!reportId) fail("Falta VINABIKE_REPORT_ID: esta herramienta la usa la sesión que lanzó el vigilante.");
const config = reportConfig();

try {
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
