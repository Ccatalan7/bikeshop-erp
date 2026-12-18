-- Verifica 20261218225000_web_presence_error_has_its_tenant.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (position('run.tenant_id is not null' in (
              select prosrc from pg_proc
               where oid = 'public.invoke_web_presence_collect(text)'::regprocedure)) > 0)::integer
       as el_error_lleva_su_taller;

select 1 / (exists (select 1 from pg_trigger t
                     where t.tgrelid = 'public.web_presence_runs'::regclass
                       and t.tgname = 'zz_row_without_tenant_shadow'
                       and t.tgenabled = 'O'))::integer
       as las_corridas_en_la_sombra;
