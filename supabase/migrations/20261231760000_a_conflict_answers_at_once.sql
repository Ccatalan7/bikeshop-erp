-- «Otra persona lo cambió antes» es una respuesta, no un tropiezo (R-101, R-383).
--
-- PostgREST 14 toma un 40001 por una transacción que pasaría si se repite, y la repite sin tope: la app espera hasta que
-- el servidor corta, sin saber por qué, y la base queda dando vueltas sola. 77 funciones contestaban así un choque que
-- repetido da siempre lo mismo (la versión que la pantalla tenía ya no es la de ahora). Con PT409 llega al tiro, como un
-- 409, y la app ya sabe decirlo. El mensaje, el detalle y la pista de cada una quedan iguales.
--
-- Cuatro se quedan con 40001. En ellas la factura de un trabajo cambió entre leerla y tomarla: repetida, la misma
-- transacción lee la de ahora y pasa, que es para lo que ese código existe.
--
-- Se reescribe lo que hay en la base, palabra por palabra salvo el código, y no una copia de los cuerpos.
--
-- Prueba: supabase/tests/a_conflict_answers_at_once.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231760000_a_conflict_answers_at_once.sql

begin;

set local lock_timeout = '3s';

do $migration$
declare
  -- El vínculo entre un trabajo y su factura, tomado en dos pasos.
  v_passes_if_repeated constant text[] := array[
    'classify_mechanic_job_as_sale',
    'create_billable_invoice_from_mechanic_job',
    'decide_mechanic_job_warranty_claim',
    'sync_job_to_invoice'
  ];
  v_raise constant text := $re$(errcode\s*=\s*)'(?:40001|serialization_failure)'$re$;
  v_function record;
  v_done integer := 0;
begin
  for v_function in
    select p.oid, p.oid::regprocedure::text as signature
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname in ('public', 'private')
       and p.prokind = 'f'
       and p.prosrc ~* v_raise
       and not (n.nspname = 'public' and p.proname = any (v_passes_if_repeated))
     order by 2
  loop
    execute regexp_replace(pg_get_functiondef(v_function.oid), v_raise, $to$\1'PT409'$to$, 'gi');
    v_done := v_done + 1;
  end loop;

  if exists (
    select 1
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname in ('public', 'private')
       and p.prokind = 'f'
       and p.prosrc ~* v_raise
       and not (n.nspname = 'public' and p.proname = any (v_passes_if_repeated))
  ) then
    raise exception 'Quedó una función que contesta 40001';
  end if;
  raise notice 'Contestan al tiro: % funciones', v_done;
end
$migration$;

commit;
