-- 20261222230000. Un rango de desgaste pide lo mismo que una medición, sin inventarla.
begin;
select plan(9);
create function pg_temp.chain(p_sheet jsonb) returns text language sql as $$
  select a.seen::text || ' ' || coalesce(a.reason, '-') from public.job_sheet_asks_internal(jsonb_build_object('drivetrain', p_sheet), null) a
   where a.key = 'chain:chain'
$$;
select is(pg_temp.chain('{"chain_wear_band":"over_75"}'), 'true Muy gastada', 'más de 0,75');
select is(pg_temp.chain('{"chain_wear_band":"50_to_75"}'), 'true Gastada', 'entre 0,50 y 0,75');
select is(pg_temp.chain('{"chain_wear_band":"below_50"}'), 'true -', 'menos de 0,50 está vista y no pide nada');
select is(pg_temp.chain('{"chain_wear_percent":80}'), 'true Muy gastada', 'la medición sigue igual');
select is(pg_temp.chain('{"chain_wear_percent":0.55}'), 'true Gastada', 'también la guardada de 0 a 1');
select is(pg_temp.chain('{"chain_wear_percent":30,"chain_wear_band":"over_75"}'), 'true -', 'si hay medición, manda');
select is(pg_temp.chain('{"chain_wear_band":"raro"}'), pg_temp.chain('{"cassette_condition":"ok"}'), 'un valor que no existe no dice nada');
select is(public.quick_review_progress_internal('revisar la cadena', '{"drivetrain":{"chain_wear_band":"over_75"}}')->>'missing', '0', 'el rango acredita que se miró');
select is((select provolatile::text || prosecdef::text from pg_proc where oid = 'public.job_sheet_asks_internal(jsonb,boolean)'::regprocedure), 'ifalse', 'con los mismos permisos de antes');
select * from finish();
rollback;
