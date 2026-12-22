-- Sólo lectura, después de 20261222140000. Una definición distinta o un permiso de más
-- debe fallar. Reemplaza la huella de esta función que trae la verificación de 20261222130000.
select 1 / (case when p.prosecdef and md5(p.prosrc) = 'a48a921ab37ac9267ea01c4428687b40'
    and has_function_privilege('authenticated', p.oid, 'execute')
    and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('service_role', p.oid, 'execute')
  then 1 else 0 end) as telefonos_que_se_ofrecen
from (select to_regprocedure('public.phone_handoff_targets_v1()') as oid) f left join pg_proc p on p.oid = f.oid;

-- El taller tiene anotado a quien manda, y es alguien activo: sin eso su teléfono se ofrecería.
select 1 / (case when count(*) > 0 and bool_and(person.is_active) then 1 else 0 end) as dueno_anotado
from public.company_settings s
join public.user_profiles person on person.tenant_id = s.tenant_id
 and person.user_id = public.agent_today_owner_internal(s.tenant_id)
where s.key = 'agent_today_owner';
