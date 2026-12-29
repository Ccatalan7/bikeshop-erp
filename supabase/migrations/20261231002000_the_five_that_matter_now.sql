-- «Hoy» en el orden de lo que pesa: arriba lo que no puede esperar, lo repetido junto y lo que nadie hace al fondo.
--
-- El dueño (2026-12-29): «qué tan gravitante es realmente todo lo que dice que hay por hacer». La lista mostraba
-- 26 cosas al taller y 32 a quien manda; de las cinco primeras se hacía una de cada cuatro.
--
-- Con `company_settings.agent_today_weight_mode` en `on` (todos) u `owner` (sólo quien manda):
--   - «Ahora» lleva lo que pasa de 30 puntos, por peso; las cinco primeras van marcadas (`top`). Lo demás queda en su
--     parte o «Con calma», por peso también. Nada se borra: lo último queda detrás de «Ver más».
--   - Vienen hoy es una agenda: va por hora. Una bici lista que nadie ha venido a buscar en tres días baja.
--   - Dos cotizaciones de la misma persona son una fila (`same`), y dos semanas de sueldo sin pagar, una con la suma.
--   - Una bici terminada y pagada hace más de una hora pregunta si se la llevaron (`doubt`): 128 de 148 veces pagarla
--     fue también retirarla. Un pago que lleva días vencido pregunta si ya se hizo.
--   - Lo que se acababa sale: lo dice el pedido de su proveedor. La semana y el mes que cerraron se muestran unos
--     días: después siguen en Reportes.
--   - Con dos personas marcadas, primero lo del oficio de cada una. Con una sola, todo es suyo.
-- Apagado o en sombra, la lista es la de siempre.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Hoy».
-- Prueba: supabase/tests/the_five_that_matter_now.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231002000_the_five_that_matter_now.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- 1. A quién le cambia el orden -------------------------------------------------------------------------------

create or replace function public.agent_today_weight_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(s.value)) from public.company_settings s
    where s.tenant_id = p_tenant_id and s.key = 'agent_today_weight_mode'
      and lower(btrim(s.value)) in ('off', 'shadow', 'owner', 'on')), 'shadow')
$$;

create function public.agent_today_weight_rules_internal(p_tenant_id uuid, p_actor uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select case public.agent_today_weight_mode_internal(p_tenant_id)
    when 'on' then true
    when 'owner' then p_actor is not null and p_actor = public.agent_today_owner_internal(p_tenant_id)
    else false end
$$;

-- 2. Lo repetido, junto ---------------------------------------------------------------------------------------

-- Misma persona y la misma cosa que hacer. Queda la más antigua y nombra a las demás en `same`; al resolverla, la que
-- sigue ocupa su lugar. Dos bicis de la misma persona no se juntan: cada una tiene su compromiso.
create function public.agent_today_join_repeated_internal(p_rows jsonb)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  with rows as (
    select r.value as item, r.n,
           case when r.value->>'kind' = 'web_quote' then 'web_quote:' || coalesce(r.value#>>'{data,customer,id}', lower(btrim(r.value#>>'{data,customer,name}')))
                when r.value->>'kind' = 'bill_due' and r.value#>>'{data,bill,kind}' = 'wages' then 'wages' end as together
      from jsonb_array_elements(p_rows) with ordinality r(value, n)
  ), counted as (
    select rows.*, count(*) over (partition by rows.together) as many,
           row_number() over (partition by rows.together order by (rows.item->>'sort_at')::timestamptz nulls last, rows.n) as turn,
           sum((rows.item#>>'{data,bill,amount}')::numeric) over (partition by rows.together) as owed
      from rows
  )
  select coalesce(jsonb_agg(case
           when counted.together is null or counted.many = 1 then counted.item
           else jsonb_set(counted.item, '{data}', (counted.item->'data') || jsonb_build_object('same', (
                  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', other.item->'item_key', 'number', other.item#>'{data,web,number}',
                           'id', other.item#>'{data,web,id}', 'on', other.item#>'{data,bill,on}', 'amount', other.item#>'{data,bill,amount}')) order by other.turn)
                    from counted other where other.together = counted.together and other.turn > 1))
                || case when counted.together = 'wages' then jsonb_build_object('bill', (counted.item#>'{data,bill}')
                     || jsonb_build_object('title', 'Sueldos de ' || counted.many || ' semanas', 'amount', counted.owed::bigint)) else '{}'::jsonb end) end
           order by counted.n), '[]'::jsonb)
    from counted
   where counted.together is null or counted.turn = 1
$$;

-- 3. Cuándo se pagó una bici que sigue en «Terminado» ---------------------------------------------------------

create function public.agent_today_paid_internal(p_tenant_id uuid, p_rows jsonb)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce(jsonb_object_agg(paid.job_id, paid.at), '{}'::jsonb)
    from (select job.id as job_id, max(payment.created_at) as at
            from public.mechanic_jobs job
            join public.sales_payments payment on payment.invoice_id = job.invoice_id and payment.tenant_id = p_tenant_id
           where job.tenant_id = p_tenant_id
             and job.id in (select (r.value#>>'{data,job,id}')::uuid from jsonb_array_elements(p_rows) r
                             where r.value->>'kind' in ('job_pickup', 'job_unclaimed') and (r.value#>>'{data,job,total}')::numeric > 0
                               and (r.value#>>'{data,job,balance}')::numeric <= 0)
           group by job.id) paid
$$;

-- 4. El peso: la caja al cerrar, lo que quizás ya está hecho y lo que alguien tiene a su nombre ---------------

select pg_temp.patch_function('public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  elsif p_kind in ('job_pickup', 'job_unclaimed') then
    v_why := v_why || jsonb_build_object('c', 'ready', 'p', 8, 'at', v_since);$a$,
$b$  elsif p_kind in ('job_pickup', 'job_unclaimed') and p_data#>>'{doubt,what}' = 'delivered' then
    -- Pagó hace rato y sigue en «Terminado»: casi siempre se la llevó. Es un toque.
    v_why := v_why || jsonb_build_object('c', 'maybe_done', 'p', 32, 'at', p_data#>>'{doubt,at}');
  elsif p_kind in ('job_pickup', 'job_unclaimed') then
    v_why := v_why || jsonb_build_object('c', 'ready', 'p', 8, 'at', v_since);$b$),
  jsonb_build_array($a$    v_why := v_why || jsonb_build_object('c', 'routine', 'p', case when p_group = 'first' then 30 else 12 end, 'n', (p_data#>>'{cash,days}')::integer);
    v_owed := false;$a$,
$b$    -- En su hora no se gasta con los días: al cerrar es ahora o es mañana.
    v_why := v_why || jsonb_build_object('c', case when p_group = 'first' then 'closing' else 'routine' end,
      'p', case when p_group = 'first' then 46 else 12 end, 'n', (p_data#>>'{cash,days}')::integer);
    v_owed := p_group = 'first';$b$),
  -- El IVA que nadie encuentra pagado cobra multa e intereses: se pregunta arriba, no al fondo.
  jsonb_build_array($a$    v_why := v_why || jsonb_build_object('c', 'due', 'on', p_data#>>'{bill,on}', 'p', 16);$a$,
$b$    v_why := v_why || jsonb_build_object('c', 'due', 'on', p_data#>>'{bill,on}', 'p', case when p_data#>>'{bill,kind}' = 'vat' then 36 else 22 end);$b$),
  jsonb_build_array($a$  if v_blocks > 0 then$a$,
$b$  -- Repartida: a quien la tiene le va primero.
  if p_data#>>'{assignee,user_id}' = p_ctx->>'actor' then
    v_why := v_why || jsonb_build_object('c', 'assigned', 'p', 20);
  end if;
  if v_blocks > 0 then$b$)));

-- 5. El peso de cada fila para quien mira, y dónde va ---------------------------------------------------------

create or replace function public.agent_today_weights_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz, p_rows jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_owner uuid := public.agent_today_owner_internal(p_tenant_id);
  v_day date := public.tenant_business_date(p_tenant_id, p_now);
  v_shown jsonb := public.agent_today_shown_internal(p_tenant_id, v_day, p_now);
  v_paid jsonb := public.agent_today_paid_internal(p_tenant_id, p_rows);
  v_ctx jsonb;
  v_people uuid[];
  v_bench boolean;
  v_rows jsonb;
begin
  v_ctx := jsonb_build_object('day', v_day, 'zone', public.workshop_time_zone_internal(p_tenant_id), 'actor', p_actor, 'shown', v_shown,
    -- Lo que deja una visita típica: con eso se compara lo que todavía no tiene precio.
    'typical', (select round(percentile_cont(0.5) within group (order by job.total_cost)::numeric)
                  from public.mechanic_jobs job
                 where job.tenant_id = p_tenant_id and job.deleted_at is null and job.total_cost > 0
                   and job.delivered_at between p_now - interval '120 days' and p_now));
  with here as (
    select distinct profile.user_id, profile.role = 'mechanic' as bench
      from public.attendances shift
      join public.user_profiles profile on profile.employee_id = shift.employee_id and profile.tenant_id = p_tenant_id and profile.is_active
     where shift.tenant_id = p_tenant_id and shift.check_out is null and shift.check_in between p_now - interval '14 hours' and p_now)
  select coalesce(array_agg(here.user_id), '{}'),
         -- Sólo con dos oficios marcados a la vez se reparte la lista. Sola, a la persona le toca todo.
         case when bool_or(here.bench) and bool_or(not here.bench) then (select mine.bench from here mine where mine.user_id = p_actor) end
    into v_people, v_bench
    from here;

  with listed as (
    select n.*, coalesce((v_shown->>public.agent_today_streak_key_internal(n.item_key, n.kind))::integer, 0) as shown,
           row_number() over (
             order by case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
                      n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key) as old_place
      from jsonb_to_recordset(p_rows) n(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
                                        data jsonb, later_until timestamptz)
     where (n.later_until is null or n.later_until <= p_now)
       and (n.audience = 'shop' or v_owner = p_actor or (v_owner is null and (select public.can_manage_tenant_accounting(p_tenant_id))))
       and public.agent_today_kind_reaches_me_internal(p_tenant_id, n.kind)
  ), joined as (
    -- Los lugares de antes son los de todas las filas; el nuevo es de las que quedan después de juntar lo repetido.
    select r.value as item from jsonb_array_elements(public.agent_today_join_repeated_internal(
      (select jsonb_agg(to_jsonb(listed) order by listed.old_place) from listed))) r
  ), kept as (
    select listed.*, joined.item is not null as stays,
           coalesce(joined.item->'data', listed.data)
             -- Lo que quizás ya está hecho se pregunta: pagó y no se marcó la entrega, o venció hace días y nadie lo anotó.
             || case when v_paid ? (listed.data#>>'{job,id}') and (v_paid->>(listed.data#>>'{job,id}'))::timestamptz < p_now - interval '1 hour'
                  then jsonb_build_object('doubt', jsonb_build_object('what', 'delivered', 'at', v_paid->(listed.data#>>'{job,id}')))
                when listed.kind in ('bill_due', 'bill_unclear') and listed.shown >= 3 and (listed.data#>>'{bill,on}')::date < v_day
                  then jsonb_build_object('doubt', jsonb_build_object('what', 'paid', 'days', listed.shown))
                else '{}'::jsonb end as row_data
      from listed left join joined on joined.item->>'item_key' = listed.item_key
  ), weighed as materialized (
    select kept.*, public.agent_today_points_internal(kept.item_key, kept.kind, kept.grp, kept.rank, kept.row_data, p_now, v_ctx) as w,
           kept.kind in ('job_workshop', 'job_diagnose') as is_bench
      from kept
  ), mine as (
    -- Lo que sólo decide quien manda va primero en su lista; lo del taller le llega cuando de verdad apura.
    select weighed.*, case when v_owner = p_actor and weighed.audience = 'owner' then least(100, (weighed.w->>'score')::numeric + 8)
                           when v_owner = p_actor then (weighed.w->>'score')::numeric * 0.8
                           -- Hay quien haga lo del otro oficio.
                           when v_bench is distinct from weighed.is_bench and v_bench is not null then (weighed.w->>'score')::numeric * 0.7
                           else (weighed.w->>'score')::numeric end as score,
           -- Está a la vista en otra parte, o ya cumplió su rato.
           weighed.stays and not (weighed.kind = 'stock_short' or (weighed.kind = 'week_review' and weighed.shown >= 2)
                                  or (weighed.kind = 'month_review' and weighed.shown >= 3)) as listed_now,
           weighed.grp = 'coming' and (weighed.w->>'score')::numeric < 20 or weighed.kind in ('questions', 'source_down') or left(weighed.kind, 5) = 'bank_' as aside,
           weighed.grp = 'pickup' and weighed.kind in ('job_pickup', 'visit', 'web_pickup') as agenda
      from weighed
  ), placed as (
    select mine.*, row_number() over (order by mine.listed_now desc, mine.aside, mine.score desc, mine.old_place) as new_place from mine
  ), put as (
    select placed.*, placed.listed_now and not placed.aside and placed.new_place <= 5 and placed.score >= 30 as top from placed
  )
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', put.item_key, 'kind', put.kind, 'group', put.grp, 'old', put.old_place, 'new', put.new_place,
           'weight', jsonb_build_object('score', round(put.score)::integer, 'why', put.w->'why'), 'top', nullif(put.top, false),
           'out', nullif(not put.listed_now, false), 'data', case when put.row_data <> put.data then put.row_data end,
           'put', case when put.aside then put.grp
                       when put.top then 'first'
                       when put.is_bench then 'workshop'
                       -- Una agenda: quien viene hoy, y lo que se terminó hace poco.
                       when put.agenda and put.score < 30 and (put.data ? 'visit' or put.kind <> 'job_pickup' or put.shown < 3) then 'pickup'
                       when put.score >= 30 then 'first' else 'calm' end)) order by put.old_place)
    into v_rows
    from put;
  return jsonb_build_object('people', to_jsonb(v_people), 'rows', coalesce(v_rows, '[]'::jsonb));
end;
$$;

-- 6. La lista ya ordenada, para la pantalla y para el asistente -----------------------------------------------

create function public.agent_today_arranged_internal(p_rows jsonb, p_weights jsonb)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  -- Las cinco primeras van delante de todo: es lo que muestra el asistente. Quienes vienen, por su hora.
  select coalesce(jsonb_agg(jsonb_build_object('key', r.value->'item_key', 'kind', r.value->'kind', 'group', w.value->'put', 'audience', r.value->'audience')
           || coalesce(w.value->'data', r.value->'data') || jsonb_strip_nulls(jsonb_build_object('weight', w.value->'weight', 'top', w.value->'top'))
           order by coalesce((w.value->>'top')::boolean, false) desc,
                    array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], w.value->>'put'),
                    case when w.value->>'put' = 'pickup' then (r.value#>>'{data,visit,from}')::timestamptz end nulls last,
                    (w.value->>'new')::integer), '[]'::jsonb)
    from jsonb_array_elements(p_weights->'rows') w
    join jsonb_array_elements(p_rows) r on r.value->'item_key' = w.value->'key'
   where w.value->'out' is null
$$;

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($a$  v_weight_of jsonb := '{}'::jsonb;
  v_result jsonb;$a$, $b$  v_weight_of jsonb := '{}'::jsonb;
  v_arranged jsonb;
  v_result jsonb;$b$),
  jsonb_build_array($a$      perform public.agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights);
    exception when others then
      raise warning 'agent_today_weights: % %', sqlstate, sqlerrm;
      v_weight_of := '{}'::jsonb;$a$,
$b$      perform public.agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights);
      -- Ordenada por lo que pesa (20261231002000), para quien ya la ve así.
      if public.agent_today_weight_rules_internal(v_tenant, v_actor) then
        v_arranged := public.agent_today_arranged_internal(v_rows, v_weights);
      end if;
    exception when others then
      raise warning 'agent_today_weights: % %', sqlstate, sqlerrm;
      v_weight_of := '{}'::jsonb;
      v_arranged := null;$b$),
  jsonb_build_array($a$    'items', coalesce(($a$, $b$    -- La app respeta el orden y el grupo que le llegan, sin reglas suyas encima.
    'by_weight', v_arranged is not null,
    'items', coalesce(v_arranged, ($b$)));

-- El asistente contesta en el mismo orden.
select pg_temp.patch_function('public.assistant_list_today_v1(integer)', jsonb_build_array(
  jsonb_build_array($a$  v_items jsonb;
  v_total integer;
begin$a$, $b$  v_items jsonb;
  v_total integer;
  v_rows jsonb;
  v_arranged jsonb;
begin$b$),
  jsonb_build_array($a$  with listed as (
    select n.kind, n.grp, n.data, row_number() over ($a$, $b$  v_rows := public.agent_today_rows_internal(v_tenant, v_actor, v_now);
  if public.agent_today_weight_rules_internal(v_tenant, v_actor) then
    v_arranged := public.agent_today_arranged_internal(v_rows, public.agent_today_weights_internal(v_tenant, v_actor, v_now, v_rows));
  end if;
  with listed as (
    select a.value->>'kind' as kind, a.value->>'group' as grp, a.value as data, a.n as ordinal
      from jsonb_array_elements(v_arranged) with ordinality a(value, n) where a.value->>'kind' <> 'source_down'
    union all
    select n.kind, n.grp, n.data, row_number() over ($b$),
  jsonb_build_array($a$      from jsonb_to_recordset(public.agent_today_rows_internal(v_tenant, v_actor, v_now))$a$, $b$      from jsonb_to_recordset(case when v_arranged is null then v_rows else '[]'::jsonb end)$b$)));

revoke all on function public.agent_today_weight_rules_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_join_repeated_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_paid_internal(uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_arranged_internal(jsonb, jsonb) from public, anon, authenticated, service_role;

commit;
