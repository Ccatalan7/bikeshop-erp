-- Sólo lectura. Un 1 confirma la función, sus permisos y que no queda una cita
-- vigente con otra posterior para lo mismo.
select 1 / (
  exists (select from pg_proc p where p.oid = 'public.save_chat_review_visits(uuid,jsonb)'::regprocedure
           and p.prosrc like '%visit.said_at <= v_said_at%' and p.prosecdef
           and has_function_privilege('service_role', p.oid, 'execute')
           and not has_function_privilege('authenticated', p.oid, 'execute')
           and not has_function_privilege('anon', p.oid, 'execute'))
  and not exists (
    select from public.customer_visits o join public.customer_visits n
      on n.tenant_id = o.tenant_id and n.conversation_id = o.conversation_id and n.purpose = o.purpose
     and n.id <> o.id and n.review_id is distinct from o.review_id
     and (o.job_id is null or n.job_id is null or n.job_id = o.job_id)
     and n.said_at >= o.said_at and n.created_at > o.created_at
   where o.replaced_at is null)
)::integer as una_sola_cita_vigente;
