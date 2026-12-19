import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { checkDataQuery, MAX_DATA_QUERY_BYTES } from "./data_query.ts";

// El portero de las consultas que escribe el modelo (R-137). Tablas reales, datos ninguno.

async function passes(sql: string): Promise<{ relations: string[]; calculations: string[] }> {
  const check = await checkDataQuery(sql);
  assert(check.ok, check.ok ? "" : `${check.reason}\n${sql}`);
  return { relations: check.relations, calculations: check.calculations };
}

async function refuses(sql: string, why?: string): Promise<void> {
  const check = await checkDataQuery(sql);
  assert(!check.ok, `pasó: ${sql}`);
  if (why) assertStringIncludes(check.reason, why, sql);
}

Deno.test("pasan las preguntas normales del negocio, y dice qué tablas y cálculos usan", async () => {
  assertEquals(
    await passes(`with comprado as (
        select l.product_id, sum(l.quantity) as unidades, count(distinct l.purchase_invoice_id) as compras
          from purchase_invoice_lines l
          join purchase_invoices p on p.id = l.purchase_invoice_id
         where l.line_nature = 'workshop_consumable' and p.date >= current_date - interval '1 year'
         group by 1)
      select pr.name, c.unidades, rank() over (order by c.unidades desc)
        from comprado c join products pr on pr.id = c.product_id
       order by 2 desc nulls last limit 5;`),
    { relations: ["products", "purchase_invoice_lines", "purchase_invoices"], calculations: [] },
  );
  assertEquals(
    await passes(
      `select j.value ->> 'job_id' as trabajo, j.value -> 'steps' -> 0 ->> 'code' as sigue
        from mechanic_job_next_steps_v1(p_job_ids => null) f, jsonb_array_elements(f -> 'jobs') j
       where j.value ? 'steps' and (j.value #>> '{steps,0,code}') in ('diagnose', 'send_quote')`,
    ),
    { relations: [], calculations: ["mechanic_job_next_steps_v1"] },
  );
  await passes(`select date_trunc('month', s.date at time zone 'America/Santiago')::date as mes,
        extract(dow from s.date) as dia, sum(s.total) filter (where s.status <> 'cancelled') as total,
        percentile_cont(0.5) within group (order by s.total) as mediana,
        lag(sum(s.total)) over (order by min(s.date) rows between 1 preceding and current row)
      from sales_invoices s where s.date between now() - interval '90 days' and now()
      group by grouping sets ((1, 2), ()) having count(*) > 1 order by 1 desc`);
  await passes(`select c.name from customers c
      where exists (select 1 from sales_invoices s where s.customer_id = c.id)
        and c.id not in (select customer_id from mechanic_jobs where customer_id is not null)
        and unaccent(lower(c.name)) like any (array['%ana%', '%jos_%'])
      union all select v.n from (values ('a'), ('b')) v(n) except select 'b'`);
  await passes(`with recursive arbol as (
        select id, parent_id, name, 1 as nivel from product_categories where parent_id is null
        union all select h.id, h.parent_id, h.name, a.nivel + 1
          from product_categories h join arbol a on h.parent_id = a.id)
      select nivel, count(*) from arbol group by nivel`);
  await passes(`select p.name, u.ultima from products p
      left join lateral (select max(l.created_at) as ultima from purchase_invoice_lines l
                          where l.product_id = p.id) u on true
      where coalesce(p.stock_quantity, 0) <= greatest(p.min_stock, 1)
        and case when p.is_active then true else false end and not p.is_published is true`);
});

Deno.test("un nombre de with sólo tapa a la tabla donde el with está a la vista", async () => {
  const inner = await passes(
    "select * from (with arriendos as (select 1 as a) select * from arriendos) x, arriendos",
  );
  assertEquals(inner.relations, ["arriendos"]);
  assertEquals((await passes("with a as (select * from a) select * from a")).relations, ["a"]);
  assertEquals(
    (await passes("with b as (select * from c), c as (select 1) select * from b, c")).relations,
    ["c"],
  );
  assertEquals(
    (await passes("with c as (select 1), b as (select * from c) select * from b")).relations,
    [],
  );
  // Una rama de la unión puede no tener columnas, y lleva su propio with.
  assertEquals(
    (await passes(
      "select from products union all (with c as (select 1) select from c) union all select from d",
    )).relations,
    ["d", "products"],
  );
  assertEquals(
    (await passes("with recursive a as (select * from b), b as (select 1) select * from a"))
      .relations,
    [],
  );
});

Deno.test("nada que escriba, bloquee o cambie la conexión", async () => {
  for (
    const sql of [
      "insert into products (name) values ('x')",
      "update products set price = 0",
      "delete from products",
      "truncate products",
      "drop table products",
      "create table x (a int)",
      "copy products to stdout",
      "set role postgres",
      "do $$ begin end $$",
      "explain analyze select 1",
      "call algo()",
      "show server_version",
      "table products; delete from products",
    ]
  ) await refuses(sql);
  await refuses(
    "with x as (delete from products returning id) select * from x",
    "sólo se puede leer",
  );
  await refuses(
    "with x as (update products set price = 1 returning id) select * from x",
    "sólo se puede leer",
  );
  await refuses("select * into copia from products", "sin into");
  await refuses("select * from products for update", "sin for update");
  await refuses("select * from (select * from products for share) x", "sin for update");
  await refuses("select 1; select 2", "una sola consulta");
});

Deno.test("nadie cambia quién pregunta, por ningún camino", async () => {
  for (
    const sql of [
      "select set_config('request.jwt.claims', '{}', true)",
      `select "set_config"('request.jwt.claims', '{}', true)`,
      `select U&"\\0073et_config"('request.jwt.claims', '{}', true)`,
      "select pg_catalog.set_config('role', 'postgres', false)",
      "select SET_CONFIG('role', 'postgres', false)",
      "select (p).set_config from products p",
      "select current_setting('request.jwt.claims')",
      "select * from products where set_config('a.b', name, true) = ''",
      "select current_user",
      "select session_user",
      "select current_catalog",
      "select current_schema",
    ]
  ) await refuses(sql);
});

Deno.test("el catálogo de la base, los archivos y la red quedan afuera", async () => {
  for (
    const sql of [
      "select * from pg_authid",
      "select * from pg_settings",
      "with pg_authid as (select 1) select * from pg_authid",
      "select * from public.products",
      'select * from "auth"."users"',
      "select * from information_schema.tables",
      "select * from vault.decrypted_secrets",
      "select pg_sleep(10)",
      "select pg_read_file('/etc/passwd')",
      "select lo_import('/etc/passwd')",
      "select * from dblink('host=x', 'select 1') as t(a int)",
      "select query_to_xml('select 1', true, true, '')",
      "select net.http_get('http://x')",
      "select 'products'::regclass",
      "select 'now'::regprocedure",
      "select '<a/>'::xml",
      "select name operator(pg_catalog.=) 'x' from products",
      'select name collate "C" from products',
      "select $1",
      "select * from products tablesample system (10)",
      "select * from products order by price using <",
      'select * from "Products"',
    ]
  ) await refuses(sql);
});

Deno.test("una función que no es de PostgreSQL la decide la base, no pasa sola", async () => {
  // Con memoria sin medida o de escritura: no están en la lista, así que la base las busca entre los
  // cálculos del ERP y no las encuentra.
  for (const fn of ["repeat", "lpad", "nextval", "random", "gen_random_uuid", "exec_sql"]) {
    assertEquals((await passes(`select ${fn}('a')`)).calculations, [fn]);
  }
});

Deno.test("los tamaños tienen tope y los rechazos dicen qué cambiar", async () => {
  await refuses("", "vacía");
  await refuses("selec name from products", "error de sintaxis");
  await refuses("select 1 -- nota", "sin comentarios");
  await refuses(`select '${"a".repeat(MAX_DATA_QUERY_BYTES)}'`, "demasiado larga");
  await refuses(`select ${"(".repeat(300)}1${" + 1)".repeat(300)}`, "demasiado");
  await refuses("select json_object('a': 1)", "jsonb_build_object");
});

Deno.test("la señal de contraste lee el árbol, incluidas agrupaciones dentro de un WITH", async () => {
  for (
    const [sql, expected] of [
      ["select 'group by x order by y' as label from rows", false],
      ["select id from jobs order by id limit 1", false],
      ["select count(*) from jobs group by stage", false],
      [
        "with g as (select id, sum(qty) n from lines group by id) select * from g order by n desc",
        true,
      ],
      ["select id, rank() over(order by count(*) desc) from lines group by id", true],
    ] as const
  ) {
    const check = await checkDataQuery(sql);
    assert(check.ok, sql);
    assertEquals(check.orderedGroups, expected, sql);
  }
});
