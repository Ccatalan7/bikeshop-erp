// Sólo desarrollo. El gateway importa fitment_guide_data.ts, nunca el generador.
const directory = new URL("../../../../docs/wiki/compatibilidad/paginas/", import.meta.url);
export const destination = new URL("fitment_guide_data.ts", import.meta.url);
const privatePages = new Set(["modelo-vinabike", "bike-matrix-vs-vinabike"]);

// La página de lenguaje incluye consultas, cantidades e historia del buscador.
// Sólo se proyectan las dos primeras columnas, sin comentarios ni recuentos.
function glossary(body: string): string {
  const lines = ["# Palabras del taller chileno"];
  for (const row of body.split("\n")) {
    if (!row.startsWith("| ")) continue;
    const [, part, terms] = row.split("|");
    const names = [...terms.matchAll(/\*\*([^*]+)\*\*/g)].map((m) => m[1]);
    if (names.length) lines.push("- " + part.trim() + " → " + names.join(", "));
  }
  if (lines.length < 2) throw new Error("Revisa la tabla de palabras del taller");
  return lines.join("\n");
}

export function publicPage(topic: string, markdown: string): string {
  const body = markdown.replaceAll("\r\n", "\n").replace(/^---\n[\s\S]*?\n---\n/, "");
  if (!body.trimStart().startsWith("# ") || !/^## En Vinabike\s*$/m.test(body)) {
    throw new Error("Revisa la separación entre guía y notas internas en " + topic);
  }
  // Las secciones operativas y la bibliografía cierran cada capítulo.
  const publicText = body.split(/^## (?:En Vinabike|Fuentes)\s*$/m, 1)[0];
  if (topic === "palabras-del-taller") return glossary(publicText);
  const text = publicText
    .replace(/\[[^\]]+\.md\]\(([-a-z]+)\.md\)/g, "$1")
    .replace(/ *\[(?:K\d+|SB|Fab|Taller(?: para [^\]]*)?|PT|BM)\]/g, "")
    .replace(/ *\(corrección del dueño, [\d-]+\)/g, "")
    .replace(/ *\([ ,]*\)/g, "")
    .replace(/\n +\./g, ".")
    .replace(/, *\)/g, ")")
    .replace(/^ *— /gm, "")
    .replace(/[ \t]+$/gm, "")
    .replace(/\n{3,}/g, "\n\n").trim();
  if (
    /(?:\.dart\b|\.sql\b|https?:|Vi[nñ]abike|mechanic_jobs|## Fuentes|\bproducción\b|\bERP\b|docs\/)/i
      .test(text)
  ) {
    throw new Error("Quedaron referencias internas o enlaces en " + topic);
  }
  return text;
}

export async function generateGuide(): Promise<string> {
  const names: string[] = [];
  for await (const entry of Deno.readDir(directory)) {
    if (entry.isFile && entry.name.endsWith(".md")) names.push(entry.name.slice(0, -3));
  }
  const pages: Record<string, string> = {};
  for (const topic of names.sort()) {
    if (privatePages.has(topic)) continue;
    if (!/^[a-z][a-z0-9-]+$/.test(topic)) throw new Error("Tema inválido " + topic);
    pages[topic] = publicPage(topic, await Deno.readTextFile(new URL(topic + ".md", directory)));
  }
  return "// deno-fmt-ignore-file\n// Generado desde docs/wiki/compatibilidad. Ver fitment_guide_source.ts.\nexport const fitmentGuide = " +
    JSON.stringify(pages, null, 2) + " as const;\n";
}

if (import.meta.main) await Deno.writeTextFile(destination, await generateGuide());
