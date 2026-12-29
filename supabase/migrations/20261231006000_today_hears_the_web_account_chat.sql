-- «Hoy» oye el chat de «Mi cuenta» como los demás, y dice quién está con la misma regla que todo el ERP.
--
-- 1. En el chat de la cuenta del cliente en la web, sólo el primer mensaje lleva escrito de quién es; los siguientes no,
--    porque la seguridad de la tabla no deja que quien escribe lo diga. La app, los avisos al teléfono, los no leídos y
--    el asistente ya lo deducen de quién escribió. «Hoy» no, y fallaba para los dos lados (medido el 2026-12-29): una
--    respuesta mandada a los seis minutos no sacó la fila, que siguió dos días a la vista, y cuando el mismo cliente
--    volvió a preguntar tres días después «Hoy» no lo mostró. Tampoco decía su nombre ni unía el mensaje a su bici.
-- 2. Quién está frente a una cuenta tenía dos reglas, la de aquí y `shop_person_at_internal` (20261231160000). Queda
--    una. En las dos funciones que la usan la llamada es de plpgsql, que la busca al correr: así esta migración se puede
--    aplicar antes que aquélla en una base nueva.
-- 3. Los chats de WhatsApp los lee Claude y saca de la lista lo que no pide nada. El de la web y los de Instagram y
--    Messenger no: ahí «nos vemos en un rato» quedaba seis días esperando respuesta. En ésos decide qué dice el mensaje,
--    y se entiende mejor.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Hoy».
-- Prueba: supabase/tests/today_hears_the_web_account_chat.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231006000_today_hears_the_web_account_chat.sql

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

-- 1. De quién es cada mensaje de la web --------------------------------------------------------------------------

select pg_temp.patch_function('public.agent_today_chats_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$  select conv.id, conv.channel, wa.customer_id, coalesce(wa.contact_name, meta.contact_name, meta.username),$a$,
$b$  select conv.id, conv.channel, coalesce(wa.customer_id, web.customer_id), coalesce(wa.contact_name, meta.contact_name, meta.username, web.name),$b$),
  jsonb_build_array($a$    from public.conversations conv
    left join lateral ($a$,
$b$    from public.conversations conv
    -- El chat de «Mi cuenta» no dice de quién es cada mensaje (20261231006000): lo dice quién lo escribió.
    cross join (select coalesce(array_agg(profile.user_id), '{}') as ids
                  from public.user_profiles profile where profile.tenant_id = p_tenant_id) staff
    left join lateral (
      select owner.id as customer_id, owner.name
        from public.conversation_participants member
        join public.customers owner on owner.auth_user_id = member.user_id and owner.tenant_id = p_tenant_id
       where conv.channel = 'website_portal' and member.conversation_id = conv.id and member.tenant_id = p_tenant_id
         and member.user_id <> all (staff.ids)
       order by member.created_at, member.user_id
       limit 1) web on true
    left join lateral ($b$),
  jsonb_build_array($a$public.message_said_internal(m.content, m.metadata) as content, m.message_direction
        from$a$,
$b$public.message_said_internal(m.content, m.metadata) as content,
             coalesce(m.message_direction, case when conv.channel <> 'website_portal' then null when m.sender_id = any (staff.ids) then 'outbound' else 'inbound' end) as message_direction
        from$b$),
  jsonb_build_array($a$m.tenant_id = p_tenant_id and m.message_direction = 'outbound'
         and coalesce(m.type, 'text') <> 'system'$a$,
$b$m.tenant_id = p_tenant_id
         and coalesce(m.message_direction, case when conv.channel <> 'website_portal' then null when m.sender_id = any (staff.ids) then 'outbound' else 'inbound' end) = 'outbound'
         and coalesce(m.type, 'text') <> 'system'$b$),
  jsonb_build_array($a$m.tenant_id = p_tenant_id and m.message_direction = 'inbound'
         and m.message_sequence > coalesce(person.message_sequence, 0)$a$,
$b$m.tenant_id = p_tenant_id and coalesce(m.type, 'text') <> 'system'
         and coalesce(m.message_direction, case when conv.channel <> 'website_portal' then null when m.sender_id = any (staff.ids) then 'outbound' else 'inbound' end) = 'inbound'
         and m.message_sequence > coalesce(person.message_sequence, 0)$b$),
  jsonb_build_array($a$         and public.agent_today_is_question_internal(public.message_said_internal(m.content, m.metadata))$a$,
$b$         -- Un gracias con nombre o el saludo automático de otro local no esperan nada. Y donde Claude no lee el chat,
         -- «nos vemos en un rato» tampoco queda esperando. Una sola regla: la misma que pesa el mensaje.
         and public.agent_today_asks_internal(public.message_said_internal(m.content, m.metadata)) > case conv.channel when 'whatsapp' then 0 else 0.2 end$b$)));

-- 2. Una sola regla de quién está ----------------------------------------------------------------------------------

create or replace function public.agent_today_person_internal(p_tenant_id uuid, p_user_id uuid, p_now timestamptz)
returns text
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
begin
  return nullif(split_part(btrim(public.shop_person_at_internal(p_tenant_id, p_user_id, p_now, false)#>>'{person,name}'), ' ', 1), '');
end;
$$;
revoke all on function public.agent_today_person_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($a$    select distinct profile.user_id, profile.role = 'mechanic' as bench
      from public.attendances shift
      join public.user_profiles profile on profile.employee_id = shift.employee_id and profile.tenant_id = p_tenant_id and profile.is_active
     where shift.tenant_id = p_tenant_id and shift.check_out is null and shift.check_in between p_now - interval '14 hours' and p_now)$a$,
$b$    select distinct profile.user_id, profile.role = 'mechanic' as bench
      from public.shop_people_here_internal(p_tenant_id, p_now) shift
      join public.user_profiles profile on profile.user_id = shift.user_id and profile.tenant_id = p_tenant_id and profile.is_active)$b$)));

-- 3. Qué espera respuesta y qué no --------------------------------------------------------------------------------------

-- Cuánto espera respuesta un mensaje: 1 pregunta · 0,6 no se sabe · 0,2 avisa que viene · 0 nada. Un «gracias» con el
-- nombre de quien atendió no pregunta; «estará lista la bici», sin signo, sí. «Aprobado» no pregunta, pero hay que
-- hacer algo: si Claude no lo alcanzó a leer, queda a la vista.
create or replace function public.agent_today_asks_internal(p_text text)
returns numeric
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when f.t !~ '[a-z0-9]' then 0
    when f.t ~ 'gracias por (comunicart|contactar|escribir)|te responderemos|mensaje automatico|en este momento no (podemos|estamos)' then 0
    when f.t ~ '[?¿]' or f.t ~ ('\m(qu?e? hora|precio|cuant[oa]s?|cuesta|costo|costaria|valor|para cuando|cual(es)?|de casualidad|hasta q|'
                || 'algun[ao]? (noticia|novedad)|noticias|como va|(esta|estara|estan|estaran) list[oa]s?|arreglan|reparan|venden|les escribo por|'
                || 'me interesa(ria)?|sigue disponible|estoy (afuera|aca|llegando|casi llegando))\M') then 1
    when f.t ~ ('^\W*((hol[a-z]*|muchas|muchisimas|mil|si+|ya+p?|bueno|gracia+s+|agradecid[oa]s?|a+h*|ok|ok(ey|ay|a+|ok|is+)|vale|dale|perfecto|perfe|listo|'
                || 'genial+|buenisimo|excelente|super|impeque|impecable|bacan|bkn|esta (super|perfecto|bien)|la raja|ahora si|'
                || 'igual|igualmente|de nada|claro|buenas noches|saludos|slds|sldos|toda la razon|'
                || 'salu2|chao|chau|adios|nos vemos|pronto|hasta luego|hasta pronto|un abrazo|abrazos?|se notaba|entiendo|entonces|de todos modos|'
                || 'sticker|no hay problema|quedo|qued[oa]|muy bien|bien|suave|'
                || 'compa|amigos?|chiquillos|cabros|por (el|la|los|todo|avisar|tu|su) ?\w*)\W*)+$')
         -- «Hola» solo abre una conversación: alguien tiene que contestarle.
         and f.t !~ '^\W*hol[a-z]*\W*$' then 0
    when f.t ~ '^\W*(hol[a-z]*\W+)?((muchas|muchisimas|mil|ok|ya|dale|vale|perfecto|si)\W+)*gracia+s+(\W+[a-z]+)?\W*$' then 0
    when f.t ~ ('\m(voy|vamos|ire|vaya|pasare|paso|pasar|llego|en camino|a buscar|la busco|alcanzo|nos vemos|(en un|al|mas) rato|estare|retirare|'
                || 'puedo ir|(la|lo|las|los) llevo|vengo|vendre|apenas (tenga|pueda)|cuando (lo|la) tenga)\M') then 0.2
    when f.t ~ ('\m(tienen?|tendran?|hay|habra|h?abren|abiertos?|abrieron|atienden|atencion|horario|quisiera|queria|quiero|necesito|'
                || 'podrian?|pueden?|puede|me daria|consulta|consultar|pregunta|preguntar|problemas?|dudas?|reclamo|saber|novedades|'
                || 'diagnostico|presupuesto|cotizar|cotizacion|cambiar|cambien|arreglar|arreglen|arregle|saquen|saquenla)\M') then 1
    else 0.6 end
    from (select public.mail_fold_internal(coalesce(p_text, '')) as t) f
$$;

commit;
