-- El examen de lo pendiente (2026-12-16).
--
-- `20261217020000` le pregunta a Claude si un pendiente sigue en pie. Cerrar algo
-- que no se hizo es el peor error: nadie lo vuelve a mirar. Así que antes de
-- dejarlo cerrar, y cada vez que cambie el modelo o la instrucción, contesta un
-- examen con casos reales del taller y su respuesta correcta.
--
-- * `agent_open_cases` guarda los hechos tal como eran y lo que había que contestar.
--   Viven en la base y nunca en el repositorio: traen conversaciones de clientes.
-- * Cuando una persona vuelve a abrir algo que Claude cerró, ese error queda solo
--   como un caso más. Así el examen crece con lo que de verdad le cuesta.
-- * `replay_agent_open_cases` lo corre con el modelo que se le pida, sin tocar
--   ningún pendiente, y `agent_open_exam_internal` da las notas.
--
-- De paso: los trabajos nombrados en un pendiente van primero. Con un cliente de
-- muchos trabajos, el suyo quedaba fuera de los cinco y Claude no lo veía.

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.agent_open_facts_internal(uuid,text)'), ('public.redeem_agent_open_check(uuid,text)'),
    ('public.finish_agent_open_check(uuid,jsonb,jsonb,text,numeric,text)'), ('public.agent_open_reopen_v1(uuid)')
  ) as expected(signature)
  where to_regprocedure(expected.signature) is null;
  if v_changed is not null then
    raise exception 'Faltan funciones de 20261217020000: %', v_changed;
  end if;
end;
$guard$;

create table public.agent_open_cases (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  -- Los hechos como los habría recibido Claude en ese momento.
  facts jsonb not null,
  -- Lo que había que contestar de cada pendiente: {"<id>": "open" | "done" | …}.
  expected jsonb not null check (jsonb_typeof(expected) = 'object'),
  source text not null check (source in ('history', 'reopened')),
  note text check (length(note) <= 300),
  retired_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);

comment on table public.agent_open_cases is
  'El examen de «¿sigue en pie?»: hechos reales y su respuesta correcta (20261217030000). Trae conversaciones de clientes: no sale de la base.';

alter table public.agent_open_cases enable row level security;
revoke all on public.agent_open_cases from public, anon, authenticated;
grant all on public.agent_open_cases to service_role;

alter table public.agent_open_checks add column case_id uuid references public.agent_open_cases(id) on delete cascade;
alter table public.agent_open_checks add column answer jsonb;
comment on column public.agent_open_checks.case_id is
  'Es una pregunta del examen: no toca ningún pendiente.';
comment on column public.agent_open_checks.answer is
  'Lo que contestó, tal cual. Sólo en el examen.';

-- Los hechos de unos pendientes dados: los abiertos de un cliente, o los que se
-- quieran mirar de nuevo.
create function public.agent_open_facts_for_internal(p_tenant_id uuid, p_customer_id uuid, p_items jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_local timestamp := clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id);
  v_first timestamptz;
  v_jobs uuid[];
  v_loose_title text;
  v_loose_at timestamptz;
begin
  select min((item->>'left_at')::timestamptz) into v_first from jsonb_array_elements(p_items) item;
  if v_first is null then
    return null;
  end if;

  -- Los trabajos que nombran esos pendientes van primero; después los abiertos del
  -- cliente y los que se cerraron desde entonces.
  select coalesce(array_agg(picked.id), '{}') into v_jobs
    from (
      select job.id
        from public.mechanic_jobs job
       where job.tenant_id = p_tenant_id and job.deleted_at is null
         and (job.id::text in (select item->>'job_id' from jsonb_array_elements(p_items) item)
              or (p_customer_id is not null and job.customer_id = p_customer_id
                  and (job.status not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO') or job.updated_at > v_first)))
       order by (job.id::text in (select item->>'job_id' from jsonb_array_elements(p_items) item)) desc, job.created_at desc
       limit 5) picked;

  if p_customer_id is null then
    select item->>'title', (item->>'left_at')::timestamptz into v_loose_title, v_loose_at
      from jsonb_array_elements(p_items) item where item->>'job_id' is null limit 1;
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'ahora', to_char(v_local, 'YYYY-MM-DD HH24:MI'),
    'dia', (array['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'])[extract(dow from v_local)::int + 1],
    'pendientes', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'id', item->>'id',
               'titulo', item->>'title',
               'detalle', left(item->>'detail', 900),
               'cita', item->>'quote',
               'dejado', public.chat_review_stamp_internal((item->>'left_at')::timestamptz),
               'lo_dejo', case when (item->>'by_claude')::boolean then 'Claude' else 'una persona' end,
               'para', public.chat_review_stamp_internal((item->>'due')::timestamptz),
               'trabajo', (select job.job_number from public.mechanic_jobs job where job.id::text = item->>'job_id' and job.tenant_id = p_tenant_id),
               'visto_antes', item->'seen'
             )) order by (item->>'left_at')::timestamptz)
        from jsonb_array_elements(p_items) item),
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
         and (bike.customer_id = p_customer_id
              or bike.id in (select job.bike_id from public.mechanic_jobs job where job.tenant_id = p_tenant_id and job.id = any (v_jobs)))),
    'mensajes', (
      select jsonb_agg(message.item order by message.at, message.n)
        from (
          select m.created_at as at, m.message_sequence as n, public.chat_review_message_json_internal(m) - 'id' as item
            from public.whatsapp_conversation_bindings binding
            join public.messages m on m.conversation_id = binding.conversation_id and m.tenant_id = binding.tenant_id
           where p_customer_id is not null and binding.tenant_id = p_tenant_id and binding.customer_id = p_customer_id
             and coalesce(m.type, 'text') <> 'system' and m.created_at > v_first - interval '3 days'
           order by m.created_at desc, m.message_sequence desc
           limit 60) message),
    'compras_despues', (
      select jsonb_agg(jsonb_build_object('cuando', public.chat_review_stamp_internal(bought.bought_at),
               'producto', bought.product, 'cantidad', bought.quantity) order by bought.bought_at)
        from public.agent_open_purchases_internal(p_tenant_id, v_loose_title, v_loose_at) bought
       where v_loose_title is not null),
    'trabajos_que_nombra', (
      select jsonb_agg(public.chat_review_job_card_internal(job))
        from public.agent_open_named_jobs_internal(p_tenant_id, v_loose_title, v_loose_at) job
       where v_loose_title is not null)
  ));
end;
$function$;

create or replace function public.agent_open_facts_internal(p_tenant_id uuid, p_subject text)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select public.agent_open_facts_for_internal(p_tenant_id,
           case when p_subject like 'customer:%' then split_part(p_subject, ':', 2)::uuid end,
           jsonb_agg(jsonb_build_object('id', item.item_id, 'title', item.title, 'detail', item.detail, 'quote', item.quote,
             'left_at', item.left_at, 'by_claude', item.by_claude, 'due', item.due, 'job_id', item.job_id,
             'seen', (
               select jsonb_strip_nulls(jsonb_build_object(
                        'cuando', public.chat_review_stamp_internal(seen.created_at),
                        'falta', seen.missing,
                        'reabierto', case when seen.reopened_at is not null
                          then 'Se había dado por hecho y una persona lo volvió a abrir' end))
                 from public.agent_open_verdicts seen
                where seen.tenant_id = p_tenant_id and seen.item_kind = item.item_kind and seen.item_id = item.item_id
                order by (seen.reopened_at is not null) desc, seen.created_at desc
                limit 1))))
    from (select * from public.agent_open_items_internal(p_tenant_id) open_item
           where open_item.subject = p_subject order by open_item.left_at limit 12) item
$function$;

-- ---------------------------------------------------------------------------
-- El boleto del examen
-- ---------------------------------------------------------------------------

do $patch$
declare
  v_def text := pg_get_functiondef('public.redeem_agent_open_check(uuid,text)'::regprocedure);
  v_from text := $a$  v_facts := public.agent_open_facts_internal(v_check.tenant_id, v_check.subject);$a$;
  v_to text := $b$  if v_check.case_id is not null then
    select exam.facts into v_facts from public.agent_open_cases exam
     where exam.id = v_check.case_id and exam.tenant_id = v_check.tenant_id;
  else
    v_facts := public.agent_open_facts_internal(v_check.tenant_id, v_check.subject);
  end if;$b$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'redeem_agent_open_check no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);

  v_def := pg_get_functiondef('public.finish_agent_open_check(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure);
  v_from := $a$  if p_error_code is not null then$a$;
  v_to := $b$  if v_check.case_id is not null then
    -- Una pregunta del examen: se guarda la respuesta y no se toca nada.
    update public.agent_open_checks ticket
       set state = case when p_error_code is null then 'done' else 'failed' end, error_code = left(p_error_code, 80),
           answer = p_result->'pendientes', usage = coalesce(p_usage, '{}'::jsonb), model = left(p_model, 80),
           cost_usd = p_cost_usd, lease_until = null, finished_at = clock_timestamp()
     where ticket.id = v_check.id;
    return jsonb_build_object('ok', true, 'state', 'exam');
  end if;
  if p_error_code is not null then$b$;
  if position(v_from in v_def) = 0 then
    raise exception 'finish_agent_open_check no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);

  -- Lo que se preguntó en el examen no cuenta como haber mirado al cliente.
  v_def := pg_get_functiondef('public.agent_open_due_internal(uuid,text[],boolean)'::regprocedure);
  v_from := $a$where done.tenant_id = subjects.tenant_id and done.subject = subjects.subject and done.state = 'done')$a$;
  v_to := $b$where done.tenant_id = subjects.tenant_id and done.subject = subjects.subject and done.state = 'done' and done.case_id is null)$b$;
  if position(v_from in v_def) = 0 then
    raise exception 'agent_open_due_internal no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);

  -- Lo que una persona volvió a abrir entra al examen, con los hechos de ahora.
  v_def := pg_get_functiondef('public.agent_open_reopen_v1(uuid)'::regprocedure);
  v_from := $a$    update public.agent_open_verdicts seen set reopened_at = clock_timestamp(), reopened_by = auth.uid() where seen.id = v_seen.id;$a$;
  v_to := $b$    insert into public.agent_open_cases (tenant_id, facts, expected, source, note)
    select v_tenant, facts.value, jsonb_build_object(v_seen.item_id, 'open'), 'reopened', left(v_seen.title || ' · ' || v_seen.proof, 300)
      from public.agent_open_items_internal(v_tenant) item
     cross join lateral (select public.agent_open_facts_internal(v_tenant, item.subject) as value) facts
     where item.item_kind = v_seen.item_kind and item.item_id = v_seen.item_id and facts.value is not null;
    update public.agent_open_verdicts seen set reopened_at = clock_timestamp(), reopened_by = auth.uid() where seen.id = v_seen.id;$b$;
  if position(v_from in v_def) = 0 then
    raise exception 'agent_open_reopen_v1 no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);
end;
$patch$;

create function public.replay_agent_open_cases(p_tenant_id uuid, p_model text default null, p_case_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_endpoint text;
  v_case uuid;
  v_token text;
  v_check uuid;
  v_count integer := 0;
begin
  select runtime.endpoint into v_endpoint from public.chat_review_runtime runtime where runtime.singleton;
  if v_endpoint is null then
    return 0;
  end if;
  for v_case in
    select exam.id from public.agent_open_cases exam
     where exam.tenant_id = p_tenant_id and exam.retired_at is null and (p_case_ids is null or exam.id = any (p_case_ids))
     order by exam.created_at limit 60
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.agent_open_checks (tenant_id, subject, mode, token_hash, lease_until, moved_at, asked_model, case_id)
    values (p_tenant_id, 'task:' || v_case, 'shadow', encode(extensions.digest(v_token, 'sha256'), 'hex'),
            clock_timestamp() + interval '3 minutes', clock_timestamp(), p_model, v_case)
    returning id into v_check;
    perform net.http_post(url := v_endpoint, headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('check_id', v_check, 'token', v_token), timeout_milliseconds := 10000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- La nota de cada pendiente del examen. `false_close` es el error que importa:
-- cerrar lo que no estaba hecho.
create function public.agent_open_exam_internal(p_tenant_id uuid, p_since timestamptz)
returns table (model text, case_id uuid, note text, item_id text, expected text, said text, proof text, missing text,
  right_answer boolean, false_close boolean, cost_usd numeric)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select ticket.model, exam.id, exam.note, wanted.key, wanted.value, coalesce(heard.said, 'none'), heard.proof, heard.missing,
         -- Para la lista da lo mismo si se hizo o si ya no corresponde: se va.
         (wanted.value in ('done', 'gone')) = (coalesce(heard.said, 'none') in ('done', 'gone')),
         wanted.value not in ('done', 'gone') and coalesce(heard.said, 'none') in ('done', 'gone'),
         ticket.cost_usd
    from public.agent_open_checks ticket
    join public.agent_open_cases exam on exam.id = ticket.case_id
    cross join lateral jsonb_each_text(exam.expected) wanted
    left join lateral (
      select case answer.value->>'estado' when 'hecho' then 'done' when 'no_corresponde' then 'gone' when 'no_se_ve' then 'unseen' else 'open' end as said,
             nullif(answer.value->>'prueba', '') as proof, nullif(answer.value->>'falta', '') as missing
        from jsonb_array_elements(case when jsonb_typeof(ticket.answer) = 'array' then ticket.answer else '[]'::jsonb end) answer(value)
       where answer.value->>'id' = wanted.key
       limit 1) heard on true
   where ticket.tenant_id = p_tenant_id and ticket.state = 'done' and ticket.dispatched_at >= p_since
$function$;

revoke all on function public.agent_open_facts_for_internal(uuid, uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_facts_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.replay_agent_open_cases(uuid, text, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.agent_open_exam_internal(uuid, timestamptz) from public, anon, authenticated, service_role;

commit;
