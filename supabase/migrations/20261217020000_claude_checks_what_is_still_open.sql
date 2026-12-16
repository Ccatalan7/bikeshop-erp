-- Lo pendiente se vuelve a mirar cuando algo se mueve (2026-12-16).
--
-- El dueño: «qué tan bueno es para tener conciencia de cuando las cosas se
-- hacen por otro lado, de forma natural… de qué forma va descartando tareas».
--
-- Medido ese día con los pendientes reales:
--
-- * Lo que «Hoy» calcula al leer (un chat sin contestar, una bici por retirar,
--   un pedido por pagar) se va solo. Lo que Claude deja **escrito** —una tarea,
--   una propuesta— sólo se cerraba si era una de cuatro cosas: contestar, mandar
--   el presupuesto, registrar un pago o agregar unas líneas.
-- * «Corregir el modelo de la bici» se hizo en la ficha a los diez minutos, y la
--   tarea llevaba doce días abierta. El ERP tenía el dato; nadie lo comparaba.
--
-- Qué hace: cada cinco minutos busca los pendientes de un cliente donde algo
-- cambió desde la última vez (un mensaje de cualquiera de los dos, el estado,
-- las líneas, la ficha de la bici, el cobro) y sólo entonces le pregunta a Claude,
-- con esos hechos, si sigue en pie. Si nada se movió no se pregunta: no gasta.
--
-- * Claude contesta con el dato que lo prueba. Sin dato, sigue pendiente.
-- * Cierra sólo lo que dejó Claude. Lo que anotó una persona queda igual, con lo
--   que se vio al lado. Un reclamo lo cierra siempre una persona.
-- * Todo cierre se puede deshacer, y lo que alguien volvió a abrir no se vuelve a
--   cerrar solo: de ahí sale cuánto se equivoca.
--
-- Interruptor: `company_settings.agent_open_checks_mode` (`off`, `shadow`, `on`;
-- sin fila, `shadow`: anota lo que habría cerrado y no cierra nada).
-- Fuera del respaldo del taller.

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.chat_review_message_json_internal(public.messages)', '9b1f7d09ef1a0a9f8b2dd1a87e805b23'),
    ('private.ai_claude_spend(uuid,timestamptz)', null)
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where p.oid is null or (expected.body is not null and md5(p.prosrc) is distinct from expected.body);
  if v_changed is not null then
    raise exception 'Estas funciones cambiaron desde que se escribió la migración: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- Cada vez que se miró, y qué se vio
-- ---------------------------------------------------------------------------

create table public.agent_open_checks (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  -- De quién son los pendientes: `customer:<id>`, `job:<id>` o `task:<id>`.
  subject text not null check (subject ~ '^(customer|job|task):[0-9a-f-]{36}$'),
  mode text not null check (mode in ('shadow', 'on')),
  state text not null default 'dispatched' check (state in ('dispatched', 'running', 'done', 'failed')),
  token_hash text,
  lease_until timestamptz,
  -- Hasta qué movimiento llega lo que miró: después de esto, se vuelve a mirar.
  moved_at timestamptz not null,
  -- Con qué modelo se pidió, si no es el de siempre (para comparar).
  asked_model text,
  model text,
  usage jsonb not null default '{}'::jsonb,
  cost_usd numeric(10, 6),
  error_code text,
  dispatched_at timestamptz not null default clock_timestamp(),
  started_at timestamptz,
  finished_at timestamptz
);

create index agent_open_checks_subject
  on public.agent_open_checks (tenant_id, subject, dispatched_at desc);

comment on table public.agent_open_checks is
  'Cada vez que Claude volvió a mirar los pendientes de un cliente porque algo se movió (20261217020000). La parte la base, con un boleto de un solo uso.';

create table public.agent_open_verdicts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  check_id uuid not null references public.agent_open_checks(id) on delete cascade,
  item_kind text not null check (item_kind in ('action', 'task')),
  item_id uuid not null,
  title text not null check (length(title) <= 200),
  by_claude boolean not null,
  -- done: se hizo. gone: ya no corresponde. open: sigue. unseen: se hace donde el
  -- ERP no ve.
  verdict text not null check (verdict in ('done', 'gone', 'open', 'unseen')),
  -- El dato que lo muestra, y cuándo pasó.
  proof text check (length(proof) <= 300),
  proof_at timestamptz,
  missing text check (length(missing) <= 200),
  applied_at timestamptz,
  reopened_at timestamptz,
  reopened_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  unique (check_id, item_kind, item_id)
);

create index agent_open_verdicts_item
  on public.agent_open_verdicts (tenant_id, item_kind, item_id, created_at desc);
create index agent_open_verdicts_applied
  on public.agent_open_verdicts (tenant_id, applied_at desc) where applied_at is not null;

comment on table public.agent_open_verdicts is
  'Lo que se vio de cada pendiente: se hizo, ya no corresponde, sigue o no se ve en el ERP, con su prueba (20261217020000). Lo que una persona volvió a abrir dice cuánto se equivoca.';

alter table public.agent_open_checks enable row level security;
alter table public.agent_open_verdicts enable row level security;
revoke all on public.agent_open_checks from public, anon, authenticated;
revoke all on public.agent_open_verdicts from public, anon, authenticated;
grant all on public.agent_open_checks to service_role;
grant all on public.agent_open_verdicts to service_role;

-- ---------------------------------------------------------------------------
-- Un mensaje que no llegó se lee como que no llegó
-- ---------------------------------------------------------------------------

-- Tres respuestas a un cliente fallaron el 2026-12-04 y para quien las leía (una
-- persona o Claude) parecían contestadas. Todo lo que lee un chat pasa por aquí.
do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_message_json_internal(public.messages)'::regprocedure);
  v_from text := $a$    'aviso', nullif(p_message.metadata->>'template_purpose', ''),$a$;
  v_to text := $b$    'no_llego', case when p_message.message_direction = 'outbound'
      and (coalesce(p_message.external_status, '') = 'failed'
           or coalesce(p_message.metadata->>'whatsapp_status', '') = 'failed') then true end,
    'aviso', nullif(p_message.metadata->>'template_purpose', ''),$b$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'chat_review_message_json_internal no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);
end;
$patch$;

-- ---------------------------------------------------------------------------
-- Qué está pendiente y qué se movió
-- ---------------------------------------------------------------------------

create function public.agent_open_checks_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  -- Sin fila, en sombra: una regla nueva anota antes de actuar.
  select coalesce((
    select lower(btrim(setting.value))
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id and setting.key = 'agent_open_checks_mode'
       and lower(btrim(setting.value)) in ('off', 'shadow', 'on')), 'shadow')
$function$;

-- Lo que Claude propuso y nadie resolvió, y las tareas abiertas que ve el equipo.
-- `left_at` es hasta dónde se sabía cuando se dejó: lo que cuenta es lo posterior.
create function public.agent_open_items_internal(p_tenant_id uuid)
returns table (item_kind text, item_id uuid, subject text, customer_id uuid, job_id uuid, left_at timestamptz,
  by_claude boolean, title text, detail text, quote text, due timestamptz)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with actions as (
    select action.id, action.state, action.job_id, action.payload, action.quote, action.created_at,
           action.result->>'task_id' as task_id,
           coalesce(review.started_at, review.dispatched_at, action.created_at) as read_at,
           (select binding.customer_id
              from public.whatsapp_conversation_bindings binding
             where binding.tenant_id = action.tenant_id and binding.conversation_id = action.conversation_id
               and binding.customer_id is not null
             order by binding.last_inbound_at desc nulls last
             limit 1) as customer_id
      from public.chat_review_actions action
      left join public.chat_reviews review on review.id = action.review_id and review.tenant_id = action.tenant_id
     where action.tenant_id = p_tenant_id and action.kind = 'task' and action.state in ('proposed', 'applied')
  ), items as (
    select 'action'::text as item_kind, actions.id as item_id, actions.customer_id, actions.job_id,
           actions.read_at as left_at, true as by_claude, actions.payload->>'tarea_titulo' as title,
           actions.payload->>'tarea_detalle' as detail, actions.quote,
           public.chat_review_local_time_internal((actions.payload->>'tarea_vence') || ' 18:00') as due
      from actions
     where actions.state = 'proposed' and actions.created_at > now() - interval '21 days'
    union all
    select 'task', task.id, coalesce(task.linked_customer_id, job.customer_id, source.customer_id), task.linked_job_id,
           coalesce(source.read_at, task.created_at), task.created_by is null or source.id is not null,
           task.title, left(task.description, 900), null, task.due_date
      from public.smart_tasks task
      left join actions source on source.state = 'applied' and source.task_id = task.id::text
      left join public.mechanic_jobs job on job.id = task.linked_job_id and job.tenant_id = task.tenant_id
     where task.tenant_id = p_tenant_id and task.task_kind = 'task' and task.visibility <> 'private'
       and task.status in ('pending', 'in_progress', 'blocked')
  )
  select items.item_kind, items.item_id,
         coalesce('customer:' || items.customer_id, 'job:' || items.job_id, 'task:' || items.item_id),
         items.customer_id, items.job_id, items.left_at, items.by_claude, left(btrim(items.title), 200),
         nullif(btrim(items.detail), ''), items.quote, items.due
    from items
   where nullif(btrim(items.title), '') is not null
$function$;

-- Las palabras de una tarea suelta que pueden nombrar un producto: «Traer
-- pastillas para frenos XT» son pastilla, freno y xt.
create function public.agent_open_words_internal(p_text text)
returns text[]
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select coalesce(array_agg(distinct word), '{}')
    from (
      select case when length(w) > 4 then regexp_replace(w, 's$', '') else w end as word
        from regexp_split_to_table(regexp_replace(public.mail_fold_internal(coalesce(p_text, '')), '[^a-z0-9]+', ' ', 'g'), '\s+') w
       where (length(w) >= 3 or w ~ '^\d{2}$')
         and w !~ '^(comprar|compra|traer|conseguir|pedir|encargar|revisar|hacer|para|por|con|del|las|los|una|uno|que|stock|taller|repuesto|repuestos|uso|trabajo|servicio|terminar|detalles|notas|ali|aliexpress)$'
    ) words
$function$;

-- Lo que se compró después de dejar la tarea y calza con la mitad de sus
-- palabras o más.
create function public.agent_open_purchases_internal(p_tenant_id uuid, p_title text, p_since timestamptz)
returns table (bought_at timestamptz, product text, quantity numeric)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with words as (select public.agent_open_words_internal(p_title) as w
  ), lines as (
    select greatest(purchase.created_at, purchase.date) as bought_at, line.product_name, line.quantity,
           (select count(*) from unnest(words.w) token
             where public.mail_fold_internal(line.product_name) ~ case
               -- Una medida entera: el 20 de «20 x 1.50», no el de «2.20».
               when token ~ '^\d+$' then '(^|[^a-z0-9.,/])' || token || '([^0-9]|$)'
               else '(^|[^a-z0-9])' || token end) as hits,
           cardinality(words.w) as asked
      from words
      join public.purchase_invoices purchase on purchase.tenant_id = p_tenant_id and purchase.created_at > p_since
       and coalesce(purchase.status, '') not in ('cancelled', 'void', 'voided')
      cross join lateral jsonb_to_recordset(
        case when jsonb_typeof(purchase.items) = 'array' then purchase.items else '[]'::jsonb end) line(product_name text, quantity numeric)
     where cardinality(words.w) > 0
  )
  select lines.bought_at, left(btrim(lines.product_name), 120), lines.quantity
    from lines
   where lines.hits >= greatest(1, ceil(lines.asked / 2.0))
   order by lines.hits desc, lines.bought_at
   limit 8
$function$;

-- Los trabajos cuya bicicleta nombra la tarea: «Terminar servicio Trek 820».
create function public.agent_open_named_jobs_internal(p_tenant_id uuid, p_title text, p_left_at timestamptz)
returns setof public.mechanic_jobs
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select job.*
    from public.mechanic_jobs job
    join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
   where job.tenant_id = p_tenant_id and job.deleted_at is null
     and job.created_at between p_left_at - interval '60 days' and p_left_at + interval '15 days'
     and length(btrim(coalesce(bike.brand, ''))) >= 3 and length(btrim(coalesce(bike.model, ''))) >= 2
     and position(public.mail_fold_internal(btrim(bike.brand)) in public.mail_fold_internal(p_title)) > 0
     and position(public.mail_fold_internal(btrim(bike.model)) in public.mail_fold_internal(p_title)) > 0
   order by job.created_at desc
   limit 3
$function$;

-- Cuándo se movió por última vez algo de esos pendientes.
create function public.agent_open_moved_internal(p_tenant_id uuid, p_subject text)
returns timestamptz
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_id uuid := split_part(p_subject, ':', 2)::uuid;
  v_kind text := split_part(p_subject, ':', 1);
  v_at timestamptz;
begin
  if v_kind = 'customer' then
    select max(moved.at) into v_at
      from (
        select (select m.created_at
                  from public.messages m
                 where m.tenant_id = p_tenant_id and m.conversation_id = binding.conversation_id
                   and coalesce(m.type, 'text') <> 'system'
                 order by m.message_sequence desc nulls last
                 limit 1) as at
          from public.whatsapp_conversation_bindings binding
         where binding.tenant_id = p_tenant_id and binding.customer_id = v_id
        union all
        select greatest(job.updated_at, job.status_updated_at,
                 (select max(item.updated_at) from public.mechanic_job_items item
                   where item.job_id = job.id and item.tenant_id = p_tenant_id),
                 (select max(version.last_sent_at) from public.mechanic_job_quote_versions version
                   where version.job_id = job.id and version.tenant_id = p_tenant_id))
          from public.mechanic_jobs job
         where job.tenant_id = p_tenant_id and job.customer_id = v_id and job.deleted_at is null
        union all
        select bike.updated_at from public.bikes bike where bike.tenant_id = p_tenant_id and bike.customer_id = v_id
        union all
        select invoice.updated_at from public.sales_invoices invoice
         where invoice.tenant_id = p_tenant_id and invoice.customer_id = v_id
      ) moved;
    return v_at;
  end if;
  if v_kind = 'job' then
    select greatest(job.updated_at, job.status_updated_at,
             (select max(item.updated_at) from public.mechanic_job_items item
               where item.job_id = job.id and item.tenant_id = p_tenant_id),
             (select bike.updated_at from public.bikes bike where bike.id = job.bike_id and bike.tenant_id = p_tenant_id))
      into v_at
      from public.mechanic_jobs job
     where job.tenant_id = p_tenant_id and job.id = v_id;
    return v_at;
  end if;
  -- Una tarea suelta: lo que se compró después, o el trabajo que nombra.
  select greatest(
           (select max(bought.bought_at) from public.agent_open_purchases_internal(p_tenant_id, task.title, task.created_at) bought),
           (select max(job.status_updated_at) from public.agent_open_named_jobs_internal(p_tenant_id, task.title, task.created_at) job))
    into v_at
    from public.smart_tasks task
   where task.tenant_id = p_tenant_id and task.id = v_id;
  return v_at;
end;
$function$;

-- ---------------------------------------------------------------------------
-- Los hechos que mira Claude
-- ---------------------------------------------------------------------------

create function public.agent_open_facts_internal(p_tenant_id uuid, p_subject text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_local timestamp := clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id);
  v_customer uuid := case when p_subject like 'customer:%' then split_part(p_subject, ':', 2)::uuid end;
  v_first timestamptz;
  v_jobs uuid[];
  v_loose record;
begin
  select min(item.left_at) into v_first
    from public.agent_open_items_internal(p_tenant_id) item where item.subject = p_subject;
  if v_first is null then
    return null;
  end if;

  -- Los trabajos de esos pendientes, los abiertos del cliente y los que se
  -- cerraron después de dejarlos.
  select coalesce(array_agg(picked.id), '{}') into v_jobs
    from (
      select job.id
        from public.mechanic_jobs job
       where job.tenant_id = p_tenant_id and job.deleted_at is null
         and (job.id in (select item.job_id from public.agent_open_items_internal(p_tenant_id) item where item.subject = p_subject)
              or (v_customer is not null and job.customer_id = v_customer
                  and (job.status not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO') or job.updated_at > v_first)))
       order by job.created_at desc
       limit 5) picked;

  select item.title, item.left_at into v_loose
    from public.agent_open_items_internal(p_tenant_id) item where p_subject like 'task:%' and item.subject = p_subject limit 1;

  return jsonb_strip_nulls(jsonb_build_object(
    'ahora', to_char(v_local, 'YYYY-MM-DD HH24:MI'),
    'dia', (array['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'])[extract(dow from v_local)::int + 1],
    'pendientes', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'id', item.item_id,
               'titulo', item.title,
               'detalle', left(item.detail, 900),
               'cita', item.quote,
               'dejado', public.chat_review_stamp_internal(item.left_at),
               'lo_dejo', case when item.by_claude then 'Claude' else 'una persona' end,
               'para', public.chat_review_stamp_internal(item.due),
               'trabajo', (select job.job_number from public.mechanic_jobs job where job.id = item.job_id and job.tenant_id = p_tenant_id),
               'visto_antes', (
                 select jsonb_strip_nulls(jsonb_build_object(
                          'cuando', public.chat_review_stamp_internal(seen.created_at),
                          'falta', seen.missing,
                          'reabierto', case when seen.reopened_at is not null
                            then 'Se había dado por hecho y una persona lo volvió a abrir' end))
                   from public.agent_open_verdicts seen
                  where seen.tenant_id = p_tenant_id and seen.item_kind = item.item_kind and seen.item_id = item.item_id
                  order by (seen.reopened_at is not null) desc, seen.created_at desc
                  limit 1)
             )) order by item.left_at)
        from (select * from public.agent_open_items_internal(p_tenant_id) open_item
               where open_item.subject = p_subject order by open_item.left_at limit 12) item),
    'trabajos', (
      select jsonb_agg(public.chat_review_job_card_internal(job) order by job.created_at desc)
        from public.mechanic_jobs job where job.tenant_id = p_tenant_id and job.id = any (v_jobs)),
    'bicicletas', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'bici', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''),
               'tipo', bike.bike_type, 'color', bike.color,
               'ficha_cambiada', public.chat_review_stamp_internal(bike.updated_at))) order by bike.updated_at desc)
        from public.bikes bike
       where bike.tenant_id = p_tenant_id
         and (bike.customer_id = v_customer
              or bike.id in (select job.bike_id from public.mechanic_jobs job where job.tenant_id = p_tenant_id and job.id = any (v_jobs)))),
    'mensajes', (
      select jsonb_agg(message.item order by message.at, message.n)
        from (
          select m.created_at as at, m.message_sequence as n, public.chat_review_message_json_internal(m) - 'id' as item
            from public.whatsapp_conversation_bindings binding
            join public.messages m on m.conversation_id = binding.conversation_id and m.tenant_id = binding.tenant_id
           where v_customer is not null and binding.tenant_id = p_tenant_id and binding.customer_id = v_customer
             and coalesce(m.type, 'text') <> 'system' and m.created_at > v_first - interval '3 days'
           order by m.created_at desc, m.message_sequence desc
           limit 60) message),
    'compras_despues', (
      select jsonb_agg(jsonb_build_object('cuando', public.chat_review_stamp_internal(bought.bought_at),
               'producto', bought.product, 'cantidad', bought.quantity) order by bought.bought_at)
        from public.agent_open_purchases_internal(p_tenant_id, v_loose.title, v_loose.left_at) bought
       where v_loose.title is not null),
    'trabajos_que_nombra', (
      select jsonb_agg(public.chat_review_job_card_internal(job))
        from public.agent_open_named_jobs_internal(p_tenant_id, v_loose.title, v_loose.left_at) job
       where v_loose.title is not null)
  ));
end;
$function$;

-- ---------------------------------------------------------------------------
-- Volver a mirar
-- ---------------------------------------------------------------------------

-- Los clientes con algo pendiente donde algo se movió desde la última vez. Si nada
-- se movió no sale: no hay nada nuevo que preguntar.
create function public.agent_open_due_internal(p_tenant_id uuid, p_subjects text[], p_force boolean)
returns table (tenant_id uuid, subject text, moved_at timestamptz, mode text)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with tenants as (
    select distinct setting.tenant_id, public.agent_open_checks_mode_internal(setting.tenant_id) as mode
      from public.company_settings setting
     where setting.key = 'chat_review_mode' and (p_tenant_id is null or setting.tenant_id = p_tenant_id)
  ), subjects as (
    select tenants.tenant_id, tenants.mode, item.subject, min(item.left_at) as first_left_at,
           -- Lo último que se dejó y todavía nadie volvió a mirar.
           max(item.left_at) filter (where not exists (
             select 1 from public.agent_open_verdicts seen
              where seen.tenant_id = tenants.tenant_id and seen.item_kind = item.item_kind and seen.item_id = item.item_id)) as fresh_left_at
      from tenants
      cross join lateral public.agent_open_items_internal(tenants.tenant_id) item
     where p_subjects is null or item.subject = any (p_subjects)
     group by 1, 2, 3
  ), moved as (
    select subjects.*, public.agent_open_moved_internal(subjects.tenant_id, subjects.subject) as moved_at,
           (select max(done.moved_at) from public.agent_open_checks done
             where done.tenant_id = subjects.tenant_id and done.subject = subjects.subject and done.state = 'done') as seen_to
      from subjects
  )
  select moved.tenant_id, moved.subject, coalesce(moved.moved_at, moved.first_left_at), moved.mode
    from moved
   where (p_force
          or (moved.mode <> 'off'
              -- Algo pasó después de dejarlo, y después de la última vez.
              and moved.moved_at > moved.first_left_at
              and (moved.seen_to is null or moved.moved_at > moved.seen_to or moved.moved_at > moved.fresh_left_at)
              -- Con calma: nadie está escribiendo ni guardando en este momento.
              and moved.moved_at < clock_timestamp() - interval '4 minutes'))
     and not exists (
       select 1 from public.agent_open_checks busy
        where busy.tenant_id = moved.tenant_id and busy.subject = moved.subject
          and (busy.state in ('dispatched', 'running')
               or (not p_force and busy.state = 'failed' and busy.finished_at > clock_timestamp() - interval '30 minutes')))
   order by moved.moved_at desc nulls last
$function$;

create function public.dispatch_agent_open_checks(p_tenant_id uuid default null, p_subjects text[] default null,
  p_force boolean default false, p_model text default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_row record;
  v_token text;
  v_check uuid;
  v_count integer := 0;
begin
  select * into v_runtime from public.chat_review_runtime runtime where runtime.singleton;
  if not found then
    return 0;
  end if;
  if not p_force and (not v_runtime.enabled
       or extract(hour from clock_timestamp() at time zone 'America/Santiago') not between 9 and 20) then
    return 0;
  end if;

  update public.agent_open_checks stuck
     set state = 'failed', error_code = coalesce(stuck.error_code, 'timeout'), token_hash = null, lease_until = null,
         finished_at = clock_timestamp()
   where stuck.state in ('dispatched', 'running') and stuck.lease_until < clock_timestamp();

  for v_row in
    select * from public.agent_open_due_internal(p_tenant_id, p_subjects, p_force) limit case when p_force then 40 else 6 end
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.agent_open_checks (tenant_id, subject, mode, token_hash, lease_until, moved_at, asked_model)
    values (v_row.tenant_id, v_row.subject, case when v_row.mode = 'on' then 'on' else 'shadow' end,
            encode(extensions.digest(v_token, 'sha256'), 'hex'), clock_timestamp() + interval '2 minutes', v_row.moved_at, p_model)
    returning id into v_check;
    perform net.http_post(
      url := v_runtime.endpoint,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('check_id', v_check, 'token', v_token),
      timeout_milliseconds := 10000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

create function public.redeem_agent_open_check(p_check_id uuid, p_token text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_check public.agent_open_checks%rowtype;
  v_facts jsonb;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'agent-open-check requiere service role' using errcode = '42501';
  end if;
  update public.agent_open_checks ticket
     set state = 'running', token_hash = null, started_at = clock_timestamp(), lease_until = clock_timestamp() + interval '3 minutes'
   where ticket.id = p_check_id and ticket.state = 'dispatched' and ticket.lease_until > clock_timestamp()
     and ticket.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning ticket.* into v_check;
  if not found then
    return null;
  end if;
  v_facts := public.agent_open_facts_internal(v_check.tenant_id, v_check.subject);
  if v_facts is null then
    -- Se resolvió entre que se pidió y se miró.
    update public.agent_open_checks ticket
       set state = 'done', finished_at = clock_timestamp(), lease_until = null where ticket.id = v_check.id;
    return null;
  end if;
  return jsonb_build_object('hechos', v_facts, 'modelo', v_check.asked_model);
end;
$function$;

-- Cierra lo que se vio hecho, si lo dejó Claude, hay un dato que lo prueba y
-- nadie lo había vuelto a abrir. Un reclamo espera siempre a una persona.
create function public.agent_open_apply_internal(p_verdict_id uuid)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_seen public.agent_open_verdicts%rowtype;
  v_text text;
  v_done boolean := false;
begin
  select * into v_seen from public.agent_open_verdicts seen where seen.id = p_verdict_id and seen.applied_at is null for update;
  if not found or v_seen.verdict not in ('done', 'gone') or not v_seen.by_claude or nullif(btrim(v_seen.proof), '') is null then
    return false;
  end if;
  if exists (select 1 from public.agent_open_verdicts again
              where again.tenant_id = v_seen.tenant_id and again.item_kind = v_seen.item_kind and again.item_id = v_seen.item_id
                and again.reopened_at is not null) then
    return false;
  end if;
  select lower(concat_ws(' ', item.title, item.detail, item.quote)) into v_text
    from public.agent_open_items_internal(v_seen.tenant_id) item
   where item.item_kind = v_seen.item_kind and item.item_id = v_seen.item_id;
  if v_text is null or v_text ~ '(reclam|sernac|devoluci|reembols|garant)' then
    return false;
  end if;

  if v_seen.item_kind = 'task' then
    update public.smart_tasks task
       set status = case v_seen.verdict when 'done' then 'completed' else 'cancelled' end
     where task.id = v_seen.item_id and task.tenant_id = v_seen.tenant_id and task.status in ('pending', 'in_progress', 'blocked');
    v_done := found;
    -- La propuesta de donde salió la tarea sabe por qué se cerró.
    update public.chat_review_actions action
       set result = action.result || jsonb_build_object('closed_reason', 'seen_' || v_seen.verdict, 'closed_at', clock_timestamp(),
                                                        'closed_proof', v_seen.proof)
     where action.tenant_id = v_seen.tenant_id and action.kind = 'task' and action.state = 'applied'
       and action.result->>'task_id' = v_seen.item_id::text and v_done;
  else
    update public.chat_review_actions action
       set state = 'skipped', dismissed_at = clock_timestamp(),
           result = action.result || jsonb_build_object('skip_reason', 'seen_' || v_seen.verdict, 'settled', true,
                                                        'closed_proof', v_seen.proof)
     where action.id = v_seen.item_id and action.tenant_id = v_seen.tenant_id and action.state = 'proposed';
    v_done := found;
  end if;
  if v_done then
    update public.agent_open_verdicts seen set applied_at = clock_timestamp() where seen.id = v_seen.id;
  end if;
  return v_done;
end;
$function$;

create function public.finish_agent_open_check(p_check_id uuid, p_result jsonb, p_usage jsonb, p_model text,
  p_cost_usd numeric, p_error_code text default null)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_check public.agent_open_checks%rowtype;
  v_item record;
  v_verdict uuid;
  v_seen integer := 0;
  v_closed integer := 0;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'agent-open-check requiere service role' using errcode = '42501';
  end if;
  select * into v_check from public.agent_open_checks ticket where ticket.id = p_check_id and ticket.state = 'running' for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_running');
  end if;
  if p_error_code is not null then
    update public.agent_open_checks ticket
       set state = 'failed', error_code = left(p_error_code, 80), usage = coalesce(p_usage, '{}'::jsonb), model = left(p_model, 80),
           cost_usd = p_cost_usd, lease_until = null, finished_at = clock_timestamp()
     where ticket.id = v_check.id;
    perform public.chat_review_notify_failure_internal(v_check.tenant_id, left(p_error_code, 80));
    return jsonb_build_object('ok', true, 'state', 'failed');
  end if;

  for v_item in
    select item.item_kind, item.item_id, item.title, item.by_claude, item.left_at,
           case said.value->>'estado' when 'hecho' then 'done' when 'no_corresponde' then 'gone' when 'no_se_ve' then 'unseen' else 'open' end as verdict,
           nullif(left(btrim(coalesce(said.value->>'prueba', '')), 300), '') as proof,
           public.chat_review_local_time_internal(said.value->>'cuando') as proof_at,
           nullif(left(btrim(coalesce(said.value->>'falta', '')), 200), '') as missing
      from jsonb_array_elements(case when jsonb_typeof(p_result->'pendientes') = 'array' then p_result->'pendientes' else '[]'::jsonb end) said(value)
      join public.agent_open_items_internal(v_check.tenant_id) item
        on item.subject = v_check.subject and item.item_id::text = said.value->>'id'
     limit 20
  loop
    -- Sin un dato, o con uno de antes de dejarlo, sigue pendiente: lo anterior ya
    -- se sabía. Lo que ya no corresponde puede venir de antes.
    if (v_item.verdict in ('done', 'gone') and v_item.proof is null)
       or (v_item.verdict = 'done' and (v_item.proof_at is null or v_item.proof_at < v_item.left_at - interval '2 minutes'
                                        or v_item.proof_at > clock_timestamp() + interval '2 minutes')) then
      v_item.verdict := 'open';
    end if;
    insert into public.agent_open_verdicts (tenant_id, check_id, item_kind, item_id, title, by_claude, verdict, proof, proof_at, missing)
    values (v_check.tenant_id, v_check.id, v_item.item_kind, v_item.item_id, v_item.title, v_item.by_claude, v_item.verdict,
            v_item.proof, v_item.proof_at, v_item.missing)
    on conflict (check_id, item_kind, item_id) do nothing
    returning id into v_verdict;
    if v_verdict is null then
      continue;
    end if;
    v_seen := v_seen + 1;
    if v_check.mode = 'on' and public.agent_open_apply_internal(v_verdict) then
      v_closed := v_closed + 1;
    end if;
    v_verdict := null;
  end loop;

  update public.agent_open_checks ticket
     set state = 'done', usage = coalesce(p_usage, '{}'::jsonb) || jsonb_build_object('vistos', v_seen, 'cerrados', v_closed),
         model = left(p_model, 80), cost_usd = p_cost_usd, lease_until = null, finished_at = clock_timestamp()
   where ticket.id = v_check.id;
  return jsonb_build_object('ok', true, 'state', 'done', 'seen', v_seen, 'closed', v_closed);
end;
$function$;

-- Una persona dice que no estaba hecho: vuelve a la lista y no se cierra más solo.
create function public.agent_open_reopen_v1(p_verdict_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_seen public.agent_open_verdicts%rowtype;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_open_forbidden' using errcode = '42501';
  end if;
  select * into v_seen from public.agent_open_verdicts seen
   where seen.id = p_verdict_id and seen.tenant_id = v_tenant and seen.applied_at is not null for update;
  if not found then
    raise exception 'agent_open_not_found' using errcode = 'P0002';
  end if;
  if v_seen.reopened_at is null then
    if v_seen.item_kind = 'task' then
      update public.smart_tasks task set status = 'pending'
       where task.id = v_seen.item_id and task.tenant_id = v_tenant and task.status in ('completed', 'cancelled');
      update public.chat_review_actions action
         set result = action.result - 'closed_reason' - 'closed_at' - 'closed_proof'
       where action.tenant_id = v_tenant and action.kind = 'task' and action.state = 'applied'
         and action.result->>'task_id' = v_seen.item_id::text;
    else
      update public.chat_review_actions action
         set state = 'proposed', dismissed_at = null, dismissed_by = null,
             result = action.result - 'skip_reason' - 'settled' - 'closed_proof'
       where action.id = v_seen.item_id and action.tenant_id = v_tenant and action.state = 'skipped';
    end if;
    update public.agent_open_verdicts seen set reopened_at = clock_timestamp(), reopened_by = auth.uid() where seen.id = v_seen.id;
  end if;
  return jsonb_build_object('id', v_seen.id, 'item_kind', v_seen.item_kind, 'item_id', v_seen.item_id);
end;
$function$;

-- ---------------------------------------------------------------------------
-- Lo que gasta cuenta en el mismo medidor
-- ---------------------------------------------------------------------------

do $patch$
declare
  v_def text := pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure);
  v_from text := $a$        and reply.cost_usd is not null),$a$;
  v_to text := $b$        and reply.cost_usd is not null)
    + (select coalesce(sum(round(seen.cost_usd * 1000000)), 0)::bigint
       from public.agent_open_checks seen
      where seen.tenant_id = p_tenant_id
        and seen.dispatched_at >= p_since
        and seen.cost_usd is not null),$b$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'ai_claude_spend no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);
end;
$patch$;

revoke all on function public.agent_open_checks_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_items_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_words_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_purchases_internal(uuid, text, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_named_jobs_internal(uuid, text, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_moved_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_facts_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_apply_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_due_internal(uuid, text[], boolean) from public, anon, authenticated, service_role;
revoke all on function public.dispatch_agent_open_checks(uuid, text[], boolean, text) from public, anon, authenticated, service_role;
revoke all on function public.redeem_agent_open_check(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.finish_agent_open_check(uuid, jsonb, jsonb, text, numeric, text) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_reopen_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.redeem_agent_open_check(uuid, text) to service_role;
grant execute on function public.finish_agent_open_check(uuid, jsonb, jsonb, text, numeric, text) to service_role;
grant execute on function public.agent_open_reopen_v1(uuid) to authenticated;

-- A cualquier hora del taller, cada cinco minutos, cruzado con la lectura de los
-- chats para no caer en el mismo minuto.
do $cron$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('vinabike_agent_open_checks', '3-59/5 * * * *', 'select public.dispatch_agent_open_checks();');
  end if;
end;
$cron$;

commit;
