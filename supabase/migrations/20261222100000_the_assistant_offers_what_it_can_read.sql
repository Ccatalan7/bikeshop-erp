-- El asistente ofrecía leer una vista que después le rechazaba (2026-12-21).
--
-- `assistant_query_data_v2` no deja leer nada fuera de `public`: mira el plan de la consulta y corta
-- con «Invalid data query». `data_table_internal_v1`, que decide qué se ofrece, no miraba de dónde
-- lee una vista. Con `bike_model_reference_images`, que lee los archivos de `storage.objects`, el
-- asistente la veía en la lista, preguntaba y recibía un error.
--
-- Ahora se ofrece sólo lo que la consulta acepta. No cambia qué puede leer nadie: lo que se saca de
-- la lista ya se rechazaba.
begin;

set local lock_timeout = '5s';

create or replace function assistant_runtime.data_table_internal_v1(p_name text)
returns table (relation oid, columns text[], only_rows text)
language sql stable
set search_path to 'pg_catalog'
as $$
  select c.oid, array_agg(a.attname::text order by a.attnum),
         nullif(concat_ws(' and ',
           -- Lo publicado en la tienda lo puede leer cualquiera, también de otro taller: aquí, lo de
           -- éste y lo que es de todos.
           case when c.relname = 'tenants' then 'id = (select public.user_tenant_id())'
                when bool_or(a.attname = 'tenant_id')
                  then '(tenant_id is null or tenant_id = (select public.user_tenant_id()))' end,
           case when bool_or(a.attname = 'key') and bool_or(a.attname = 'value')
             then format('key !~* %L', assistant_runtime.data_secret_pattern_internal_v1()) end), '')
    from pg_class c
    join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
    join pg_type t on t.oid = a.atttypid
   where c.relnamespace = 'public'::regnamespace and c.relname = p_name
     and c.relname !~ assistant_runtime.data_hidden_pattern_internal_v1()
     and case c.relkind
           when 'v' then coalesce(c.reloptions, '{}') && array['security_invoker=true', 'security_invoker=on']
           else c.relkind in ('r', 'p') and c.relrowsecurity end
     -- Una vista que usa una función que la persona no puede llamar, tampoco la puede leer.
     and not exists (
       select 1 from pg_rewrite r
         join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = r.oid
          and d.refclassid = 'pg_proc'::regclass
        where r.ev_class = c.oid and not has_function_privilege('authenticated', d.refobjid, 'execute'))
     -- Una vista que lee fuera de `public` (los archivos, las cuentas) la rechaza la consulta,
     -- también si lo hace a través de otra vista: ofrecerla era hacer preguntar en vano.
     and not exists (
       with recursive read_by(oid) as (
         select c.oid
         union
         select d.refobjid
           from read_by
           join pg_rewrite r on r.ev_class = read_by.oid
           join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = r.oid
            and d.refclassid = 'pg_class'::regclass)
       select 1 from read_by join pg_class source on source.oid = read_by.oid
        where source.relnamespace <> 'public'::regnamespace)
     and has_column_privilege('authenticated', c.oid, a.attnum, 'select')
     and a.attname !~* assistant_runtime.data_secret_pattern_internal_v1()
     and t.typname not in ('bytea', 'tsvector', 'vector', 'halfvec')
   group by c.oid, c.relname
$$;

commit;
