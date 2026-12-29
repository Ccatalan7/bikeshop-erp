-- Abrir una fila de «Hoy» no hace releer la lista a nadie: los demás preguntan sólo quién tiene qué.
--
-- Desde 20261231004000 la app anota cuando alguien abre una fila, y esa marca avisa como cualquier otra. Con la ficha que
-- pasa de una cosa a la siguiente son diez aperturas en dos minutos, y cada una haría leer la lista entera (0,7 s de la
-- base) en todos los equipos con el programa abierto, para mostrar un nombre. Se vio antes de publicar esa app.
--
-- `agent_today_marks_v1` contesta en milisegundos dos cosas: quién tiene abierta cada fila, y si desde la última lectura
-- alguien decidió algo (hecha, para después, no corresponde, de vuelta). Sólo en ese caso se relee la lista.
--
-- `agent_today_doing_internal` es la misma regla para las dos lecturas; la lista la buscaba fila por fila.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Cuándo se lee».
-- Prueba: supabase/tests/today_hears_everything.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231010000_opening_a_row_does_not_reread_the_list.sql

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

-- Quién abrió cada fila o usó su botón en los últimos quince minutos: {"<llave>": {user_id, name, since}}. La de quien
-- mira no se dice. Si lo último que hizo esa persona fue decidir (para después, hecha), ya no la tiene.
create function public.agent_today_doing_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce(jsonb_object_agg(last.item_key, jsonb_strip_nulls(jsonb_build_object(
           'user_id', last.actor, 'name', public.agent_today_person_internal(p_tenant_id, last.actor, p_now),
           -- Desde cuándo: el primero de sus toques seguidos.
           'since', (select min(first.created_at) from public.agent_today_marks first
                      where first.tenant_id = p_tenant_id and first.item_key = last.item_key and first.actor = last.actor
                        and first.created_at > last.created_at - interval '15 minutes')))), '{}'::jsonb)
    from (select distinct on (m.item_key) m.item_key, m.actor, m.decision, m.created_at
            from public.agent_today_marks m
           where m.tenant_id = p_tenant_id and m.created_at between p_now - interval '15 minutes' and p_now and m.actor is distinct from p_actor
           order by m.item_key, m.created_at desc) last
   where last.decision in ('acted', 'opened')
$$;

create function public.agent_today_marks_v1(p_since timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_now timestamptz := clock_timestamp();
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object('now', v_now,
    'decided', exists (select 1 from public.agent_today_marks m
                        where m.tenant_id = v_tenant and m.created_at > p_since and m.decision not in ('opened', 'acted')),
    'doing', public.agent_today_doing_internal(v_tenant, auth.uid(), v_now));
end;
$$;

revoke all on function public.agent_today_doing_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_marks_v1(timestamptz) from public, anon, authenticated, service_role;
grant execute on function public.agent_today_marks_v1(timestamptz) to authenticated;

select pg_temp.patch_function('public.agent_today_rows_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$  with listed as materialized ($a$,
$b$  with busy as materialized (
    select public.agent_today_doing_internal(p_tenant_id, p_actor, p_now) as who
  ), listed as materialized ($b$),
  jsonb_build_array($a$             || case when busy.at is not null then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || jsonb_build_object('doing', jsonb_strip_nulls(
                  jsonb_build_object('user_id', busy.actor, 'name', public.agent_today_person_internal(p_tenant_id, busy.actor, p_now), 'since', busy.at))))
                else '{}'::jsonb end as item$a$,
$b$             || case when busy.who ? (l.item->>'item_key') then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb)
                  || jsonb_build_object('doing', busy.who->(l.item->>'item_key'))) else '{}'::jsonb end as item$b$),
  jsonb_build_array($a$      left join lateral (
        -- Desde cuándo: el primero de sus toques seguidos.
        select last.actor, (select min(first.created_at) from public.agent_today_marks first
                             where first.tenant_id = p_tenant_id and first.item_key = l.item->>'item_key' and first.actor = last.actor
                               and first.created_at > last.created_at - interval '15 minutes') as at
          from (select m.actor, m.decision, m.created_at from public.agent_today_marks m
                 where m.tenant_id = p_tenant_id and m.item_key = l.item->>'item_key' and m.created_at between p_now - interval '15 minutes' and p_now
                   and m.actor is distinct from p_actor
                 order by m.created_at desc limit 1) last
         where last.decision in ('acted', 'opened')) busy on true$a$,
$b$      cross join busy$b$)));

commit;
