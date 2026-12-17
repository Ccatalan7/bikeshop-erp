-- El examen de la lectura de los chats (2026-12-17).
--
-- Claude lee cada conversación con una instrucción larga, y cambiarla para un caso puede
-- echar a perder otro. Lo pendiente ya tenía su examen (`agent_open_cases`,
-- 20261217030000); la lectura de los chats, no. Desde aquí ningún cambio de la instrucción
-- ni del modelo sale sin correrlo.
--
-- * `chat_review_cases` guarda lo que Claude habría recibido en ese momento y lo que tenía
--   que dejar (`debe`) y lo que no (`nunca`). Vive en la base y nunca en el repositorio:
--   trae conversaciones de clientes.
-- * `replay_chat_review_cases` lo corre por la misma función de siempre. Una corrida no es
--   una revisión: tiene su tabla, no toca ningún trabajo y no cuenta como haber leído ese
--   chat. `chat_review_exam_internal` da las notas.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217190000_chat_review_exam.sql

begin;

set local lock_timeout = '5s';

create table public.chat_review_cases (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  context jsonb not null check (jsonb_typeof(context) = 'object'),
  -- {"debe": [{"tipo": "tarea", "tarea_tipo": "ajustar", "lineas": ["cadena"]}], "nunca": [{"tipo": "aprobacion_presupuesto"}]}
  expected jsonb not null check (jsonb_typeof(expected) = 'object'),
  note text not null check (length(note) <= 300),
  retired_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);
comment on table public.chat_review_cases is
  'El examen de la lectura de los chats: conversaciones reales y lo que había que dejar (20261217190000). No sale de la base.';

create table public.chat_review_case_runs (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  case_id uuid not null references public.chat_review_cases(id) on delete cascade,
  state text not null default 'dispatched' check (state in ('dispatched', 'running', 'done', 'failed')),
  token_hash text,
  lease_until timestamptz,
  answer jsonb,
  usage jsonb not null default '{}'::jsonb,
  model text,
  cost_usd numeric,
  error_code text,
  dispatched_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz
);
comment on table public.chat_review_case_runs is
  'Cada vez que Claude contestó una pregunta del examen de los chats, tal cual (20261217190000).';
create index chat_review_case_runs_case on public.chat_review_case_runs (case_id, dispatched_at desc);

alter table public.chat_review_cases enable row level security;
alter table public.chat_review_case_runs enable row level security;
revoke all on public.chat_review_cases, public.chat_review_case_runs from public, anon, authenticated;
grant all on public.chat_review_cases, public.chat_review_case_runs to service_role;

-- El boleto de una pregunta: lo canjea la misma función que revisa los chats.
create function public.redeem_chat_review_case_internal(p_run_id uuid, p_token text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_run public.chat_review_case_runs%rowtype;
begin
  update public.chat_review_case_runs run
     set state = 'running', token_hash = null, lease_until = clock_timestamp() + interval '6 minutes'
   where run.id = p_run_id and run.state = 'dispatched' and run.lease_until > clock_timestamp()
     and run.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning run.* into v_run;
  if not found then
    return null;
  end if;
  return (select exam.context from public.chat_review_cases exam where exam.id = v_run.case_id);
end;
$$;

create function public.finish_chat_review_case_internal(
  p_run_id uuid, p_result jsonb, p_usage jsonb, p_model text, p_cost_usd numeric, p_error_code text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  update public.chat_review_case_runs run
     set state = case when p_error_code is null then 'done' else 'failed' end, error_code = left(p_error_code, 80),
         answer = p_result, usage = coalesce(p_usage, '{}'::jsonb), model = left(p_model, 80), cost_usd = p_cost_usd,
         lease_until = null, finished_at = clock_timestamp()
   where run.id = p_run_id and run.state = 'running';
  return case when found then jsonb_build_object('ok', true, 'state', 'exam')
              else jsonb_build_object('ok', false, 'error', 'not_running') end;
end;
$$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.redeem_chat_review(uuid,text)'::regprocedure);
  v_from text := $a$  returning review.* into v_review;
  if not found then
    return null;
  end if;$a$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'redeem_chat_review no tiene las líneas esperadas';
  end if;
  execute replace(v_def, v_from, $b$  returning review.* into v_review;
  if not found then
    -- Una pregunta del examen trae lo que se leyó ese día (20261217190000).
    return public.redeem_chat_review_case_internal(p_review_id, p_token);
  end if;$b$);

  v_def := pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure);
  v_from := $a$    return jsonb_build_object('ok', false, 'error', 'not_running');$a$;
  if position(v_from in v_def) = 0 then
    raise exception 'finish_chat_review no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from,
    $b$    return public.finish_chat_review_case_internal(p_review_id, p_result, p_usage, p_model, p_cost_usd, p_error_code);$b$);

  v_def := pg_get_functiondef('public.chat_review_lookup(uuid,text,jsonb)'::regprocedure);
  v_from := $a$    return jsonb_build_object('error', 'La revisión ya terminó.');$a$;
  if position(v_from in v_def) = 0 then
    raise exception 'chat_review_lookup no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, $b$    -- El ERP de hoy no es el de ese día.
    return jsonb_build_object('error', case
      when exists (select 1 from public.chat_review_case_runs run where run.id = p_review_id and run.state = 'running')
      then 'Esa consulta no está disponible ahora: decide con lo que tienes.' else 'La revisión ya terminó.' end);$b$);

  -- Lo que cuesta el examen también es gasto de Claude.
  v_def := pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure);
  v_from := $a$        and seen.cost_usd is not null),$a$;
  if position(v_from in v_def) = 0 then
    raise exception 'ai_claude_spend no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, $b$        and seen.cost_usd is not null)
    + (select coalesce(sum(round(run.cost_usd * 1000000)), 0)::bigint
       from public.chat_review_case_runs run
      where run.tenant_id = p_tenant_id
        and run.dispatched_at >= p_since
        and run.cost_usd is not null),$b$);
end;
$patch$;

create function public.replay_chat_review_cases(p_tenant_id uuid, p_case_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_endpoint text;
  v_case uuid;
  v_token text;
  v_run uuid;
  v_count integer := 0;
begin
  select runtime.endpoint into v_endpoint from public.chat_review_runtime runtime where runtime.singleton;
  if v_endpoint is null then
    return 0;
  end if;
  for v_case in
    select exam.id from public.chat_review_cases exam
     where exam.tenant_id = p_tenant_id and exam.retired_at is null and (p_case_ids is null or exam.id = any (p_case_ids))
     order by exam.created_at, exam.id limit 60
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.chat_review_case_runs (tenant_id, case_id, token_hash, lease_until)
    values (p_tenant_id, v_case, encode(extensions.digest(v_token, 'sha256'), 'hex'), clock_timestamp() + interval '3 minutes')
    returning id into v_run;
    perform net.http_post(url := v_endpoint, headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('review_id', v_run, 'token', v_token), timeout_milliseconds := 10000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- Si una acción es la que se esperaba: el mismo tipo, y las líneas que tenía que traer o
-- que no podía traer. Un campo puede aceptar más de un valor.
create function public.chat_review_case_matches_internal(p_action jsonb, p_wanted jsonb)
returns boolean
language sql
immutable
set search_path to 'public', 'pg_temp'
as $$
  select not exists (
           select 1 from jsonb_each(p_wanted) field(key, value)
            where field.key not in ('lineas', 'sin_lineas')
              and not (case when jsonb_typeof(field.value) = 'array' then field.value ? (p_action->>field.key)
                            else field.value #>> '{}' = p_action->>field.key end))
     and not exists (
           select 1 from jsonb_array_elements_text(coalesce(p_wanted->'lineas', '[]'::jsonb)) name
            where not exists (select 1 from jsonb_array_elements(coalesce(p_action->'lineas', '[]'::jsonb)) line
                               where public.unaccent(lower(line->>'nombre')) like '%' || public.unaccent(lower(name)) || '%'))
     and not exists (
           select 1 from jsonb_array_elements_text(coalesce(p_wanted->'sin_lineas', '[]'::jsonb)) name
             join jsonb_array_elements(coalesce(p_action->'lineas', '[]'::jsonb)) line
               on public.unaccent(lower(line->>'nombre')) like '%' || public.unaccent(lower(name)) || '%')
$$;

create function public.chat_review_exam_internal(p_tenant_id uuid, p_since timestamptz)
returns table (model text, case_id uuid, note text, right_answer boolean, missed jsonb, extra jsonb, said text, error_code text, cost_usd numeric)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select run.model, exam.id, exam.note, run.state = 'done' and mark.missed is null and mark.extra is null, mark.missed, mark.extra,
         mark.said, run.error_code, run.cost_usd
    from public.chat_review_case_runs run
    join public.chat_review_cases exam on exam.id = run.case_id
    cross join lateral (
      select case when jsonb_typeof(run.answer->'acciones') = 'array' then run.answer->'acciones' else '[]'::jsonb end as actions) heard
    cross join lateral (
      select (select jsonb_agg(wanted) from jsonb_array_elements(coalesce(exam.expected->'debe', '[]'::jsonb)) wanted
               where not exists (select 1 from jsonb_array_elements(heard.actions) action
                                  where public.chat_review_case_matches_internal(action, wanted))) as missed,
             (select jsonb_agg(wanted) from jsonb_array_elements(coalesce(exam.expected->'nunca', '[]'::jsonb)) wanted
               where exists (select 1 from jsonb_array_elements(heard.actions) action
                              where public.chat_review_case_matches_internal(action, wanted))) as extra,
             (select string_agg(concat_ws(' ', case action->>'tipo' when 'tarea' then action->>'tarea_tipo' else action->>'tipo' end,
                                  nullif(action->>'paso', 'no_aplica'), action->>'seguridad', nullif(action->>'tarea_titulo', ''),
                                  (select '[' || string_agg(line->>'nombre', ', ') || ']' from jsonb_array_elements(action->'lineas') line)), E'\n')
                from jsonb_array_elements(heard.actions) action) as said) mark
   where run.tenant_id = p_tenant_id and run.state in ('done', 'failed') and run.dispatched_at >= p_since
$$;

revoke all on function public.redeem_chat_review_case_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.finish_chat_review_case_internal(uuid, jsonb, jsonb, text, numeric, text) from public, anon, authenticated, service_role;
revoke all on function public.replay_chat_review_cases(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_case_matches_internal(jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_exam_internal(uuid, timestamptz) from public, anon, authenticated, service_role;

commit;
