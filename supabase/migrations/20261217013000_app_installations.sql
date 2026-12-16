-- Qué versión del programa usa cada equipo, y quién se quedó atrás (2026-12-16).
--
-- Cada versión se bajaba sola y esperaba a que alguien apretara «Reiniciar».
-- Medido ese día: un Mac llevaba 12 versiones de atraso y otro 24, y se supo de
-- casualidad, por la versión que manda cada comando del taller. Desde la 1.0.120
-- la app se instala sola cuando nadie la usa; esto anota qué corre en cada
-- equipo y qué detiene a la siguiente, y le avisa en «Hoy» a quien manda cuando
-- un equipo en uso sigue un día entero en una anterior.

begin;

set local lock_timeout = '5s';

create table public.app_installations (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  installation_id uuid not null,
  user_id uuid not null,
  platform text not null check (platform in ('macos', 'windows', 'linux', 'android', 'ios')),
  version text not null check (length(version) between 1 and 60),
  version_since timestamptz not null default clock_timestamp(),
  ready_version text check (length(ready_version) between 1 and 60),
  ready_since timestamptz,
  -- Por qué la que está lista todavía no se instala: in_use, unsaved, saving,
  -- recent, tried, failed, off.
  waiting_for text check (length(waiting_for) between 1 and 20),
  seen_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, installation_id)
);
comment on table public.app_installations is
  'Un equipo con el programa instalado: la versión que corre, la que ya tiene bajada y qué la detiene. La escribe app_installation_checkin_v1 al abrir la app y cuando algo de eso cambia.';
alter table public.app_installations enable row level security;
revoke all on public.app_installations from public, anon, authenticated;

-- Las versiones que algún equipo vio salir, con su hora. Con cinco versiones en
-- un día, la última siempre es de hace un rato: cuánto lleva alguien atrasado se
-- cuenta desde la primera que no instaló.
create table public.app_versions_seen (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  platform text not null,
  version text not null check (length(version) between 1 and 60),
  seen_since timestamptz not null default clock_timestamp(),
  primary key (tenant_id, platform, version)
);
comment on table public.app_versions_seen is
  'Cada versión del programa que un equipo del taller tuvo bajada o corriendo, y cuándo se vio por primera vez. La escribe app_installation_checkin_v1.';
alter table public.app_versions_seen enable row level security;
revoke all on public.app_versions_seen from public, anon, authenticated;

-- Las que salieron antes de que los equipos lo dijeran, con la hora en que se
-- publicaron.
insert into public.app_versions_seen (tenant_id, platform, version, seen_since)
select s.tenant_id, 'macos', v.version, v.at
  from public.company_settings s
 cross join (values
   ('macos-v1.0.107-738', timestamptz '2026-12-14 16:02:06Z'), ('macos-v1.0.108-741', '2026-12-14 17:29:23Z'),
   ('macos-v1.0.109-744', '2026-12-14 22:44:23Z'), ('macos-v1.0.111-751', '2026-12-15 02:36:22Z'),
   ('macos-v1.0.113-758', '2026-12-15 03:58:58Z'), ('macos-v1.0.115-765', '2026-12-15 10:46:15Z'),
   ('macos-v1.0.116-767', '2026-12-16 11:52:12Z'), ('macos-v1.0.117-771', '2026-12-16 12:56:00Z'),
   ('macos-v1.0.118-774', '2026-12-16 14:19:49Z'), ('macos-v1.0.119-778', '2026-12-16 15:44:46Z')) v(version, at)
 where s.key = 'agent_today_owner';

-- El interruptor es company_settings.desktop_auto_update: 'off' lo apaga sin
-- publicar la app. Sin la fila, prendido.
create or replace function public.app_installation_checkin_v1(p_installation_id uuid, p_platform text, p_version text,
  p_ready_version text default null, p_waiting_for text default null)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'app_installation_forbidden' using errcode = '42501';
  end if;
  if p_installation_id is null then
    raise exception 'app_installation_invalid' using errcode = '22023';
  end if;
  insert into public.app_installations as i (tenant_id, installation_id, user_id, platform, version, ready_version, ready_since, waiting_for)
  values (v_tenant, p_installation_id, v_actor, p_platform, p_version, p_ready_version,
          case when p_ready_version is not null then clock_timestamp() end, p_waiting_for)
  on conflict (tenant_id, installation_id) do update
     set user_id = excluded.user_id, platform = excluded.platform, version = excluded.version,
         version_since = case when i.version = excluded.version then i.version_since else excluded.version_since end,
         ready_version = excluded.ready_version,
         ready_since = case when i.ready_version = excluded.ready_version then i.ready_since else excluded.ready_since end,
         waiting_for = excluded.waiting_for, seen_at = excluded.seen_at;
  insert into public.app_versions_seen (tenant_id, platform, version)
  select v_tenant, p_platform, v.version from (values (p_version), (p_ready_version)) v(version)
   where v.version is not null
  on conflict do nothing;
  return jsonb_build_object('auto_update', not exists (
    select 1 from public.company_settings s
     where s.tenant_id = v_tenant and s.key = 'desktop_auto_update' and lower(btrim(s.value)) = 'off'));
end;
$function$;

-- Quien sigue usando una versión que ya fue reemplazada hace más de un día. Las
-- anteriores a la 1.0.120 no dicen nada por su cuenta: la suya sale de sus
-- comandos del taller.
create or replace function public.agent_today_apps_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with used as (
    select i.user_id, i.version, i.seen_at as at, i.waiting_for from public.app_installations i
     where i.tenant_id = p_tenant_id and i.platform = 'macos' and i.seen_at > p_now - interval '14 days'
    union all
    select a.user_id, a.app_version, a.received_at, null from public.workshop_command_attempts a
     where a.tenant_id = p_tenant_id and a.client_platform = 'macos' and a.received_at > p_now - interval '14 days'
  ), last as (
    select distinct on (u.user_id) u.user_id, u.at, u.waiting_for, split_part(split_part(u.version, '-v', 2), '-', 1) as name,
           substring(u.version from '^macos-v[0-9.]+-([0-9]+)$')::bigint as build
      from used u where u.version ~ '^macos-v[0-9.]+-[0-9]+$'
     order by u.user_id, u.at desc
  ), known as (
    select split_part(split_part(v.version, '-v', 2), '-', 1) as name, substring(v.version from '^macos-v[0-9.]+-([0-9]+)$')::bigint as build, v.seen_since
      from public.app_versions_seen v
     where v.tenant_id = p_tenant_id and v.platform = 'macos' and v.version ~ '^macos-v[0-9.]+-[0-9]+$'
  )
  select 'app:' || l.user_id || ':' || l.name, 'app_behind', 'calm', 'owner', 6::numeric, n.since, null::timestamptz,
         jsonb_build_object('app', jsonb_strip_nulls(jsonb_build_object('user_id', l.user_id, 'person', coalesce(p.name, 'el taller'),
           'version', l.name, 'latest', n.latest, 'since', n.since, 'waiting', l.waiting_for)))
    from last l
   cross join lateral (
      select min(k.seen_since) as since, (array_agg(k.name order by k.build desc))[1] as latest from known k where k.build > l.build) n
    left join lateral (
      select nullif(split_part(btrim(e.first_name), ' ', 1), '') as name from public.employees e
       where e.tenant_id = p_tenant_id and (e.user_id = l.user_id
          or e.id = (select u.employee_id from public.user_profiles u where u.user_id = l.user_id and u.tenant_id = p_tenant_id))
       limit 1) p on true
     -- Un día entero con una más nueva afuera, y siguió usando la suya: si no,
     -- sólo estaba apagado.
   where n.since < p_now - interval '24 hours' and l.at > n.since + interval '24 hours'
$function$;

create or replace function public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices', 'week', 'apps'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;
  return v_all;
end;
$function$;

create or replace function public.agent_today_title_internal(p_kind text, p_data jsonb)
returns text
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}', p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'price_review' then 'Precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'Programa atrasado'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
$function$;

create or replace function public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamptz, p_zone text)
returns text
language sql
stable
set search_path = pg_catalog, public
as $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end,
    bike, number,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total) end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

revoke all on function public.app_installation_checkin_v1(uuid, text, text, text, text) from public, anon, service_role;
grant execute on function public.app_installation_checkin_v1(uuid, text, text, text, text) to authenticated;
revoke all on function public.agent_today_apps_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

commit;
