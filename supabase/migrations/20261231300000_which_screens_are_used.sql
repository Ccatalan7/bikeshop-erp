-- Qué pantallas se abren, por cuenta y por día (dueño, 2026-12-29: «que esté a la
-- vista lo que precisamente tiene que estar a la vista»). Decidir eso con lo que se
-- usa de verdad pide un dato que no existía: la base sabe qué se guarda, no qué se
-- abre. Con esto se ordenan el menú, la barra derecha y los «⋯».
--
-- Es una cuenta y nada más: la dirección sin números ni consulta
-- («/taller/pegas/:id»), cuántas veces y qué día. Ni qué había en la pantalla, ni
-- de quién era, ni a qué hora.
begin;

create table if not exists public.screen_opens (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  screen text not null check (screen ~ '^[a-z0-9:/_-]{1,80}$'),
  opens integer not null check (opens > 0),
  primary key (tenant_id, day, user_id, screen)
);
alter table public.screen_opens enable row level security;
revoke all on public.screen_opens from public, anon, authenticated;

-- Llega junto lo de unos minutos. Lo que no calza se ignora: una cuenta mala no le
-- importa a nadie, y un error aquí le saldría a quien está trabajando.
create or replace function public.note_screen_opens_v1(p_opens jsonb)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_count integer;
begin
  if auth.uid() is null or v_tenant is null or jsonb_typeof(p_opens) is distinct from 'object'
     or not public.messaging_is_staff_in_tenant(v_tenant) then
    return 0;
  end if;
  insert into public.screen_opens as mine (tenant_id, day, user_id, screen, opens)
  select v_tenant, public.tenant_business_date(v_tenant), auth.uid(), o.key, least(o.value::integer, 500)
    from jsonb_each_text(p_opens) o
   where o.key ~ '^[a-z0-9:/_-]{1,80}$' and o.value ~ '^[1-9][0-9]{0,4}$'
   order by o.key
   limit 80
  on conflict (tenant_id, day, user_id, screen) do update set opens = mine.opens + excluded.opens;
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

revoke all on function public.note_screen_opens_v1(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.note_screen_opens_v1(jsonb) to authenticated;

-- Recuperar un trabajo no la toca: no es de ningún trabajo.
do $policy$
declare
  v_old text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  v_anchor constant text := '''part_grades''';
begin
  if v_old like '%screen_opens%' then return; end if;
  if cardinality(string_to_array(v_old, v_anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(v_old, v_anchor, v_anchor || ', ''screen_opens''');
end
$policy$;

commit;
