-- La comisión de tarjetas se pregunta cuando el mes está leído entero. Octubre y
-- noviembre de 2026 nunca contaban como completos: entre el viernes 30 y el lunes 2
-- no hubo movimientos, y las cartolas sólo dicen los días que los tuvieron.
-- Vuelta atrás: el cuerpo de public.bank_commissions_internal en 20261220130000.
begin;
set local lock_timeout = '5s';
do $patch$
declare b text;
begin
  select prosrc into strict b from pg_proc where oid='public.bank_commissions_internal(uuid)'::regprocedure;
  if md5(b)='c6328d49fcb6fa87fd3a981d9292f6aa' then return; end if;
  if md5(b)<>'2642988065a6a934fe3d9767ec0970b5' then raise exception 'Revisar bank_commissions_internal'; end if;
  execute replace(pg_get_functiondef('public.bank_commissions_internal(uuid)'::regprocedure),$was$  ), coverage as (
    select b.bank_id,range_agg(daterange(p.first_day,p.last_day,'[]')) as covered
      from (select distinct bank_id from terminals) b
      cross join lateral public.bank_periods_internal(p_tenant,b.bank_id) p
     where p.last_day >= p.first_day
     group by b.bank_id
$was$,$now$  ), periods as materialized (
    select b.bank_id,p.*
      from (select distinct bank_id from terminals) b
      cross join lateral public.bank_periods_internal(p_tenant,b.bank_id) p
     where p.last_day >= p.first_day
  ), coverage as (
    select bank_id,range_agg(days) as covered from (
      select bank_id,daterange(first_day,last_day,'[]') as days from periods
      union all
      -- Un fin de semana sin movimientos no sale en ninguna cartola. Si el
      -- saldo con que cierra una es el que abre la siguiente, no falta nada.
      -- Es la misma regla con que la mirada descarta un hueco.
      select cur.bank_id,daterange(prev.last_day,cur.first_day,'[]')
        from periods cur cross join lateral (
          select p.last_day,p.closing from periods p
           where p.bank_id=cur.bank_id and p.first_day<cur.first_day
           order by p.last_day desc,p.id limit 1) prev
       where prev.last_day<cur.first_day and prev.closing=cur.opening
    ) known group by bank_id
$now$);
  select prosrc into strict b from pg_proc where oid='public.bank_commissions_internal(uuid)'::regprocedure;
  if md5(b)<>'c6328d49fcb6fa87fd3a981d9292f6aa' then raise exception 'Revisar bank_commissions_internal'; end if;
end $patch$;
commit;
