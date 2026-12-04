-- Read-back of 20261204110000. Both fail before the migration and pass after:
-- * whoever is signed in may ask what changed, the public key may not, and
--   the function derives the topics from who asks and reads only private
--   broadcasts of table changes;
-- * asked as someone of the shop, it answers with tables, operations and ids,
--   never the envelope of Realtime.

select 1 / (case when
  (select p.prosecdef
          and p.provolatile = 's'
          and position('realtime.messages' in p.prosrc) > 0
          and position('''my-table-changes:'' || v_user::text' in p.prosrc) > 0
          and position('''table-changes:'' || v_tenant::text' in p.prosrc) > 0
          and position('message.private = true' in p.prosrc) > 0
          and position('message.event = ''changed''' in p.prosrc) > 0
     from pg_proc p
    where p.oid = to_regprocedure('public.table_changes_since_v1(timestamptz)'))
  and has_function_privilege('authenticated', 'public.table_changes_since_v1(timestamptz)', 'execute')
  and not has_function_privilege('anon', 'public.table_changes_since_v1(timestamptz)', 'execute')
then 1 else 0 end) as quien_vuelve_puede_preguntar_que_cambio;

with me as materialized (
  select set_config('request.jwt.claims',
           jsonb_build_object('sub', profile.user_id, 'role', 'authenticated')::text, true) as claims,
         set_config('request.jwt.claim.sub', profile.user_id::text, true) as sub
    from public.user_profiles profile
   where profile.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
     and profile.is_active
   order by profile.user_id
   limit 1
), answer as (
  select public.table_changes_since_v1(clock_timestamp() - interval '6 hours') as told
    from me
   where me.claims is not null
     and me.sub is not null
)
select 1 / (case when
  (select count(*) = 1
          and bool_and((told ->> 'complete') in ('true', 'false'))
          and bool_and(jsonb_typeof(told -> 'changes') = 'array')
          and bool_and((told ->> 'as_of')::timestamptz <= clock_timestamp())
          and bool_and(not exists (
                select 1
                  from jsonb_array_elements(told -> 'changes') as change
                 where change ? 'id'
                    or not (change ? 'table')
                    or not (change ? 'operation')))
     from answer)
then 1 else 0 end) as responde_a_alguien_de_la_tienda_sin_contenido;
