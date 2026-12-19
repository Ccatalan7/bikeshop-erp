-- Sólo lectura. Las cuatro firmas públicas tienen la misma autorización.
-- Los dos auxiliares son privados e incorporables, sin privilegios de su dueño.
select 1 / (count(*)=6 and bool_and(
    md5(p.prosrc)=e.body_hash
    and p.prosecdef=e.exposed and p.provolatile='s' and p.proretset
    and l.lanname=case when e.exposed then 'plpgsql' else 'sql' end
    and p.proconfig is not distinct from case when e.exposed then array['search_path=pg_catalog, public'] end
    and not has_function_privilege('anon',p.oid,'execute')
    and has_function_privilege('authenticated',p.oid,'execute')=e.exposed
    and has_function_privilege('service_role',p.oid,'execute')=e.exposed
  ))::integer as inbox_reads_changed_conversations
from (values
  ('public.inbox_conversations_internal(uuid[],boolean,text)', '02a2f75898c49549f29aea46f54a1ff0', false),
  ('public.inbox_conversations_v1(text)', '82224e120c28359c767864820e6f1c4b', true),
  ('public.inbox_conversations_by_ids_v1(uuid[],text)', '25021bda2500b0782750ebd49f55d70d', true),
  ('public.inbox_unread_counts_internal(uuid[],boolean)', '9b5d6ee607e081097c2ced5efa0968fc', false),
  ('public.inbox_unread_counts_v1()', '1d5a20dbfacf5917da0f9a423bc4bbcd', true),
  ('public.inbox_unread_counts_by_ids_v1(uuid[])', '525e4cc99685f08bced8ca73953666cb', true)
) e(signature,body_hash,exposed)
join pg_proc p on p.oid=to_regprocedure(e.signature)
join pg_language l on l.oid=p.prolang;
