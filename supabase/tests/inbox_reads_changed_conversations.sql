-- R-20. Una actualización debe ser exactamente la selección de la bandeja
-- anterior, incluso al perder acceso. Una llamada para un chat tampoco puede
-- recorrer los mensajes ni armar los contextos de las otras conversaciones.
begin;
select no_plan();
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);

-- Las definiciones anteriores de 20260904003000 y 20261204050000 permanecen
-- separadas en esta transacción. Cada comparación se hace con el rol de la app.
create or replace function pg_temp.previous_conversations(p_type text default null)
returns setof jsonb
language sql stable security definer
set search_path = pg_catalog, public
as $$
  with me as (
    select auth.uid() as user_id
  ),
  -- Same predicate as messaging_is_staff_in_tenant, evaluated once.
  staff_tenants as (
    select profile.tenant_id
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
    join me on me.user_id = profile.user_id
    where profile.is_active is true
  ),
  scoped as (
    select c.*
    from public.conversations c
    cross join me
    where me.user_id is not null
      and (p_type is null or c.type = p_type)
      and (
        (c.type = 'support'
          and (exists (select 1 from staff_tenants st where st.tenant_id = c.tenant_id)
               or public.messaging_can_access_conversation(c.id)))
        or (c.type = 'internal'
          and exists (select 1 from public.conversation_participants p
                      where p.conversation_id = c.id and p.tenant_id = c.tenant_id)
          and public.messaging_can_access_conversation(c.id))
      )
  )
  select to_jsonb(s) || jsonb_build_object(
    'conversation_participants',
    coalesce((select jsonb_agg(jsonb_build_object('user_id', p.user_id))
              from public.conversation_participants p
              where p.conversation_id = s.id and p.tenant_id = s.tenant_id), '[]'::jsonb),
    'conversation_contexts',
    coalesce((select jsonb_agg(to_jsonb(x))
              from public.conversation_contexts x
              where x.conversation_id = s.id and x.tenant_id = s.tenant_id), '[]'::jsonb))
  from scoped s
  order by coalesce(s.last_message_at, s.updated_at) desc nulls last, s.id;
$$;

create or replace function pg_temp.previous_unread()
returns table (conversation_id uuid, user_id uuid, unread_count integer)
language sql stable security definer
set search_path = pg_catalog, public
as $$
  with me as (
    select auth.uid() as user_id
  ),
  -- Same predicate as messaging_is_staff_in_tenant, evaluated once.
  staff_tenants as (
    select profile.tenant_id
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
    join me on me.user_id = profile.user_id
    where profile.is_active is true
  ),
  participant_scope as (
    select participant.conversation_id,
           participant.user_id,
           participant.last_read_at,
           participant.last_read_message_sequence,
           conversation.type as conversation_type,
           conversation.tenant_id,
           conversation.staff_last_read_at,
           conversation.staff_last_read_message_sequence,
           exists (select 1 from staff_tenants st where st.tenant_id = conversation.tenant_id) as participant_is_staff
    from public.conversation_participants participant
    join public.conversations conversation on conversation.id = participant.conversation_id
    join me on me.user_id = participant.user_id
    where participant.tenant_id = conversation.tenant_id
      -- El personal ya tiene decidido el acceso a las conversaciones de
      -- atención de su taller (staff_tenants): para ellas la función por
      -- conversación responde siempre que sí. Sólo se le pregunta por las
      -- demás: un chat interno, o un cliente en su propia conversación.
      and ((conversation.type = 'support'
            and exists (select 1 from staff_tenants st where st.tenant_id = conversation.tenant_id))
           or public.messaging_can_access_conversation(conversation.id))
    union all
    select conversation.id as conversation_id,
           me.user_id,
           null::timestamptz as last_read_at,
           null::bigint as last_read_message_sequence,
           conversation.type as conversation_type,
           conversation.tenant_id,
           conversation.staff_last_read_at,
           conversation.staff_last_read_message_sequence,
           true as participant_is_staff
    from public.conversations conversation
    join staff_tenants st on st.tenant_id = conversation.tenant_id
    cross join me
    -- Aquí no se pregunta por conversación: una conversación de atención de
    -- un taller de staff_tenants cumple, una por una, todo lo que
    -- messaging_can_read_conversation_messages exige (taller activo, perfil
    -- activo en ese taller).
    where conversation.type = 'support'
      and not exists (
        select 1 from public.conversation_participants participant
        where participant.conversation_id = conversation.id
          and participant.tenant_id = conversation.tenant_id
          and participant.user_id = me.user_id)
  ),
  marker_scope as (
    select ps.*,
           case when ps.conversation_type = 'support' and ps.participant_is_staff
                then greatest(ps.last_read_message_sequence, ps.staff_last_read_message_sequence)
                else ps.last_read_message_sequence end as read_message_sequence,
           case when ps.conversation_type = 'support' and ps.participant_is_staff
                     and ps.last_read_message_sequence is null and ps.staff_last_read_message_sequence is null
                then greatest(coalesce(ps.last_read_at, '1970-01-01 00:00:00+00'::timestamptz),
                              coalesce(ps.staff_last_read_at, '1970-01-01 00:00:00+00'::timestamptz))
                when ps.conversation_type = 'support' and ps.participant_is_staff
                     and coalesce(ps.staff_last_read_message_sequence, -1::bigint) >= coalesce(ps.last_read_message_sequence, -1::bigint)
                then coalesce(ps.staff_last_read_at, '1970-01-01 00:00:00+00'::timestamptz)
                else coalesce(ps.last_read_at, '1970-01-01 00:00:00+00'::timestamptz) end as read_at
    from participant_scope ps
  )
  select marker.conversation_id,
         marker.user_id,
         coalesce(sum(unread.n), 0)::integer as unread_count
  from marker_scope marker
  cross join lateral (
    select count(*) as n
    from (
      -- Con marca por número: los mensajes posteriores de ESTA conversación,
      -- por su índice (conversation_id, message_sequence).
      select newer.type, newer.message_direction, newer.sender_id
      from public.messages newer
      where marker.read_message_sequence is not null
        and newer.conversation_id = marker.conversation_id
        and newer.tenant_id = marker.tenant_id
        and newer.message_sequence > marker.read_message_sequence
      union all
      -- Sin marca por número: por fecha, con (conversation_id, created_at).
      select newer.type, newer.message_direction, newer.sender_id
      from public.messages newer
      where marker.read_message_sequence is null
        and newer.conversation_id = marker.conversation_id
        and newer.tenant_id = marker.tenant_id
        and newer.created_at > marker.read_at
    ) message
    where coalesce(message.type, 'text') <> 'system'
      and case when marker.conversation_type = 'support' and marker.participant_is_staff
               then message.message_direction = 'inbound'
                    or (message.message_direction is null
                        and (message.sender_id is null
                             or exists (select 1 from public.customers sender_customer
                                        where sender_customer.auth_user_id = message.sender_id
                                          and sender_customer.tenant_id = marker.tenant_id)))
               else message.sender_id is distinct from marker.user_id end
  ) unread
  group by marker.conversation_id, marker.user_id;
$$;

grant execute on function pg_temp.previous_conversations(text), pg_temp.previous_unread() to authenticated;
create function pg_temp.k(n int) returns uuid language sql immutable strict as $$
  select ('73c00000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.identify(n int) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',case when n is null then '{}' else
    json_build_object('sub',pg_temp.k(n),'role','authenticated')::text end,true);
  perform set_config('request.jwt.claim.sub',coalesce(pg_temp.k(n)::text,''),true);
end;
$$;

-- 11 y 12 son del primer taller, 13 del segundo. 14 y 15 son clientes
-- del portal. 16 es personal inactivo, 17 no tiene perfil, 18 pertenece a
-- un taller inactivo. 19 participa en un chat interno sin el administrador.
set local session_replication_role = replica;
insert into public.tenants(id,shop_name,is_active)
select pg_temp.k(n),'Taller de ejemplo '||n,n<>3 from generate_series(1,3) n;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.k(n),'authenticated','authenticated','inbox-change-'||n||'@example.invalid','',now(),
       '{}','{}',now(),now() from generate_series(11,19) n;
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
select pg_temp.k(n), pg_temp.k(shop),case when n in (12,19) then 'mechanic' else 'admin' end,'{}',n<>16
  from (values (11,1),(12,1),(13,2),(16,1),(18,3),(19,1)) t(n,shop);
insert into public.customers(id,tenant_id,name,auth_user_id,is_active)
select pg_temp.k(10+n), pg_temp.k(1),'Contacto sintético '||n,pg_temp.k(n),true
from generate_series(14,15) n;
insert into public.conversations(id,tenant_id,type,channel,counterparty_type,status,created_by,last_message_at,updated_at)
select pg_temp.k(n), pg_temp.k(case n when 107 then 2 when 108 then 3 else 1 end),
       case when n between 104 and 106 then 'internal' else 'support' end,
       case when n in (101,102) then 'website_portal' when n between 104 and 106 then 'internal' else 'whatsapp' end,
       case when n=109 then 'supplier' when n between 104 and 106 then 'internal' else 'customer' end,
       'active', pg_temp.k(case n when 101 then 14 when 102 then 15 when 104 then 11 when 105 then 19 when 106 then 11 end),
       case when n<>103 then now() - (n/2)*interval '1 minute' end,
       now() - interval '1 hour'
from generate_series(101,172) n;
insert into public.conversation_participants(conversation_id,tenant_id,user_id,role,last_read_at)
select pg_temp.k(c),pg_temp.k(1),pg_temp.k(actor),'member',now()-interval '5 days'
from (values (101,14),(103,11),(104,11),(104,12),(105,19),(109,15)) t(c,actor);
insert into public.conversation_contexts(conversation_id,tenant_id,context_type,context_id,is_primary,added_at)
values (pg_temp.k(101),pg_temp.k(1),'customer',pg_temp.k(24),true,now());
insert into public.messages(id,conversation_id,tenant_id,sender_id,type,content,metadata,message_direction,created_at)
select pg_temp.k(c*10+i),pg_temp.k(c),pg_temp.k(case c when 107 then 2 when 108 then 3 else 1 end),
       pg_temp.k(case when c=104 then 12 when c=105 then 19 end),
       case when i=3 then 'system' else 'text' end,'Mensaje de prueba '||i,'{}',
       case when c not between 104 and 106 then 'inbound' end,
       now()-(4-i)*interval '1 day'
from generate_series(101,172) c cross join generate_series(1,3) i;
update public.conversations
   set staff_last_read_message_sequence=(select message_sequence from public.messages where id=pg_temp.k(1031))
 where id=pg_temp.k(103);
update public.conversations set staff_last_read_at=now() where id=pg_temp.k(102);
set local session_replication_role = origin;

select ok(not has_function_privilege('anon',p.oid,'execute')
          and has_function_privilege('authenticated',p.oid,'execute')=e.exposed
          and has_function_privilege('service_role',p.oid,'execute')=e.exposed
          and p.prosecdef=e.exposed and p.provolatile='s'
          and p.proconfig is not distinct from case when e.exposed then array['search_path=pg_catalog, public'] end,
          'permisos y entorno de '||e.signature)
from (values
  ('public.inbox_conversations_internal(uuid[],boolean,text)',false),
  ('public.inbox_unread_counts_internal(uuid[],boolean)',false),
  ('public.inbox_conversations_v1(text)',true),
  ('public.inbox_unread_counts_v1()',true),
  ('public.inbox_conversations_by_ids_v1(uuid[],text)',true),
  ('public.inbox_unread_counts_by_ids_v1(uuid[])',true)
) e(signature,exposed) join pg_proc p on p.oid=e.signature::regprocedure;

-- Comparar toda la fila, sus datos anidados y su posición. Los contadores
-- se comparan por identificador porque la vista no prescribe un orden.
create function pg_temp.compare_inbox(actor int) returns setof text language plpgsql as $$
declare
  kind text;
  label text := coalesce(actor::text,'sin sesión');
  batch uuid[] := array[pg_temp.k(109),pg_temp.k(103),pg_temp.k(104),pg_temp.k(101),
                        null,pg_temp.k(102),pg_temp.k(101),pg_temp.k(105),pg_temp.k(106),
                        pg_temp.k(107),pg_temp.k(108),pg_temp.k(888)];
begin
  perform pg_temp.identify(actor);
  foreach kind in array array[null,'support','internal'] loop
    return next is(
      (select jsonb_agg(r order by pos) from public.inbox_conversations_v1(kind) with ordinality f(r,pos)),
      (select jsonb_agg(r order by pos) from pg_temp.previous_conversations(kind) with ordinality f(r,pos)),
      'lista completa · '||label||' · '||coalesce(kind,'todas'));
    return next is(
      (select jsonb_agg(r order by pos) from public.inbox_conversations_by_ids_v1(batch,kind) with ordinality f(r,pos)),
      (select jsonb_agg(r order by pos) from pg_temp.previous_conversations(kind) with ordinality f(r,pos)
        where (r->>'id')::uuid=any(batch)),
      'selección mixta · '||label||' · '||coalesce(kind,'todas'));
  end loop;
  return next is(
    (select jsonb_agg(to_jsonb(r) order by conversation_id) from public.conversation_unread_counts r),
    (select jsonb_agg(to_jsonb(r) order by conversation_id) from pg_temp.previous_unread() r),
    'marcas de la bandeja · '||label);
  return next is(
    (select jsonb_agg(to_jsonb(r) order by conversation_id) from public.inbox_unread_counts_by_ids_v1(batch) r),
    (select jsonb_agg(to_jsonb(r) order by conversation_id) from pg_temp.previous_unread() r
      where r.conversation_id=any(batch)),
    'marcas de la selección · '||label);
end;
$$;

set local role authenticated;
select pg_temp.compare_inbox(n) from unnest(array[11,12,13,14,15,16,17,18,19,null,11]) n;

select is((select count(*) from public.inbox_conversations_by_ids_v1(ids)),0::bigint,
          'la selección '||label||' no carga la bandeja')
from (values ('nula',null::uuid[]),('vacía','{}'),('sin identificadores',array[null::uuid])) t(label,ids);
select is((select count(*) from public.inbox_unread_counts_by_ids_v1(ids)),0::bigint,
          'la selección '||label||' no cuenta toda la bandeja')
from (values ('nula',null::uuid[]),('vacía','{}'),('sin identificadores',array[null::uuid])) t(label,ids);
select is((select count(*) from public.inbox_conversations_by_ids_v1(
  array[pg_temp.k(101),pg_temp.k(101),pg_temp.k(107),pg_temp.k(105),pg_temp.k(106)])),1::bigint,
  'no se duplican filas ni se abre el otro taller, un interno ajeno o un chat sin participantes');
select is((select c#>>'{conversation_contexts,0,context_id}' from public.inbox_conversations_by_ids_v1(
  array[pg_temp.k(101)]) c),pg_temp.k(24)::text,'la fila incluye su contexto');
select is((select unread_count from public.inbox_unread_counts_by_ids_v1(array[pg_temp.k(103)])),1,
  'se usa la marca compartida de secuencia aunque el usuario tenga otra por fecha');
select is((select unread_count from public.inbox_unread_counts_by_ids_v1(array[pg_temp.k(102)])),0,
  'un chat ya leído también devuelve su contador en cero');
select pg_temp.identify(15);
select is((select count(*) from public.inbox_conversations_by_ids_v1(
  array[pg_temp.k(102),pg_temp.k(101),pg_temp.k(109)])),1::bigint,
  'cliente que creó el chat sólo ve el propio, incluso si figura en otro de proveedor');
select pg_temp.identify(11);

-- Después de varios cambios de identidad, comprobar una desaparición real
-- y una pérdida de acceso con el mismo ID y la misma sesión.
reset role;
delete from public.conversation_participants where conversation_id=pg_temp.k(104) and user_id=pg_temp.k(11);
delete from public.conversations where id=pg_temp.k(110);
set local role authenticated;
select is((select count(*) from public.inbox_conversations_by_ids_v1(array[pg_temp.k(104),pg_temp.k(110)])),
          0::bigint,'al perder el acceso o eliminarse un chat ya no aparece en la selección');
select is((select count(*) from public.inbox_unread_counts_by_ids_v1(array[pg_temp.k(104),pg_temp.k(110)])),
          0::bigint,'tampoco queda su contador');
reset role;

-- Con un plan reutilizado, un aviso debe leer los mensajes y armar los
-- contextos sólo para las conversaciones pedidas. Contar accesos físicos
-- permite detectar el error de filtrar por fuera del resultado completo.
set local plan_cache_mode = force_generic_plan;
create function pg_temp.scans(rel regclass) returns bigint language sql volatile as $$
  select coalesce(seq_scan,0)+coalesce(idx_scan,0) from pg_stat_xact_user_tables where relid=rel
$$;
create temporary table accesses(observation integer primary key, contexts bigint, messages bigint) on commit drop;
insert into accesses values(0,pg_temp.scans('public.conversation_contexts'),pg_temp.scans('public.messages'));
set local role authenticated;
select is((select count(*) from public.inbox_conversations_by_ids_v1(array[pg_temp.k(101)])),1::bigint,
          'se actualiza exactamente un chat');
select is((select count(*) from public.inbox_unread_counts_by_ids_v1(array[pg_temp.k(101)])),1::bigint,
          'se calcula exactamente un contador');
reset role;
insert into accesses values(1,pg_temp.scans('public.conversation_contexts'),pg_temp.scans('public.messages'));
set local role authenticated;
select cmp_ok((select count(*) from public.inbox_conversations_v1()),'>',60::bigint,'la referencia tiene más de 60 chats');
select cmp_ok((select count(*) from public.inbox_unread_counts_v1()),'>',60::bigint,'hay más de 60 contadores');
reset role;
insert into accesses values(2,pg_temp.scans('public.conversation_contexts'),pg_temp.scans('public.messages'));
select ok(c.contexts-b.contexts >= 60 and b.contexts-a.contexts between 1 and 3,
          'un aviso arma los contextos de un chat, no los de toda la bandeja')
from accesses a, accesses b, accesses c where a.observation=0 and b.observation=1 and c.observation=2;
select ok(c.messages-b.messages >= 60 and b.messages-a.messages between 1 and 3,
          'los no leídos de un chat se calculan sin recorrer mensajes de la bandeja completa')
from accesses a, accesses b, accesses c where a.observation=0 and b.observation=1 and c.observation=2;
select * from finish();
rollback;
