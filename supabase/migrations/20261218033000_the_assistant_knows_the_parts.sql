-- El asistente sabe en qué va el repuesto de cada trabajo (2026-12-18).
--
-- «¿En qué va lo de Marcela?» se contestaba con el estado del trabajo, REPUESTOS, sin
-- saber cuál ni cuándo llega. Y en «Hoy», lo que falta pedir se leía «Pendiente».

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- `el volante: pedido a Distribuidora el 25-11, llega el 27-11`, para cada uno de un
-- trabajo de `job_parts_read_internal`.
create or replace function public.job_parts_text_internal(p_job jsonb, p_zone text)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $function$
  select public.assistant_truncate_utf8_internal_v1(concat_ws('; ',
    case when (p_job->>'unknown')::boolean then 'está en REPUESTOS y nadie anotó qué espera' end,
    (select string_agg(coalesce(part->>'spoken', part->>'name') || ': ' || case part->>'step'
              when 'here' then 'ya está en el taller'
              when 'arrived' then 'llegó la caja de ' || coalesce(part#>>'{order,supplier}', 'un proveedor') || ' y falta ingresarla'
              when 'missing' then 'falta pedir, desde el ' || to_char((part->>'since')::timestamptz at time zone p_zone, 'DD-MM')
              else concat_ws(', ',
                'pedido a ' || coalesce(part#>>'{order,supplier}', 'un proveedor') || ' el ' || to_char((part#>>'{order,asked_at}')::timestamptz at time zone p_zone, 'DD-MM'),
                case when part->>'step' = 'coming' then 'ya despachado' end,
                case when part#>'{order,late_days}' is not null then 'atrasado ' || (part#>>'{order,late_days}') || case when part#>>'{order,late_days}' = '1' then ' día' else ' días' end
                     when part#>'{order,on}' is not null then 'llega el ' || to_char((part#>>'{order,on}')::date, 'DD-MM')
                       || case when part#>>'{order,latest}' > part#>>'{order,on}' then ' o a más tardar el ' || to_char((part#>>'{order,latest}')::date, 'DD-MM') else '' end end) end,
            '; ' order by n)
       from jsonb_array_elements(p_job->'parts') with ordinality p(part, n)),
    case when p_job ? 'told' then 'al cliente se le dijo a más tardar el ' || to_char((p_job#>>'{told,on}')::date, 'DD-MM') end), 480)
$function$;

comment on function public.job_parts_text_internal(jsonb, text) is
  'En qué va cada repuesto de un trabajo, en una línea para el asistente (20261218033000).';

-- La misma consulta de trabajos, con lo que espera cada uno. El servidor del asistente
-- pide exactamente los campos que conoce: un campo nuevo es una versión nueva.
create or replace function public.assistant_query_workshop_jobs_v4(p_query text, p_horizon text, p_status text, p_priority text, p_limit integer)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_answer jsonb := public.assistant_query_workshop_jobs_v3(p_query, p_horizon, p_status, p_priority, p_limit);
  v_tenant uuid := (v_answer->>'authorityTenantId')::uuid;
begin
  if jsonb_array_length(v_answer->'items') = 0 then
    return v_answer;
  end if;
  return jsonb_set(v_answer, '{items}', (
    select jsonb_agg(item.value || jsonb_build_object('waitingFor', waiting.said) order by item.n)
      from jsonb_array_elements(v_answer->'items') with ordinality item(value, n)
      left join (
        select job.value->>'job_id' as id, public.job_parts_text_internal(job.value, public.workshop_time_zone_internal(v_tenant)) as said
          from jsonb_array_elements(case when public.job_parts_wait_mode(v_tenant) = 'off' then '[]'::jsonb
                 else public.job_parts_read_internal(v_tenant, (select array_agg((found.value->>'entityId')::uuid) from jsonb_array_elements(v_answer->'items') found)) end) job
      ) waiting on waiting.id = item.value->>'entityId'));
end;
$function$;

comment on function public.assistant_query_workshop_jobs_v4(text, text, text, text, integer) is
  'Los trabajos para el asistente, con qué repuesto espera cada uno y en qué va (20261218033000).';

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure);
  v_old constant text := $old$      when 'order_enter' then 'Ingresar la caja de ' || supplier$old$;
  v_new constant text := $new$      when 'part_buy' then 'Pedir ' || coalesce(p_data#>>'{part,spoken}', p_data#>>'{part,name}') || ' de ' || coalesce(who, number)
      when 'part_which' then 'Anotar qué repuesto espera la de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier$new$;
  v_wait_old constant text := $old$    case when p_kind = 'order_coming' then 'flete por pagar '$old$;
  v_wait_new constant text := $new$    case when p_kind = 'part_buy' then 'falta ' || public.agent_today_ago_internal((p_data#>>'{part,since}')::timestamptz, p_now, p_zone)
           || coalesce(', la última vez se compró a ' || (p_data#>>'{part,buy,supplier}'), '') end,
    case when p_kind in ('order_enter', 'order_coming') then 'espera ' || (select string_agg(coalesce(job->>'who', job->>'number'), ', ') from jsonb_array_elements(p_data#>'{order,waiting}') job) end,
    case when p_kind = 'order_coming' then 'atrasado ' || (p_data#>>'{order,late_days}') || case when p_data#>>'{order,late_days}' = '1' then ' día' else ' días' end end,
    case when p_kind = 'order_coming' then 'flete por pagar '$new$;
begin
  if position('''part_buy''' in v_def) = 0 then
    if position(v_old in v_def) = 0 or position(v_wait_old in v_def) = 0 then
      raise exception 'agent_today_line_internal cambió: revisar el parche';
    end if;
    execute replace(replace(v_def, v_old, v_new), v_wait_old, v_wait_new);
  end if;
end;
$patch$;

revoke all on function public.job_parts_text_internal(jsonb, text) from public, anon, authenticated;
revoke all on function public.assistant_query_workshop_jobs_v4(text, text, text, text, integer) from public, anon, authenticated;
grant execute on function public.assistant_query_workshop_jobs_v4(text, text, text, text, integer) to authenticated;

notify pgrst, 'reload schema';

commit;
