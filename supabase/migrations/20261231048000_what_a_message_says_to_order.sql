-- «Hay que pedirle dos cámaras» deja de ser una frase en un chat (dueño, 2026-12-29).
--
-- Un pedido dicho entre dos personas del equipo quedó a medias: no se supo cuáles, para quién ni quién los pedía.
-- Desde el mensaje queda anotado en «Por pedir» de ese trabajo (`supply_needs`, 20261218030000), y el mensaje
-- muestra después en qué va.
--
-- 1. `team_message_needs`: qué repuesto se anotó desde qué mensaje, y quién lo anotó. El repuesto es el de siempre:
--    avanza con su pedido y se corrige en los repuestos del trabajo.
-- 2. `team_need_v1`: lo anota. Tocar dos veces no lo pide dos veces.
-- 3. `team_chat_v1` trae los del chat, cada uno con su paso.
-- 4. `team_about_v1`: de qué habla una foto o una nota de voz, que se envían sin esa parte.
--
-- Sigue apagado con `company_settings.team_chat_mode` (20261231046000).
--
-- Prueba: supabase/tests/what_a_message_says_to_order.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231048000_what_a_message_says_to_order.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.team_message_needs (
  message_id uuid not null references public.messages(id) on delete cascade,
  supply_need_id uuid not null references public.supply_needs(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  noted_by uuid references auth.users(id) on delete set null,
  noted_at timestamptz not null default clock_timestamp(),
  primary key (message_id, supply_need_id)
);
create index team_message_needs_by_chat on public.team_message_needs (conversation_id, noted_at desc);
create index team_message_needs_by_need on public.team_message_needs (supply_need_id);
comment on table public.team_message_needs is
  'Qué repuesto de un trabajo se anotó desde un mensaje del equipo (20261231048000).';
alter table public.team_message_needs enable row level security;
revoke all on public.team_message_needs from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'array[''team_questions'']';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, 'array[''team_questions'', ''team_message_needs'']');
end
$policy$;

-- Los repuestos anotados desde un chat, cada uno en el paso en que lo muestra su trabajo.
create function public.team_needs_internal(p_tenant_id uuid, p_conversation_id uuid, p_me uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with noted as (
    select link.message_id, link.noted_by, link.noted_at, need.*
      from public.team_message_needs link
      join public.supply_needs need on need.id = link.supply_need_id and need.tenant_id = link.tenant_id
     where link.conversation_id = p_conversation_id and link.tenant_id = p_tenant_id
       and need.supply_state <> 'cancelled' and link.noted_at > now() - interval '60 days'
     order by link.noted_at desc limit 40
  ), parts as (
    select (part.value ->> 'id')::uuid as id, part.value as said
      from jsonb_array_elements(case when exists (select 1 from noted) then public.job_parts_display_internal(
             p_tenant_id, (select array_agg(distinct noted.mechanic_job_id) from noted), now(), false) else '[]'::jsonb end) job
     cross join lateral jsonb_array_elements(job.value -> 'parts') part
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'message_id', noted.message_id, 'id', noted.id, 'job_id', noted.mechanic_job_id, 'quantity', trim_scale(noted.quantity),
           'name', coalesce(nullif(btrim(product.website_name), ''), product.name, noted.original_description),
           'photo', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')),
           'step', coalesce(parts.said ->> 'step', case when noted.usage_state in ('installed', 'reconciled') then 'placed'
                                                        when noted.supply_state in ('received', 'covered') then 'here' else 'missing' end),
           'on', parts.said #>> '{order,on}', 'by', noted.noted_by, 'mine', nullif(noted.noted_by = p_me, false)))
           order by noted.noted_at, noted.id), '[]'::jsonb)
    from noted
    left join parts on parts.id = noted.id
    left join public.products product on product.id = noted.product_id and product.tenant_id = p_tenant_id
$$;

create function public.team_need_v1(
  p_message_id uuid, p_job_id uuid, p_name text, p_product_id uuid default null, p_quantity numeric default 1
)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
  v_chat uuid;
  v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_key text;
  v_noted jsonb;
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  select message.conversation_id into v_chat from public.messages message where message.id = p_message_id and message.tenant_id = shop;
  if v_chat is null or public.team_chat_mate_internal(v_chat, me) is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  -- Lo mismo, desde el mismo mensaje, es una sola vez: también si lo anotan los dos.
  perform pg_advisory_xact_lock(hashtextextended('team_need:' || p_message_id, 0));
  perform 1 from public.team_message_needs link
     join public.supply_needs need on need.id = link.supply_need_id and need.supply_state <> 'cancelled'
    where link.message_id = p_message_id and need.mechanic_job_id = p_job_id and need.quantity = p_quantity
      and need.product_id is not distinct from p_product_id and (p_product_id is not null or lower(need.original_description) = lower(v_name));
  if not found then
    v_key := concat_ws(':', 'team', p_message_id, p_job_id, coalesce(p_product_id::text, md5(lower(v_name))), p_quantity, me);
    v_noted := public.create_supply_need_v1('mechanic_job', p_job_id, null, v_name, p_product_id, p_quantity, 'unit', null, v_key);
    if exists (select 1 from public.supply_needs need where need.id = (v_noted ->> 'need_id')::uuid and need.supply_state = 'cancelled') then
      -- Se anotó, se sacó y se vuelve a anotar.
      v_noted := public.create_supply_need_v1('mechanic_job', p_job_id, null, v_name, p_product_id, p_quantity, 'unit', null,
        v_key || ':' || gen_random_uuid());
    end if;
    insert into public.team_message_needs (message_id, supply_need_id, tenant_id, conversation_id, noted_by)
    values (p_message_id, (v_noted ->> 'need_id')::uuid, shop, v_chat, me)
    on conflict do nothing;
  end if;
  return jsonb_build_object('mode', 'on', 'needs', public.team_needs_internal(shop, v_chat, me));
end
$$;

create function public.team_about_v1(p_message_id uuid, p_about jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  if jsonb_typeof(p_about) is distinct from 'object' or not public.assistant_refs_valid_internal_v1(jsonb_build_array(p_about - 'label'), 1)
     or length(coalesce(p_about ->> 'label', '')) not between 1 and 160 then
    raise exception 'Referencia inválida' using errcode = '22023';
  end if;
  update public.messages message set metadata = coalesce(message.metadata, '{}'::jsonb) || jsonb_build_object('about', p_about)
   where message.id = p_message_id and message.tenant_id = shop and message.sender_id = me
     and public.team_chat_mate_internal(message.conversation_id, me) is not null;
  if not found then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  return jsonb_build_object('mode', 'on');
end
$$;

do $chat$
declare
  source text := pg_get_functiondef('public.team_chat_v1(uuid)'::regprocedure);
  anchor text := 'return jsonb_build_object(''mode'', ''on'',';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'team_chat_v1 cambió: revisar antes de agregarle los repuestos';
  end if;
  execute replace(source, anchor, anchor || '
    ''needs'', public.team_needs_internal(shop, p_conversation_id, me),');
end
$chat$;

-- Quien tiene el chat a la vista lo ve al tiro: la señal de siempre, que sólo dice cuál chat.
create trigger trg_team_message_needs_broadcast after insert on public.team_message_needs
  for each row execute function public.broadcast_messaging_change();

revoke all on function public.team_needs_internal(uuid, uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.team_need_v1(uuid, uuid, text, uuid, numeric) from public, anon, service_role;
revoke all on function public.team_about_v1(uuid, jsonb) from public, anon, service_role;
grant execute on function public.team_need_v1(uuid, uuid, text, uuid, numeric) to authenticated;
grant execute on function public.team_about_v1(uuid, jsonb) to authenticated;
commit;
