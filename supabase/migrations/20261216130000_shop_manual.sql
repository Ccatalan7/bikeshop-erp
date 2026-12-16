-- El manual del taller (2026-12-16).
--
-- Los registros del ERP dicen qué se decidió y casi nunca por qué. El porqué
-- está en conversaciones y en la cabeza de quien atiende, y un taller no puede
-- depender de que esa persona esté. Aquí queda escrito, para que quien llegue
-- pueda apoyarse en el asistente desde el primer día.
--
-- * `shop_manual_entries`: cómo se hace cada cosa aquí, en una frase, con su
--   porqué, quién lo dijo y cuándo. Una sola memoria para todos: la lee el
--   asistente (`search_shop_manual`) y la pueden leer los chats y el comprador.
--   Corregir una entrada crea la nueva y retira la anterior: no se pierde nada.
-- * `shop_manual_questions`: lo que los registros no responden, para
--   preguntárselo a quien sabe, pocas por día y en su momento.
--
-- Lo que el manual dice ayuda, no manda: ninguna regla de aquí detiene un
-- trabajo. Nunca lleva opiniones sobre personas, porque lo lee todo el equipo.
--
-- Fuera del respaldo del taller: restaurar un respaldo antiguo no puede borrar
-- lo aprendido después.

begin;

set local lock_timeout = '5s';

create table if not exists public.shop_manual_entries (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  area text not null,
  title text not null,
  body text not null,
  why text,
  keywords text[] not null default '{}',
  source_kind text not null,
  source_note text,
  said_on date,
  reviewed_at timestamptz,
  reviewed_by uuid,
  retired_at timestamptz,
  retired_by uuid,
  supersedes uuid references public.shop_manual_entries(id) on delete set null,
  created_by uuid,
  created_at timestamptz not null default clock_timestamp(),
  constraint shop_manual_entries_area check (area in (
    'clientes', 'recepcion', 'diagnostico', 'taller', 'precios', 'compras', 'proveedores',
    'bodega', 'caja', 'envios', 'local', 'web')),
  constraint shop_manual_entries_title check (length(btrim(title)) between 4 and 160),
  constraint shop_manual_entries_body check (length(btrim(body)) between 4 and 1600),
  constraint shop_manual_entries_why check (why is null or length(why) <= 800),
  constraint shop_manual_entries_note check (source_note is null or length(source_note) <= 200),
  constraint shop_manual_entries_source check (source_kind in ('owner', 'team', 'records', 'research')),
  constraint shop_manual_entries_review check ((reviewed_at is null) = (reviewed_by is null))
);

create index if not exists shop_manual_entries_live
  on public.shop_manual_entries (tenant_id, area, created_at desc)
  where retired_at is null;

comment on table public.shop_manual_entries is
  'El manual del taller: cómo se hace cada cosa aquí, con su porqué y su fuente (20261216130000). Corregir crea una entrada nueva que reemplaza a la anterior. Sin opiniones sobre personas: lo lee todo el equipo.';

create table if not exists public.shop_manual_questions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  area text not null,
  question text not null,
  context text,
  priority integer not null default 50,
  asked_on date,
  answer text,
  answered_by uuid,
  answered_at timestamptz,
  dropped_at timestamptz,
  entry_id uuid references public.shop_manual_entries(id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  constraint shop_manual_questions_area check (area in (
    'clientes', 'recepcion', 'diagnostico', 'taller', 'precios', 'compras', 'proveedores',
    'bodega', 'caja', 'envios', 'local', 'web')),
  constraint shop_manual_questions_question check (length(btrim(question)) between 8 and 300),
  constraint shop_manual_questions_context check (context is null or length(context) <= 400),
  constraint shop_manual_questions_answer check (
    (answer is null and answered_at is null and answered_by is null)
    or (length(btrim(answer)) between 1 and 4000 and answered_at is not null)),
  constraint shop_manual_questions_priority check (priority between 0 and 100)
);

create index if not exists shop_manual_questions_open
  on public.shop_manual_questions (tenant_id, priority desc, created_at)
  where answered_at is null and dropped_at is null;

comment on table public.shop_manual_questions is
  'Lo que los registros no responden, para preguntárselo a quien sabe: pocas por día (20261216130000). `asked_on` es el día en que se mostró.';

alter table public.shop_manual_entries enable row level security;
alter table public.shop_manual_questions enable row level security;
revoke all on public.shop_manual_entries from public, anon, authenticated;
revoke all on public.shop_manual_questions from public, anon, authenticated;
grant select on public.shop_manual_entries to authenticated;
grant select on public.shop_manual_questions to authenticated;
grant all on public.shop_manual_entries to service_role;
grant all on public.shop_manual_questions to service_role;

drop policy if exists shop_manual_entries_read on public.shop_manual_entries;
create policy shop_manual_entries_read on public.shop_manual_entries
  for select to authenticated using (
    tenant_id = (select public.user_tenant_id())
    and (select public.messaging_is_staff_in_tenant(public.user_tenant_id())));
drop policy if exists shop_manual_questions_read on public.shop_manual_questions;
create policy shop_manual_questions_read on public.shop_manual_questions
  for select to authenticated using (
    tenant_id = (select public.user_tenant_id())
    and (select public.messaging_is_staff_in_tenant(public.user_tenant_id())));

-- ---------------------------------------------------------------------------
-- Buscar
-- ---------------------------------------------------------------------------

-- Una frase en palabras sueltas, reducidas a su raíz («cadenas» y «cadena» son la
-- misma) y sin acentos. «Plata» da la misma raíz que «plato», y «lucas» la misma que
-- «luces»: aquí son cosas muy distintas, así que la plata se busca como dinero.
create or replace function public.shop_manual_words_internal(p_text text)
returns tsvector
language sql
stable
set search_path = pg_catalog, public
as $function$
  select to_tsvector('spanish', regexp_replace(
    public.mail_fold_internal(coalesce(p_text, '')), '\m(plata|lucas?)\M', 'dinero', 'g'))
$function$;

-- Las entradas que responden una frase, como la diría alguien del mesón. Cada
-- palabra vale según lo rara que es en el manual: «torquímetro» decide y «cliente»
-- casi nada. En el título o las palabras clave vale el triple que en el texto. El
-- área aporta cómo se pregunta por ella: «cuánto cobro» busca en los precios.
create or replace function public.shop_manual_search_internal(
  p_tenant_id uuid, p_query text, p_area text, p_limit integer)
returns table (entry public.shop_manual_entries, score real)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with asked as (
    select array_agg(lexeme) as words from unnest(public.shop_manual_words_internal(p_query))
  ), live as materialized (
    select e, setweight(public.shop_manual_words_internal(
                e.title || ' ' || array_to_string(e.keywords, ' ')), 'A')
              || setweight(public.shop_manual_words_internal(
                e.body || ' ' || coalesce(e.why, '') || ' ' || case e.area
                  when 'precios' then 'precio cobrar cobro cuesta vale cuanto'
                  when 'compras' then 'comprar pedir proveedor reponer'
                  when 'proveedores' then 'proveedor pedir hablar'
                  when 'envios' then 'envio despacho transporte flete'
                  when 'caja' then 'plata caja pago'
                  when 'bodega' then 'stock inventario bodega guardar'
                  when 'local' then 'local abrir cerrar horario'
                  when 'web' then 'pagina web'
                  when 'taller' then 'bici arreglar'
                  when 'diagnostico' then 'revisar diagnostico'
                  when 'recepcion' then 'recibir ingreso bici'
                  else 'cliente' end), 'C') as words
      from public.shop_manual_entries e
     where e.tenant_id = p_tenant_id and e.retired_at is null
       and (p_area is null or e.area = p_area)
  ), hits as (
    select (live.e).id as id, w.lexeme, case when 'A' = any(w.weights) then 3.0 else 1.0 end as weight
      from live, asked, unnest(live.words) w
     where w.lexeme = any(asked.words)
  ), rare as (
    select lexeme, ln(1 + (select count(*) from live)::numeric / count(*)) as value from hits group by lexeme
  ), scored as (
    select hits.id, sum(hits.weight * rare.value) as score from hits join rare using (lexeme) group by hits.id
  )
  select live.e, coalesce(scored.score, 0)::real
    from live cross join asked left join scored on scored.id = (live.e).id
   where asked.words is null or scored.id is not null
   order by 2 desc, (live.e).reviewed_at is null, (live.e).said_on desc nulls last, (live.e).created_at desc
   limit least(greatest(coalesce(p_limit, 50), 1), 500)
$function$;

-- ---------------------------------------------------------------------------
-- La app
-- ---------------------------------------------------------------------------

create or replace function public.shop_manual_tenant_internal()
returns uuid
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'shop_manual_forbidden' using errcode = '42501';
  end if;
  return v_tenant;
end;
$function$;

create or replace function public.shop_manual_entry_json_internal(p_entry public.shop_manual_entries)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_entry).id, 'area', (p_entry).area, 'title', (p_entry).title, 'body', (p_entry).body,
    'why', (p_entry).why, 'keywords', to_jsonb((p_entry).keywords), 'source_kind', (p_entry).source_kind,
    'source_note', (p_entry).source_note, 'said_on', (p_entry).said_on,
    'reviewed_at', (p_entry).reviewed_at, 'created_at', (p_entry).created_at))
$function$;

create or replace function public.shop_manual_v1(p_query text default null, p_area text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
begin
  return jsonb_build_object(
    'entries', coalesce((
      select jsonb_agg(public.shop_manual_entry_json_internal(s.entry) order by s.ord)
        from (select f.entry, row_number() over () as ord
                from public.shop_manual_search_internal(v_tenant, p_query, p_area, 500) f) s), '[]'::jsonb),
    'open_questions', (
      select count(*) from public.shop_manual_questions q
       where q.tenant_id = v_tenant and q.answered_at is null and q.dropped_at is null));
end;
$function$;

-- Crear o corregir. Corregir no pisa: la anterior queda retirada y enlazada. Lo
-- que escribe una persona ya nace revisado por ella.
create or replace function public.save_shop_manual_entry_v1(p_entry jsonb, p_replaces uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_old public.shop_manual_entries%rowtype;
  v_new public.shop_manual_entries%rowtype;
begin
  if jsonb_typeof(p_entry) is distinct from 'object' then
    raise exception 'shop_manual_bad_entry' using errcode = '22023';
  end if;
  if p_replaces is not null then
    update public.shop_manual_entries e
       set retired_at = clock_timestamp(), retired_by = auth.uid()
     where e.id = p_replaces and e.tenant_id = v_tenant and e.retired_at is null
    returning e.* into v_old;
    if v_old.id is null then
      raise exception 'shop_manual_entry_not_found' using errcode = 'P0002';
    end if;
  end if;
  insert into public.shop_manual_entries (
    tenant_id, area, title, body, why, keywords, source_kind, source_note, said_on,
    reviewed_at, reviewed_by, supersedes, created_by)
  values (
    v_tenant,
    coalesce(nullif(btrim(p_entry->>'area'), ''), v_old.area),
    coalesce(nullif(btrim(p_entry->>'title'), ''), v_old.title),
    coalesce(nullif(btrim(p_entry->>'body'), ''), v_old.body),
    case when p_entry ? 'why' then nullif(btrim(p_entry->>'why'), '') else v_old.why end,
    case when jsonb_typeof(p_entry->'keywords') = 'array'
         then array(select btrim(k) from jsonb_array_elements_text(p_entry->'keywords') k where btrim(k) <> '')
         else coalesce(v_old.keywords, '{}') end,
    'team', nullif(btrim(p_entry->>'source_note'), ''),
    public.tenant_business_date(v_tenant),
    clock_timestamp(), auth.uid(), v_old.id, auth.uid())
  returning * into v_new;
  return public.shop_manual_entry_json_internal(v_new);
end;
$function$;

-- «Está bien» o «ya no es así».
create or replace function public.review_shop_manual_entry_v1(p_id uuid, p_decision text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_entry public.shop_manual_entries%rowtype;
begin
  if p_decision is null or p_decision not in ('confirm', 'retire', 'restore') then
    raise exception 'shop_manual_bad_decision' using errcode = '22023';
  end if;
  update public.shop_manual_entries e
     set reviewed_at = case when p_decision = 'confirm' then clock_timestamp() else e.reviewed_at end,
         reviewed_by = case when p_decision = 'confirm' then auth.uid() else e.reviewed_by end,
         retired_at = case p_decision when 'retire' then clock_timestamp() when 'restore' then null else e.retired_at end,
         retired_by = case p_decision when 'retire' then auth.uid() when 'restore' then null else e.retired_by end
   where e.id = p_id and e.tenant_id = v_tenant
     -- Una entrada reemplazada no vuelve sola: ya hay otra en su lugar.
     and not (p_decision = 'restore' and exists (
       select 1 from public.shop_manual_entries n
        where n.supersedes = e.id and n.tenant_id = v_tenant and n.retired_at is null))
  returning e.* into v_entry;
  if v_entry.id is null then
    raise exception 'shop_manual_entry_not_found' using errcode = 'P0002';
  end if;
  return public.shop_manual_entry_json_internal(v_entry);
end;
$function$;

-- ---------------------------------------------------------------------------
-- Preguntar a quien sabe
-- ---------------------------------------------------------------------------

-- Las de hoy: hasta tres. Las que ya se mostraron hoy siguen siendo las de hoy;
-- si se contestan, no se reemplazan por otras, porque el tope es por día.
create or replace function public.shop_manual_questions_today_v1()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_today date := public.tenant_business_date(v_tenant);
begin
  perform pg_advisory_xact_lock(hashtextextended('shop_manual_questions:' || v_tenant::text, 0));
  update public.shop_manual_questions q
     set asked_on = v_today
   where q.id in (
     select p.id from public.shop_manual_questions p
      where p.tenant_id = v_tenant and p.answered_at is null and p.dropped_at is null
        and p.asked_on is distinct from v_today
      order by p.priority desc, p.asked_on nulls first, p.created_at
      limit greatest(0, 3 - (
        select count(*) from public.shop_manual_questions s
         where s.tenant_id = v_tenant and s.asked_on = v_today)));
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', q.id, 'area', q.area, 'question', q.question, 'context', q.context)) order by q.priority desc, q.created_at)
      from public.shop_manual_questions q
     where q.tenant_id = v_tenant and q.asked_on = v_today
       and q.answered_at is null and q.dropped_at is null), '[]'::jsonb);
end;
$function$;

-- La respuesta se guarda como la dijo. Pasarla al manual es otro paso.
create or replace function public.answer_shop_manual_question_v1(p_id uuid, p_answer text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_id uuid;
begin
  -- Sin respuesta es «no sé» o «no corresponde»: se descarta y no vuelve.
  update public.shop_manual_questions q
     set answer = nullif(btrim(p_answer), ''),
         answered_at = case when nullif(btrim(p_answer), '') is not null then clock_timestamp() end,
         answered_by = case when nullif(btrim(p_answer), '') is not null then auth.uid() end,
         dropped_at = case when nullif(btrim(p_answer), '') is null then clock_timestamp() end
   where q.id = p_id and q.tenant_id = v_tenant and q.answered_at is null
  returning q.id into v_id;
  if v_id is null then
    raise exception 'shop_manual_question_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', v_id, 'answered', nullif(btrim(p_answer), '') is not null);
end;
$function$;

-- ---------------------------------------------------------------------------
-- El asistente
-- ---------------------------------------------------------------------------

create or replace function public.assistant_search_shop_manual_v1(p_query text, p_limit integer default 6)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_tenant uuid;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_query is null or btrim(p_query) = '' or octet_length(p_query) > 240
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  with found as (
    select f.entry as e, row_number() over () as n
      from public.shop_manual_search_internal(v_tenant, p_query, null, 50) f
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'entityId', (e).id,
           'area', (e).area,
           'title', public.assistant_truncate_utf8_internal_v1((e).title, 200),
           'body', array(
             select public.assistant_truncate_utf8_internal_v1(btrim(line), 500)
               from regexp_split_to_table((e).body, E'\\n+') line where btrim(line) <> '' limit 8),
           'why', nullif(public.assistant_truncate_utf8_internal_v1(coalesce((e).why, ''), 500), ''),
           'saidBy', case (e).source_kind when 'owner' then 'el dueño' when 'team' then 'el equipo del taller'
                                          when 'records' then 'los registros del ERP' else 'una fuente de afuera' end,
           'saidOn', (e).said_on::text,
           'confirmed', (e).reviewed_at is not null or (e).source_kind = 'owner') order by n)
           filter (where n <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from found;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
end;
$function$;

-- La fila del recibo de la herramienta nueva (cuerpo de 20261216110000).
CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

revoke all on function public.shop_manual_words_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_search_internal(uuid, text, text, integer) from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_tenant_internal() from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_entry_json_internal(public.shop_manual_entries) from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_v1(text, text) from public, anon, authenticated, service_role;
revoke all on function public.save_shop_manual_entry_v1(jsonb, uuid) from public, anon, authenticated, service_role;
revoke all on function public.review_shop_manual_entry_v1(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_questions_today_v1() from public, anon, authenticated, service_role;
revoke all on function public.answer_shop_manual_question_v1(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.assistant_search_shop_manual_v1(text, integer) from public, anon, authenticated, service_role;
revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text) from public, anon, authenticated, service_role;

grant execute on function public.shop_manual_search_internal(uuid, text, text, integer) to service_role;
grant execute on function public.shop_manual_v1(text, text) to authenticated;
grant execute on function public.save_shop_manual_entry_v1(jsonb, uuid) to authenticated;
grant execute on function public.review_shop_manual_entry_v1(uuid, text) to authenticated;
grant execute on function public.shop_manual_questions_today_v1() to authenticated;
grant execute on function public.answer_shop_manual_question_v1(uuid, text) to authenticated;
grant execute on function public.assistant_search_shop_manual_v1(text, integer) to authenticated;

commit;
