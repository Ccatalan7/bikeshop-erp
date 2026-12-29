-- Vuelta atrás de 20261231006000: «Hoy» deja de deducir de quién es cada mensaje de la web y vuelve a su regla de quién está.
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

select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($b$    select distinct profile.user_id, profile.role = 'mechanic' as bench
      from public.shop_people_here_internal(p_tenant_id, p_now) shift
      join public.user_profiles profile on profile.user_id = shift.user_id and profile.tenant_id = p_tenant_id and profile.is_active)$b$, $a$    select distinct profile.user_id, profile.role = 'mechanic' as bench
      from public.attendances shift
      join public.user_profiles profile on profile.employee_id = shift.employee_id and profile.tenant_id = p_tenant_id and profile.is_active
     where shift.tenant_id = p_tenant_id and shift.check_out is null and shift.check_in between p_now - interval '14 hours' and p_now)$a$)));

select pg_temp.patch_function('public.agent_today_chats_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$  select conv.id, conv.channel, coalesce(wa.customer_id, web.customer_id), coalesce(wa.contact_name, meta.contact_name, meta.username, web.name),$b$, $a$  select conv.id, conv.channel, wa.customer_id, coalesce(wa.contact_name, meta.contact_name, meta.username),$a$),
  jsonb_build_array($b$    from public.conversations conv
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
    left join lateral ($b$, $a$    from public.conversations conv
    left join lateral ($a$),
  jsonb_build_array($b$public.message_said_internal(m.content, m.metadata) as content,
             coalesce(m.message_direction, case when conv.channel <> 'website_portal' then null when m.sender_id = any (staff.ids) then 'outbound' else 'inbound' end) as message_direction
        from$b$, $a$public.message_said_internal(m.content, m.metadata) as content, m.message_direction
        from$a$),
  jsonb_build_array($b$m.tenant_id = p_tenant_id
         and coalesce(m.message_direction, case when conv.channel <> 'website_portal' then null when m.sender_id = any (staff.ids) then 'outbound' else 'inbound' end) = 'outbound'
         and coalesce(m.type, 'text') <> 'system'$b$, $a$m.tenant_id = p_tenant_id and m.message_direction = 'outbound'
         and coalesce(m.type, 'text') <> 'system'$a$),
  jsonb_build_array($b$m.tenant_id = p_tenant_id and coalesce(m.type, 'text') <> 'system'
         and coalesce(m.message_direction, case when conv.channel <> 'website_portal' then null when m.sender_id = any (staff.ids) then 'outbound' else 'inbound' end) = 'inbound'
         and m.message_sequence > coalesce(person.message_sequence, 0)$b$, $a$m.tenant_id = p_tenant_id and m.message_direction = 'inbound'
         and m.message_sequence > coalesce(person.message_sequence, 0)$a$),
  jsonb_build_array($b$         -- Un gracias con nombre o el saludo automático de otro local no esperan nada. Y donde Claude no lee el chat,
         -- «nos vemos en un rato» tampoco queda esperando. Una sola regla: la misma que pesa el mensaje.
         and public.agent_today_asks_internal(public.message_said_internal(m.content, m.metadata)) > case conv.channel when 'whatsapp' then 0 else 0.2 end$b$, $a$         and public.agent_today_is_question_internal(public.message_said_internal(m.content, m.metadata))$a$)));

CREATE OR REPLACE FUNCTION public.agent_today_person_internal(p_tenant_id uuid, p_user_id uuid, p_now timestamp with time zone)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with here as (
    select distinct shift.employee_id
      from public.attendances shift
     where shift.tenant_id = p_tenant_id and shift.check_out is null and shift.check_in between p_now - interval '14 hours' and p_now
  ), account as (
    select profile.employee_id,
           not exists (select 1 from public.attendances ever where ever.employee_id = profile.employee_id and ever.check_in > p_now - interval '30 days') as never_clocks
      from public.user_profiles profile
     where profile.user_id = p_user_id and profile.tenant_id = p_tenant_id
  )
  select nullif(split_part(btrim(person.first_name), ' ', 1), '')
    from public.employees person
   where person.tenant_id = p_tenant_id and person.id = coalesce(
     (select account.employee_id from account where account.never_clocks or account.employee_id in (select here.employee_id from here)),
     (select (array_agg(here.employee_id))[1] from here having count(*) = 1))
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_asks_internal(p_text text)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select case
    when f.t !~ '[a-z0-9]' then 0
    when f.t ~ 'gracias por (comunicart|contactar|escribir)|te responderemos|mensaje automatico|en este momento no (podemos|estamos)' then 0
    when f.t ~ ('^\W*((muchas|muchisimas|mil|si+|ya+p?|bueno|gracia+s+|agradecid[oa]s?|ok|oka|okey|okay|vale|dale|perfecto|perfe|listo|'
                || 'genial+|buenisimo|excelente|super|impeque|impecable|igual|igualmente|de nada|claro|buenas noches|saludos|slds|sldos|'
                || 'salu2|chao|chau|adios|nos vemos|pronto|hasta luego|hasta pronto|un abrazo|abrazos?|se notaba|entiendo|de todos modos|'
                || 'sticker|demosle|apruebo|acepto|las condiciones|revisar y aprobar|no hay problema|quedo|qued[oa]|muy bien|bien|suave|'
                || 'compa|amigos?|chiquillos|cabros|por (el|la|los|todo|avisar|tu|su) ?\w*)\W*)+$') then 0
    when f.t ~ '[?¿]' or f.t ~ '\m(que hora|precio|cuanto|cuanta|cuesta|costo|costaria|valor|para cuando)\M' then 1
    when f.t ~ '\m(voy|vamos|ire|vaya|pasare|paso|pasar|llego|en camino|a buscar|la busco|alcanzo)\M' then 0.2
    when f.t ~ ('\m(tienen?|tendran?|hay|habra|h?abren|abiertos?|abrieron|atienden|atencion|horario|quisiera|queria|quiero|necesito|'
                || 'podrian?|pueden?|puede|me daria|consulta|consultar|pregunta|preguntar|problemas?|dudas?|reclamo|saber|novedades|'
                || 'diagnostico|presupuesto|cotizar|cotizacion|cambiar|cambien|arreglar|arreglen|arregle|saquen|saquenla)\M') then 1
    else 0.6 end
    from (select public.mail_fold_internal(coalesce(p_text, '')) as t) f
$function$;

commit;
