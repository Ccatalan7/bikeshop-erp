-- Vuelta atrás de 20261218224000_rows_without_a_tenant_in_shadow.sql.
-- Saca los 26 disparadores, la función y las dos tablas privadas. Lo anotado se pierde:
-- si hay algo, se copia antes (select * from private.rows_without_tenant).
-- Para sólo apagarla, sin vuelta atrás: update private.rows_without_tenant_switch set enabled = false;
begin;
set local lock_timeout = '3s';

do $do$
declare
  v_table regclass;
begin
  for v_table in
    select t.tgrelid::regclass from pg_trigger t
     where t.tgname = 'zz_row_without_tenant_shadow' and not t.tgisinternal
  loop
    execute format('drop trigger zz_row_without_tenant_shadow on %s', v_table);
  end loop;
end;
$do$;

drop function if exists private.note_row_without_tenant();
drop table if exists private.rows_without_tenant;
drop table if exists private.rows_without_tenant_switch;

commit;
