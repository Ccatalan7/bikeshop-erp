// La capa PDF entrega geometría. El lector, sus controles de saldo, las
// huellas y las claves candidatas pertenecen al mismo Dart de la app.
import { configureUnPDF, getDocumentProxy } from "npm:unpdf@1.4.0";
import * as pdfjs from "npm:unpdf@1.4.0/pdfjs";

// Importación estática para que la función empaquete también el lector.
// La variante incluida en unpdf no necesita un Worker del navegador.
await configureUnPDF({ pdfjs: () => Promise.resolve(pdfjs) });

type Pdf = Awaited<ReturnType<typeof getDocumentProxy>>;
type Word = { text: string; left: number; top: number; bottom: number };
type Json = Record<string, unknown>;
export type ReadStatement = (input: string) => string;
export type PdfReading = { ok: true; statement: Json } | { ok: false; code: string };

const MAX_BYTES = 12 * 1024 * 1024;
const MAX_PAGES = 40;
const REASONS = new Set([
  "invalid_input",
  "unreadable_page",
  "unsupported_format",
  "missing_period",
  "missing_account",
  "missing_balance",
  "reader_warning",
  "balance_mismatch",
  "invalid_movement",
  "outside_period",
]);

// El lector de PDF puede transferir el búfer al abrirlo. Cada intento recibe
// su copia. Ni la excepción del proveedor ni el texto entran en un registro.
async function openPdf(bytes: Uint8Array, companyRut: string | null, read: ReadStatement) {
  async function attempt(password?: string) {
    try {
      return await getDocumentProxy(bytes.slice(), { password, verbosity: 0 });
    } catch (error) {
      if ((error as { name?: string } | null)?.name === "PasswordException") return null;
      throw error;
    }
  }

  const plain = await attempt();
  if (plain || !companyRut) return plain;
  const { keys } = JSON.parse(read(JSON.stringify({ action: "keys", rut: companyRut })));
  if (!Array.isArray(keys)) return null;
  for (const key of keys) {
    if (typeof key !== "string" || !key) continue;
    const document = await attempt(key);
    if (document) return document;
  }
  return null;
}

async function readPage(pdf: Pdf, pageNumber: number): Promise<Word[]> {
  const page = await pdf.getPage(pageNumber);
  try {
    const { items } = await page.getTextContent();
    const viewport = page.getViewport({ scale: 1 });
    const words: Word[] = [];
    for (const item of items) {
      if (!("str" in item) || !item.str.trim()) continue;
      // PDF.js ubica el origen en la línea de base. El motor reconstruye
      // las franjas por superposición vertical y las columnas a 2 pt.
      const [x, bottom] = viewport.convertToViewportPoint(item.transform[4], item.transform[5]);
      const top = bottom - item.height;
      if (
        ![x, top, bottom, item.width].every(Number.isFinite) ||
        x < 0 || x > viewport.width || viewport.width > 4096 || item.width < 0 ||
        x + item.width > 4096 || top >= bottom
      ) throw new Error("pdf_geometry");
      // PDF.js puede reunir varias palabras contiguas en una misma caja.
      // Los montos y cada columna conservan su propia abscisa.
      for (const match of item.str.matchAll(/\S+/gu)) {
        const left = x + item.width * match.index / item.str.length;
        words.push({ text: match[0], left, top, bottom });
      }
    }
    return words;
  } finally {
    page.cleanup();
  }
}

export async function readStatementPdf(
  bytes: Uint8Array,
  messageId: string,
  companyRut: string | null,
  read: ReadStatement,
): Promise<PdfReading> {
  if (bytes.length > MAX_BYTES) return { ok: false, code: "pdf_too_large" };
  if (new TextDecoder().decode(bytes.subarray(0, 5)) !== "%PDF-") {
    return { ok: false, code: "pdf_invalid" };
  }
  let pdf: Pdf | null = null;
  try {
    pdf = await openPdf(bytes, companyRut, read);
    if (!pdf) return { ok: false, code: "pdf_key_required" };
    if (pdf.numPages < 1 || pdf.numPages > MAX_PAGES) {
      return { ok: false, code: "pdf_page_limit" };
    }
    const pages: Word[][] = [];
    for (let i = 1; i <= pdf.numPages; i++) {
      pages.push(await readPage(pdf, i));
    }
    const hash = await crypto.subtle.digest("SHA-256", bytes.slice());
    const file_sha256 = Array.from(new Uint8Array(hash), (b) => b.toString(16).padStart(2, "0"))
      .join("");
    const result = JSON.parse(
      read(JSON.stringify({ file_sha256, mail_message_id: messageId, pages })),
    );
    if (result.ok === true && result.statement && typeof result.statement === "object") {
      return { ok: true, statement: result.statement };
    }
    if (REASONS.has(result.reason)) return { ok: false, code: "reader_" + result.reason };
    return { ok: false, code: "reader_invalid_result" };
  } catch {
    return { ok: false, code: "pdf_invalid" };
  } finally {
    await pdf?.destroy().catch(() => {});
  }
}
