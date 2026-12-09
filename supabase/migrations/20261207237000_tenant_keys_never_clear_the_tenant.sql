-- R-35 · Una llave con taller nunca borra el taller (2026-12-07).
--
-- Dos llaves compuestas (tenant_id, x) → (tenant_id, id) estaban como
-- ON DELETE SET NULL sin lista de columnas, y tenant_id admite nulo en sus
-- tablas: al borrar la fila apuntada, Postgres anulaba las dos columnas.
--
-- - expense_categories → accounts. Borrar la cuenta por defecto de una
--   categoría le quitaba el taller. Pasó el 2026-04-01: «Gastos Varios» quedó
--   sin taller, invisible para todos, con 18 gastos de enero a marzo, y el
--   taller creó otra igual el 2026-08-12. 20260728013000 lo arreglaba y nunca
--   se desplegó; ésta la reemplaza.
-- - mechanic_jobs → job_statuses. Borrar un estado propio con trabajos les
--   quitaba el taller. Hoy no pasa sólo porque una guardia de los trabajos
--   («Workshop entity tenant is required») rechaza ese cambio.
--
-- Arreglo:
-- - la categoría suelta sólo su cuenta: SET NULL (default_account_id);
-- - un estado con trabajos no se borra (NO ACTION, el valor por defecto),
--   igual que hoy, pero por su propia llave y no por una guardia ajena; un
--   trabajo y su estado borrados en la misma sentencia siguen pudiendo;
-- - una categoría nueva o cambiada no puede quedar sin taller (CHECK NOT
--   VALID: la de abril queda como está, con sus 18 gastos, para su propio
--   arreglo).
--
-- No cambia nada que se vea: ningún dato se mueve.

set lock_timeout = '5s';
set statement_timeout = '60s';

alter table public.expense_categories
  drop constraint expense_categories_default_account_id_fkey;
alter table public.expense_categories
  add constraint expense_categories_default_account_id_fkey
  foreign key (tenant_id, default_account_id)
  references public.accounts (tenant_id, id)
  on delete set null (default_account_id);

alter table public.expense_categories
  add constraint expense_categories_tenant_required
  check (tenant_id is not null) not valid;

alter table public.mechanic_jobs
  drop constraint mechanic_jobs_status_id_fkey;
alter table public.mechanic_jobs
  add constraint mechanic_jobs_status_id_fkey
  foreign key (tenant_id, status_id)
  references public.job_statuses (tenant_id, id)
  on delete no action;

-- Ninguna llave compuesta con el taller lo anula al borrar.
do $check$
declare
  v_open text;
begin
  select string_agg(format('%s.%s', c.conrelid::regclass, c.conname), ', ' order by 1)
    into v_open
    from pg_constraint c
   where c.contype = 'f'
     and c.connamespace = 'public'::regnamespace
     and c.confdeltype in ('n', 'd')
     and array_length(c.conkey, 1) > 1
     and exists (
       select 1
         from pg_attribute a
        where a.attrelid = c.conrelid
          and a.attnum = any (c.conkey)
          and a.attname = 'tenant_id'
          and (c.confdelsetcols is null or a.attnum = any (c.confdelsetcols))
     );
  if v_open is not null then
    raise exception 'R-35: these keys still clear the tenant on delete: %', v_open;
  end if;
end;
$check$;
