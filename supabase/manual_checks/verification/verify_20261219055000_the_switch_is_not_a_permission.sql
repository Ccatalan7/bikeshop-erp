-- Verifica 20261219055000_the_switch_is_not_a_permission.sql. Corre en solo lectura.
-- Si falla, «division by zero».
select 1 / (position('ai.read.data' in def) > position('authority_fingerprint := encode(' in def)
            and (length(def) - length(replace(def, '"ai.read.data"', ''))) = length('"ai.read.data"')
            and not has_function_privilege('authenticated', 'public.assistant_current_authority_internal_v1()', 'execute')
           )::integer as la_huella_no_la_incluye
  from pg_get_functiondef('public.assistant_current_authority_internal_v1()'::regprocedure) def;
