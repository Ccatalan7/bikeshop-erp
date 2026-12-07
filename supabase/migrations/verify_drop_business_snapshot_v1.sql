-- Read-back for 20261206235000_drop_business_snapshot_v1.sql.

-- La cuenta vieja ya no existe.
select 1 / (count(*) = 0)::integer as old_snapshot_is_gone
from pg_proc procedure
join pg_namespace namespace on namespace.oid = procedure.pronamespace
where namespace.nspname = 'public'
  and procedure.proname = 'assistant_get_business_snapshot_v1';

-- Y la que la reemplaza sigue ahí, atada a quien pregunta.
select 1 / count(*)::integer as snapshot_v2_remains
from pg_proc
where oid = 'public.assistant_get_business_snapshot_v2(text)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute');
