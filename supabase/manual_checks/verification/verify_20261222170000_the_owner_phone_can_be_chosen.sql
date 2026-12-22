-- Sólo lectura, después de 20261222170000. Reemplaza las huellas de `phone_handoff_targets_v1`
-- y `phone_handoff_start_v1` que traen las verificaciones de 20261222130000 y 20261222140000.
with esperadas (firma, huella) as (values
  ('public.phone_handoff_targets_v2()', '71b06f04f19df963b94f2481886eb0b4'),
  ('public.phone_handoff_targets_v1()', '2b7faaa1028b17aec058bf232c2948cf'),
  ('public.phone_handoff_start_v1(uuid,uuid,uuid,uuid,boolean,uuid)', '59d68af19595f6361d4d55cd701c78f0')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
    and bool_and(not has_function_privilege('anon', p.oid, 'execute'))
    and bool_and(not has_function_privilege('service_role', p.oid, 'execute'))
  then 1 else 0 end) as telefonos_que_se_ofrecen
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);

-- El taller tiene anotado a quien manda, y es alguien activo: sin eso su teléfono no iría marcado.
select 1 / (case when count(*) > 0 and bool_and(person.is_active) then 1 else 0 end) as dueno_anotado
from public.company_settings s
join public.user_profiles person on person.tenant_id = s.tenant_id
 and person.user_id = public.agent_today_owner_internal(s.tenant_id)
where s.key = 'agent_today_owner';
