-- La franja cuenta trabajos por tipo y los libros miraban sólo cotizaciones
-- en ciertos estados. Ninguna de esas cifras cuenta lo que falta por hacer.
-- Cada lectura conserva sus filtros y sus filas. Aparte va la misma tabla de
-- activos y pasos que puede consultar el asistente en workshop_board_v1().
--
-- Prueba: supabase/tests/the_assistant_sees_each_workshop_step.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219064000_the_assistant_sees_each_workshop_step.sql

begin;
set local lock_timeout = '5s';

-- Las RPC de abajo validan los argumentos y permisos originales. El ayudante
-- también exige la lectura operativa y no admite un taller como argumento.
-- El bloque no contiene nombres, UUID, precios ni los datos de la agenda.
create or replace function assistant_runtime.with_workshop_board_internal_v1(
  p_answer jsonb, p_books boolean default false
)
returns jsonb
language plpgsql stable
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid;
  v_preferred text[];
  v_count bigint;
  v_waiting_amount numeric;
  v_groups jsonb;
  v_empty constant jsonb := '{"count":0,"jobNumbers":[]}';
  v_cap integer := 64;
  v_board jsonb;
begin
  select a.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') a;
  if v_tenant is distinct from (p_answer->>'authorityTenantId')::uuid
     or v_tenant is distinct from public.user_tenant_id() then
    raise exception 'AI tool is not available' using errcode = '42501';
  end if;

  -- Si la persona abrió o buscó trabajos concretos, sus folios van primero.
  v_preferred := array(select item->>'jobNumber' from jsonb_array_elements(p_answer->'items') item
                        where item->>'jobNumber' is not null);

  -- Una sola evaluación del plan. Cada trabajo cae en un paso principal,
  -- incluso si es nulo. Las demás condiciones son independientes: puede
  -- faltar diagnosticar y también armar el presupuesto del mismo trabajo.
  with board as materialized (
    select case when octet_length(b.job_number) <= 80 and btrim(b.job_number) <> ''
                    and b.job_number !~ '[[:cntrl:]]'
                    and b.job_number !~* '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}'
                    and count(*) over (partition by b.job_number) = 1
                then b.job_number end as folio,
           case when octet_length(b.next_step) <= 120 then nullif(btrim(b.next_step), '') end as step,
           b.arrived_at, b.total, b.needs_diagnosis, b.needs_quote, b.quote_not_sent,
           b.quote_changed_since_sent, b.waiting_approval, b.waiting_part
      from public.workshop_board_v1() b
  ), ranked as (
    select g.tag, g.step, b.folio,
           count(*) over (partition by g.tag, g.step) as n,
           row_number() over (partition by g.tag, g.step
                               order by b.folio is null, b.folio = any(v_preferred) desc,
                                        b.arrived_at desc nulls last, b.folio) as pos
      from board b
     cross join lateral (values
       ('byStep', b.step, true),
       ('needsDiagnosis', null, b.needs_diagnosis),
       ('needsQuote', null, b.needs_quote),
       ('quoteNotSent', null, b.quote_not_sent),
       ('quoteChangedSinceSent', null, b.quote_changed_since_sent),
       ('waitingApproval', null, b.waiting_approval),
       ('waitingPart', null, b.waiting_part)
     ) g(tag, step, applies)
     where g.applies
  ), grouped as (
    select tag, step, n, array_agg(folio order by pos) filter (where folio is not null) as folios
      from ranked where pos <= v_cap
     group by tag, step, n
  )
  select count(*), round(coalesce(sum(total) filter (where waiting_approval), 0)),
         coalesce((select jsonb_agg(g) from grouped g), '[]')
    into v_count, v_waiting_amount, v_groups
    from board;

  -- Sólo se acortan las listas de folios, nunca los totales. El recorte
  -- queda explícito al comparar el largo de jobNumbers con count. No se
  -- recorta un folio a medias ni se vuelven a calcular los pasos.
  loop
    select jsonb_build_object(
             'activeCount', v_count,
             'byStep', coalesce(jsonb_agg(bucket || jsonb_build_object('step', g.step) order by g.step)
                                  filter (where g.tag = 'byStep'), '[]'),
             'needsDiagnosis', v_empty, 'needsQuote', v_empty, 'quoteNotSent', v_empty,
             'quoteChangedSinceSent', v_empty, 'waitingApproval', v_empty, 'waitingPart', v_empty)
           || coalesce(jsonb_object_agg(g.tag, bucket) filter (where g.tag <> 'byStep'), '{}')
      into v_board
      from jsonb_to_recordset(v_groups) as g(tag text, step text, n bigint, folios text[])
     cross join lateral (select jsonb_build_object(
       'count', g.n, 'jobNumbers', coalesce(g.folios[1:v_cap], '{}'::text[])) as bucket) packed;
    exit when octet_length(v_board::text) <= 8192;
    if v_cap = 0 then
      raise exception 'Workshop board exceeds output limit' using errcode = '54000';
    end if;
    v_cap := v_cap / 2;
  end loop;

  -- Sólo la proyección contable lleva monto. Se conserva todo lo demás,
  -- incluidos el resultado de cada mes y los meses sin datos de la franja.
  if p_books then
    p_answer := jsonb_set(p_answer, '{items,0}', (p_answer#>'{items,0}') || jsonb_build_object(
      'quotesAwaiting', v_board#>'{waitingApproval,count}', 'quotesAwaitingAmount', v_waiting_amount
    ), false);
  end if;
  return p_answer || jsonb_build_object('workshopBoard', v_board);
end;
$$;
revoke all on function assistant_runtime.with_workshop_board_internal_v1(jsonb, boolean)
  from public, anon, authenticated, service_role;

-- Versiones nuevas para que las funciones anteriores sigan respondiendo
-- exactamente con el contrato que conoce el gateway ya instalado.
create or replace function public.assistant_get_business_snapshot_v3(p_horizon text)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
  select assistant_runtime.with_workshop_board_internal_v1(
    public.assistant_get_business_snapshot_v2(p_horizon))
$$;

create or replace function public.assistant_business_result_v2(p_months integer)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
  select assistant_runtime.with_workshop_board_internal_v1(
    public.assistant_business_result_v1(p_months), true)
$$;

create or replace function public.assistant_query_workshop_jobs_v5(
  p_query text, p_horizon text, p_status text, p_priority text, p_limit integer
)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
  select assistant_runtime.with_workshop_board_internal_v1(
    public.assistant_query_workshop_jobs_v4(p_query, p_horizon, p_status, p_priority, p_limit))
$$;

create or replace function public.assistant_get_workshop_job_context_v2(p_job_id uuid)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
  select assistant_runtime.with_workshop_board_internal_v1(
    public.assistant_get_workshop_job_context_v1(p_job_id))
$$;

create or replace function public.assistant_list_today_v2(p_limit integer default 20)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
  select assistant_runtime.with_workshop_board_internal_v1(
    public.assistant_list_today_v1(p_limit))
$$;

revoke all on function
  public.assistant_get_business_snapshot_v3(text),
  public.assistant_business_result_v2(integer),
  public.assistant_query_workshop_jobs_v5(text, text, text, text, integer),
  public.assistant_get_workshop_job_context_v2(uuid),
  public.assistant_list_today_v2(integer)
  from public, anon, authenticated, service_role;

grant execute on function
  public.assistant_get_business_snapshot_v3(text),
  public.assistant_business_result_v2(integer),
  public.assistant_query_workshop_jobs_v5(text, text, text, text, integer),
  public.assistant_get_workshop_job_context_v2(uuid),
  public.assistant_list_today_v2(integer)
  to authenticated;

commit;
