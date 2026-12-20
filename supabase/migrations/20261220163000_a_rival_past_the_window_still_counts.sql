-- Dos movimientos del mismo monto en días seguidos se frenan entre sí: ninguno
-- se cierra solo. Pero la mirada ve 120 días, y al cumplirlos el más antiguo
-- salía un día antes: el otro quedaba como único posible y se cerraba con la
-- venta ajena. Lo encontró el examen (tool/bank_engine/exam.dart) en dos casos
-- de catorce meses, los dos en su último día.
-- Los abiertos de los 57 días anteriores siguen compitiendo, retenidos: no se
-- cierran ni se preguntan. Son 57 porque el catálogo trae operaciones de hasta
-- 45 días antes y el otro dueño posible de una puede estar a 12 de ella
-- (BankAutopilot.twinDays), no del movimiento.
-- Vuelta atrás: el cuerpo de public.bank_facts_internal en 20261220130000.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  f constant regprocedure := 'public.bank_facts_internal(uuid,uuid)'::regprocedure;
  b text;
  was text;
begin
  select prosrc into strict b from pg_proc where oid=f;
  if strpos(b,'v_start-45-12 and today')>0 then return; end if;
  foreach was in array array[
      $a$'held_by_person',public.bank_held_internal(t,a,r),$a$,
      $a$'undone',public.bank_undone_internal(t,a,r) and not public.bank_drafted_internal(t,r)) as item$a$,
      $a$r.booking_date between v_start and today$a$] loop
    if length(b)-length(replace(b,was,''))<>length(was) then raise exception 'Revisar bank_facts_internal'; end if;
  end loop;
  execute replace(replace(replace(pg_get_functiondef(f),
    $a$'held_by_person',public.bank_held_internal(t,a,r),$a$,
    $a$'held_by_person',r.booking_date<v_start or public.bank_held_internal(t,a,r),$a$),
    $a$'undone',public.bank_undone_internal(t,a,r) and not public.bank_drafted_internal(t,r)) as item$a$,
    $a$'undone',r.booking_date>=v_start and public.bank_undone_internal(t,a,r)
          and not public.bank_drafted_internal(t,r)) as item$a$),
    $a$r.booking_date between v_start and today$a$,
    $a$r.booking_date between v_start-45-12 and today$a$);
end $patch$;
commit;
