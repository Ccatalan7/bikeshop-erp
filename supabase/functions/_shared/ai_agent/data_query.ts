import { loadModule, parseSync } from "npm:libpg-query@17.8.3";

/// El portero de las consultas que escribe el modelo (R-137).
///
/// El modelo escribe un `select` y aquí se lee con el analizador del propio PostgreSQL, no con
/// expresiones regulares: lo que se revisa es el árbol, así que un nombre escondido en comillas,
/// en otra capitalización o en un escape se ve igual. Sólo pasa lo que está en las listas de este
/// archivo; lo que PostgreSQL agregue mañana queda afuera hasta que alguien lo ponga.
///
/// No es la única reja: en la base la consulta corre como la persona que pregunta, con las reglas por
/// fila de siempre, en una transacción de sólo lectura
/// (20261219054000_the_assistant_reads_the_shop.sql).
///
/// Un rechazo explica qué cambiar. El modelo lo lee y corrige: rechazar sin motivo es lo que lo
/// dejaba sin respuesta.

export type DataQueryCheck =
  | {
    ok: true;
    /// El texto que se ejecuta: el mismo que se leyó, sin el punto y coma final.
    sql: string;
    /// Las tablas que nombra. La base comprueba que cada una se ofrezca.
    relations: string[];
    /// Las funciones que no son de PostgreSQL: cálculos del ERP, que también comprueba la base.
    calculations: string[];
    /// Señal para revisar la agrupación. No interviene en los permisos.
    orderedGroups: boolean;
    /// Pistas de procedencia para el filtro de salida. No autorizan la lectura.
    origins: ReadonlyMap<string, readonly string[]>;
  }
  | { ok: false; reason: string };

export const MAX_DATA_QUERY_BYTES = 8_000;
const MAX_NODES = 6_000;
const MAX_DEPTH = 120;

type Json = Record<string, unknown>;

class Refused extends Error {}

const words = (text: string): ReadonlySet<string> => new Set(text.trim().split(/\s+/));

/// Los nodos del árbol que puede tener una lectura.
const NODES = words(`
  SelectStmt ResTarget ColumnRef A_Star String Integer Float Boolean A_Const A_Expr BoolExpr FuncCall
  TypeCast SubLink NullTest BooleanTest CaseExpr CaseWhen CoalesceExpr MinMaxExpr SortBy RangeVar
  JoinExpr RangeSubselect RangeFunction List CommonTableExpr WindowDef GroupingSet GroupingFunc RowExpr
  SQLValueFunction A_Indirection A_Indices A_ArrayExpr NamedArgExpr
`);

/// Los campos de esos nodos. `intoClause`, `lockingClause`, `schemaname` y los que no conocemos no
/// están: si aparecen, no pasa.
const FIELDS = words(`
  targetList fromClause whereClause groupClause groupDistinct havingClause windowClause valuesLists
  sortClause limitOffset limitCount limitOption withClause op all larg rarg distinctClause
  ctes recursive ctename aliascolnames ctematerialized ctequery
  val name indirection fields sval ival fval boolval isnull
  kind lexpr rexpr boolop args xpr
  funcname agg_order agg_filter over agg_within_group agg_star agg_distinct func_variadic funcformat
  typeName names typmods typemod arrayBounds arg
  testexpr operName subLinkType subLinkId subselect subquery nulltesttype argisrow booltesttype
  node sortby_dir sortby_nulls alias aliasname colnames relname inh relpersistence
  jointype isNatural quals usingClause join_using_alias rtindex lateral ordinality is_rowsfrom functions
  elements items expr result defresult refname partitionClause orderClause frameOptions startOffset endOffset
  content refs row_format is_slice lidx uidx argnumber type typmod location
`);

/// Por qué no pasa un nodo, cuando hay algo mejor que decir que su nombre.
const NODE_HINTS: Readonly<Record<string, string>> = Object.freeze({
  InsertStmt: "sólo se puede leer: nada de insert, update ni delete",
  UpdateStmt: "sólo se puede leer: nada de insert, update ni delete",
  DeleteStmt: "sólo se puede leer: nada de insert, update ni delete",
  MergeStmt: "sólo se puede leer: nada de insert, update ni delete",
  ParamRef: "escribe los valores dentro de la consulta, no como $1",
  CollateClause: "sin collate",
  JsonObjectConstructor: "arma los objetos con jsonb_build_object",
  JsonArrayConstructor: "arma las listas con jsonb_build_array",
  RangeTableSample: "sin tablesample",
  RangeTableFunc: "sin xmltable ni json_table; usa jsonb_array_elements",
  JsonTable: "sin xmltable ni json_table; usa jsonb_array_elements",
  ColumnDef: "sin lista de columnas con tipo; usa jsonb_array_elements y ->>",
  ExplainStmt: "un select, sin explain",
});

const FIELD_HINTS: Readonly<Record<string, string>> = Object.freeze({
  schemaname: "escribe la tabla sin esquema",
  catalogname: "escribe la tabla sin esquema",
  intoClause: "sin into",
  lockingClause: "sin for update ni for share",
  useOp: "ordena con asc o desc",
  search_clause: "sin search ni cycle",
  cycle_clause: "sin search ni cycle",
  setof: "ese tipo no se puede usar",
  pct_type: "ese tipo no se puede usar",
});

/// Las funciones de PostgreSQL que sirven para leer, contar, agrupar y dar formato. Fuera las que
/// leen la configuración, el catálogo o archivos, y las que piden memoria sin medida (`repeat`,
/// `lpad`). Las `*_escape` las pone el analizador para `like … escape`, y `user_tenant_id` es el taller
/// de quien pregunta, que piden algunos cálculos.
const FUNCTIONS = words(`
  count sum avg min max array_agg string_agg json_agg jsonb_agg json_object_agg jsonb_object_agg
  bool_and bool_or every stddev stddev_pop stddev_samp variance var_pop var_samp corr
  percentile_cont percentile_disc mode
  row_number rank dense_rank percent_rank cume_dist ntile lag lead first_value last_value nth_value
  now statement_timestamp transaction_timestamp clock_timestamp date_trunc date_part extract age to_char
  to_date to_timestamp to_number make_date make_interval make_timestamp make_timestamptz timezone date_bin
  date justify_days justify_hours justify_interval isfinite overlaps
  abs round ceil ceiling floor trunc mod power sqrt sign ln log exp div width_bucket
  lower upper initcap length char_length character_length octet_length btrim ltrim rtrim left right substr
  substring position strpos replace translate split_part reverse starts_with concat concat_ws format unaccent
  regexp_replace regexp_match regexp_matches regexp_split_to_array regexp_split_to_table regexp_count
  regexp_substr regexp_like like_escape similar_to_escape
  string_to_array string_to_table array_to_string unnest array_length cardinality array_position array_remove
  to_json to_jsonb row_to_json json_build_object jsonb_build_object json_build_array jsonb_build_array
  json_array_elements jsonb_array_elements json_array_elements_text jsonb_array_elements_text
  json_array_length jsonb_array_length json_each jsonb_each json_each_text jsonb_each_text
  json_object_keys jsonb_object_keys json_typeof jsonb_typeof json_extract_path jsonb_extract_path
  json_extract_path_text jsonb_extract_path_text json_strip_nulls jsonb_strip_nulls
  generate_series user_tenant_id
`);

const TYPES = words(`
  text varchar bpchar int2 int4 int8 numeric float4 float8 bool date timestamp timestamptz time timetz
  interval uuid json jsonb
`);

const OPERATORS = words(`
  + - * / % ^ || = <> != < > <= >= ~~ ~~* !~~ !~~* ~ ~* !~ !~* -> ->> #> #>> @> <@ ? ?| ?& && | & #
`);

const EXPRESSIONS = words(`
  AEXPR_OP AEXPR_OP_ANY AEXPR_OP_ALL AEXPR_DISTINCT AEXPR_NOT_DISTINCT AEXPR_NULLIF AEXPR_IN AEXPR_LIKE
  AEXPR_ILIKE AEXPR_SIMILAR AEXPR_BETWEEN AEXPR_NOT_BETWEEN AEXPR_BETWEEN_SYM AEXPR_NOT_BETWEEN_SYM
`);

/// La fecha y la hora. `current_user`, `current_catalog` y `current_schema` son el mismo nodo.
const CLOCK_VALUES = words(`
  SVFOP_CURRENT_DATE SVFOP_CURRENT_TIME SVFOP_CURRENT_TIME_N SVFOP_CURRENT_TIMESTAMP
  SVFOP_CURRENT_TIMESTAMP_N SVFOP_LOCALTIME SVFOP_LOCALTIME_N SVFOP_LOCALTIMESTAMP SVFOP_LOCALTIMESTAMP_N
`);

/// La misma reja que pone la base sobre el texto: si una cambia, cambia la otra.
const FORBIDDEN_TEXT =
  /\bset_config\b|\bcurrent_setting\b|\bpg_|\bdblink|\blo_[a-z_]+\s*\(|_to_xml|U&|--|\/\*|;/i;

const PLAIN_NAME = /^[a-z_][a-z0-9_]{0,62}$/;

let parser: Promise<void> | undefined;

/// Carga el analizador una vez por instancia.
export function loadDataQueryParser(): Promise<void> {
  parser ??= loadModule().catch((error: unknown) => {
    parser = undefined;
    throw error;
  });
  return parser;
}

export async function checkDataQuery(text: string): Promise<DataQueryCheck> {
  const sql = text.trim().replace(/;\s*$/, "").trim();
  if (!sql) return refused("la consulta viene vacía");
  if (new TextEncoder().encode(sql).byteLength > MAX_DATA_QUERY_BYTES) {
    return refused("la consulta es demasiado larga: pártela en dos");
  }
  if (FORBIDDEN_TEXT.test(sql)) {
    return refused(
      "una sola consulta, sin comentarios, sin punto y coma y sin funciones de administración de la base",
    );
  }

  await loadDataQueryParser();
  let tree: Json;
  try {
    tree = parseSync(sql) as unknown as Json;
  } catch (error) {
    const message = error instanceof Error ? error.message : "no se pudo leer";
    return refused(`error de sintaxis: ${message.slice(0, 200)}`);
  }

  const statements = tree.stmts;
  if (!Array.isArray(statements) || statements.length !== 1) {
    return refused("una sola consulta por vez");
  }
  const statement = (statements[0] as Json).stmt;
  if (!isRecord(statement) || !isRecord(statement.SelectStmt)) {
    return refused("sólo se puede leer: escribe un select");
  }

  const found: Found = {
    relations: new Set(),
    calculations: new Set(),
    nodes: 0,
    grouped: false,
    ordered: false,
  };
  try {
    walk(statement, new Set(), found, 0);
  } catch (error) {
    if (error instanceof Refused) return refused(error.message);
    throw error;
  }
  return {
    ok: true,
    sql,
    relations: [...found.relations].sort(),
    calculations: [...found.calculations].sort(),
    orderedGroups: found.grouped && found.ordered,
    origins: projectionOrigins(statement, found.relations),
  };
}

/// Conserva los campos que alimentan expresiones y alias como
/// «c.name AS comprador» o «sum(p.cost) AS importe». En subconsultas se
/// acumulan las pistas homónimas. Es información local, nunca va a la RPC.
function projectionOrigins(statement: Json, relations: ReadonlySet<string>): Map<string, string[]> {
  const tables = new Map<string, Set<string>>();
  const fields = new Map<string, string[][]>();
  function visit(node: unknown, target?: string[][]): void {
    if (Array.isArray(node)) {
      for (const item of node) visit(item, target);
      return;
    }
    if (!isRecord(node)) return;
    const range = node.RangeVar;
    if (isRecord(range) && isRecord(range.alias) && typeof range.alias.aliasname === "string") {
      const alias = range.alias.aliasname;
      const names = tables.get(alias) ?? new Set<string>();
      tables.set(alias, names.add(String(range.relname)));
    }
    const out = node.ResTarget;
    if (isRecord(out)) {
      const value = out.val;
      const fn = isRecord(value) && isRecord(value.FuncCall) ? value.FuncCall : undefined;
      const name = out.name ?? (fn && names(fn.funcname).at(-1));
      const refs: string[][] = [];
      visit(value, refs);
      const key = name ?? refs[0]?.at(-1);
      if (typeof key === "string") fields.set(key, [...fields.get(key) ?? [], ...refs]);
      target?.push(...refs);
      return;
    }
    // Las líneas de factura pueden venir en JSON (item ->> 'cost').
    const expr = node.A_Expr;
    if (
      target && isRecord(expr) && Array.isArray(expr.name) &&
      ["->", "->>", "#>", "#>>"].includes(names(expr.name)[0]) && isRecord(expr.rexpr)
    ) {
      const arg = expr.rexpr.A_Const;
      if (isRecord(arg) && isRecord(arg.sval) && typeof arg.sval.sval === "string") {
        target.push([arg.sval.sval.replace(/[{}]/g, "").split(",").at(-1)!]);
      }
    }
    const ref = node.ColumnRef;
    if (target && isRecord(ref) && Array.isArray(ref.fields)) {
      target.push(
        ref.fields.flatMap((part) =>
          isRecord(part) && isRecord(part.String) ? [String(part.String.sval)] : []
        ),
      );
    }
    for (const child of Object.values(node)) visit(child, target);
  }
  visit(statement);
  const origins = new Map<string, string[]>();
  for (const [key, refs] of fields) {
    const sources = new Set<string>();
    const seen = new Set<string>([key]);
    const pending = [...refs];
    for (const parts of pending) {
      const field = parts.at(-1);
      if (!field) continue;
      const table = parts.at(-2);
      if (table) {
        const matched = [...tables.get(table) ?? [table]];
        for (const source of matched) sources.add(source + "." + field);
        // p.name ya es una columna real, aunque otra proyección se llame name.
        if (matched.every((s) => relations.has(s))) continue;
      } else sources.add(field);
      if (!seen.has(field)) {
        seen.add(field);
        pending.push(...fields.get(field) ?? []);
      }
    }
    origins.set(key, [...sources]);
  }
  return origins;
}

interface Found {
  relations: Set<string>;
  calculations: Set<string>;
  nodes: number;
  grouped: boolean;
  ordered: boolean;
}

/// Recorre el árbol entero. Una clave con mayúscula es un nodo y una con minúscula es un campo; las
/// dos tienen que estar en su lista.
function walk(value: unknown, named: ReadonlySet<string>, found: Found, depth: number): void {
  if (depth > MAX_DEPTH) throw new Refused("la consulta está demasiado anidada");
  if (Array.isArray(value)) {
    for (const item of value) walk(item, named, found, depth + 1);
    return;
  }
  if (!isRecord(value)) return;
  found.nodes += 1;
  if (found.nodes > MAX_NODES) throw new Refused("la consulta es demasiado grande: pártela en dos");

  for (const [key, child] of Object.entries(value)) {
    if (/^[A-Z]/.test(key)) {
      if (!NODES.has(key)) {
        throw new Refused(NODE_HINTS[key] ?? `no se puede usar ${key} en una consulta`);
      }
      if (!isRecord(child)) throw new Refused("no se pudo leer la consulta");
      node(key, child, named, found, depth);
      continue;
    }
    if (!FIELDS.has(key)) {
      throw new Refused(FIELD_HINTS[key] ?? `no se puede usar ${key} en una consulta`);
    }
    // Un `select` con unión guarda sus dos mitades sin envolver; un `join` sí las envuelve.
    if ((key === "larg" || key === "rarg") && isRecord(child) && isSelect(child)) {
      node("SelectStmt", child, named, found, depth);
    } else {
      walk(child, named, found, depth + 1);
    }
  }
}

function node(
  kind: string,
  value: Json,
  named: ReadonlySet<string>,
  found: Found,
  depth: number,
): void {
  switch (kind) {
    case "SelectStmt":
      select(value, named, found, depth);
      return;
    case "RangeVar":
      relation(value, named, found);
      break;
    case "FuncCall":
      functionCall(value, found);
      break;
    case "A_Expr":
      operator(value);
      break;
    case "SubLink":
      if (Array.isArray(value.operName)) operatorName(value.operName);
      break;
    case "SQLValueFunction":
      if (!CLOCK_VALUES.has(String(value.op))) {
        throw new Refused("de los valores del sistema sólo sirven la fecha y la hora");
      }
      break;
  }
  if (isRecord(value.typeName)) typeName(value.typeName);
  walk(value, named, found, depth + 1);
}

/// Los nombres de un `with` valen desde donde se definen. Un nombre que no es de un `with` a la
/// vista es una tabla, y la base la comprueba.
function select(
  value: Json,
  named: ReadonlySet<string>,
  found: Found,
  depth: number,
): void {
  // Se puede agrupar dentro de un WITH y ordenar recién afuera.
  if (Array.isArray(value.groupClause)) found.grouped = true;
  if (Array.isArray(value.sortClause)) found.ordered = true;
  const inside = new Set(named);
  const { withClause, ...rest } = value;
  if (withClause !== undefined) {
    if (!isRecord(withClause) || !Array.isArray(withClause.ctes)) {
      throw new Refused("no se pudo leer el with");
    }
    const recursive = withClause.recursive === true;
    const parts = withClause.ctes.map((item) => {
      const part = isRecord(item) && isRecord(item.CommonTableExpr)
        ? item.CommonTableExpr
        : undefined;
      if (!part || typeof part.ctename !== "string") throw new Refused("no se pudo leer el with");
      return { part, name: part.ctename };
    });
    for (const { name } of parts) {
      if (/^pg_/i.test(name)) throw new Refused("ese nombre de with no se puede usar");
      if (recursive) inside.add(name);
    }
    for (const { part, name } of parts) {
      walk({ CommonTableExpr: part }, new Set(inside), found, depth + 1);
      inside.add(name);
    }
    for (const key of Object.keys(withClause)) {
      if (!["ctes", "recursive", "location"].includes(key)) {
        throw new Refused(FIELD_HINTS[key] ?? "no se pudo leer el with");
      }
    }
  }
  walk(rest, inside, found, depth + 1);
}

function relation(value: Json, named: ReadonlySet<string>, found: Found): void {
  if ("schemaname" in value || "catalogname" in value) throw new Refused(FIELD_HINTS.schemaname);
  const name = value.relname;
  if (typeof name !== "string") throw new Refused("no se pudo leer una tabla");
  if (named.has(name)) return;
  if (!PLAIN_NAME.test(name) || name.startsWith("pg_")) {
    throw new Refused(`no hay ninguna tabla ${name.slice(0, 63)}: mírala con explore_data`);
  }
  found.relations.add(name);
}

function functionCall(value: Json, found: Found): void {
  const name = names(value.funcname);
  const last = name.at(-1) ?? "";
  if (["rank", "dense_rank", "row_number"].includes(last)) found.ordered = true;
  // `pg_catalog.` lo pone el analizador en `extract`, `at time zone`, `trim` y `position`.
  if (name.length === 2 && name[0] === "pg_catalog" && FUNCTIONS.has(last)) return;
  if (name.length !== 1) throw new Refused("escribe la función sin esquema");
  if (FUNCTIONS.has(last)) return;
  if (!PLAIN_NAME.test(last) || last.startsWith("pg_")) {
    throw new Refused(`no se puede usar la función ${last.slice(0, 63)}`);
  }
  found.calculations.add(last);
}

function operator(value: Json): void {
  const kind = String(value.kind);
  if (!EXPRESSIONS.has(kind)) throw new Refused("esa comparación no se puede usar");
  // `between` guarda su nombre donde las demás guardan el operador.
  if (!kind.includes("BETWEEN")) operatorName(value.name);
}

function operatorName(value: unknown): void {
  const name = names(value);
  if (name.length !== 1 || !OPERATORS.has(name[0])) {
    throw new Refused(`no se puede usar el operador ${name.join(".").slice(0, 40)}`);
  }
}

function typeName(value: Json): void {
  const name = names(value.names);
  const last = name.at(-1) ?? "";
  if (name.length > 2 || (name.length === 2 && name[0] !== "pg_catalog") || !TYPES.has(last)) {
    throw new Refused(`no se puede convertir a ${name.join(".").slice(0, 63)}`);
  }
}

function names(value: unknown): string[] {
  if (!Array.isArray(value)) throw new Refused("no se pudo leer un nombre");
  return value.map((item) => {
    const text = isRecord(item) && isRecord(item.String) ? item.String.sval : undefined;
    if (typeof text !== "string") throw new Refused("no se pudo leer un nombre");
    return text;
  });
}

function isSelect(value: Json): boolean {
  return !Object.keys(value).some((key) => /^[A-Z]/.test(key));
}

function isRecord(value: unknown): value is Json {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function refused(reason: string): DataQueryCheck {
  return { ok: false, reason };
}
