-- R-146. La recuperación trabaja con lo que falta.
--
-- Consultar un respaldo de hoy tardaba 15 segundos y la app corta a los 8. El motor convertía
-- cada fila guardada, con todas sus columnas, y volvía a armar la lista entera en cada llave
-- foránea; de 31.266 filas, 31.266 ya existían, y una que existe nunca se escribe.
--
-- De todas las filas se sigue mirando lo mismo: que no estén dañadas, que sus campos existan, su
-- identidad, su taller y que no se repitan. Entera se arma sólo la que falta.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261220094105_recovery_works_on_what_is_missing.sql

begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_fn constant text := 'public.workshop_restore_table_internal(uuid,uuid,text,text,text,text,jsonb,jsonb)';
  v_def text := pg_get_functiondef(v_fn::regprocedure);
  v_change record;
begin
  if position('v_existing bigint;' in v_def) > 0 then return; end if;
  for v_change in select * from (values
    ($a$  v_part record;
begin
$a$, $b$  v_part record;
  v_existing bigint;
  v_identity text;
begin
$b$),
    ($a$  execute format($sql$
    select coalesce(jsonb_agg(jsonb_build_object('o', r.ord, 's', 'candidate', 'row',
        (select jsonb_object_agg(k, t.typed -> k) from jsonb_object_keys(r.value - $2) k))
      order by r.ord), '[]'::jsonb)
      from jsonb_array_elements($1) with ordinality r(value, ord)
      cross join lateral (select to_jsonb(jsonb_populate_record(null::%s, r.value - $2)) as typed) t
  $sql$, v_rel_text) into v_items using p_rows, v_generated;
$a$, $b$  -- Of every row, only its identity: a row that exists today is never written.
  select string_agg(format('%L, (r.value->>%L)::%s', a.attname, a.attname, format_type(a.atttypid, a.atttypmod)), ', ')
    into v_identity
    from pg_attribute a
   where a.attrelid = v_rel and a.attnum > 0 and not a.attisdropped and a.attname = any(v_pk || array['tenant_id']);
  execute format($sql$
    select coalesce(jsonb_agg(jsonb_build_object('o', r.ord, 's', 'candidate', 'row', jsonb_build_object(%s))
      order by r.ord), '[]'::jsonb)
      from jsonb_array_elements($1) with ordinality r(value, ord)
  $sql$, v_identity) into v_items using p_rows;
$b$),
    ($a$        then jsonb_set(i.value, '{s}', '"existing"') else i.value end
      order by (i.value ->> 'o')::bigint), '[]'::jsonb)
      from jsonb_array_elements($1) i(value)
  $sql$, v_rel_text, v_pk_match) into v_items using v_items;
$a$, $b$        then jsonb_set(i.value, '{s}', '"existing"') else i.value end
      order by (i.value ->> 'o')::bigint), '[]'::jsonb)
      from jsonb_array_elements($1) i(value)
  $sql$, v_rel_text, v_pk_match) into v_items using v_items;
  select count(*) into v_existing from jsonb_array_elements(v_items) i(value) where i.value ->> 's' = 'existing';
  -- From here on, whole and typed, only what is missing.
  execute format($sql$
    select coalesce(jsonb_agg(jsonb_build_object('o', r.ord, 's', 'candidate', 'row',
        (select jsonb_object_agg(k, t.typed -> k) from jsonb_object_keys(r.value - $2) k))
      order by r.ord), '[]'::jsonb)
      from jsonb_array_elements($1) with ordinality r(value, ord)
      cross join lateral (select to_jsonb(jsonb_populate_record(null::%s, r.value - $2)) as typed) t
     where r.ord = any($3)
  $sql$, v_rel_text) into v_items using p_rows, v_generated,
    array(select (i.value ->> 'o')::bigint from jsonb_array_elements(v_items) i(value) where i.value ->> 's' = 'candidate');
$b$),
    ($a$    'existing', (select count(*) from jsonb_array_elements(v_items) i(value) where i.value ->> 's' = 'existing'),
$a$, $b$    'existing', v_existing,
$b$)) as change(was, becomes)
  loop
    if length(v_def) - length(replace(v_def, v_change.was, '')) <> length(v_change.was) then
      raise exception 'El motor no tiene una sola vez el texto esperado: %', left(v_change.was, 120);
    end if;
    v_def := replace(v_def, v_change.was, v_change.becomes);
  end loop;
  execute v_def;
end;
$patch$;

commit;
