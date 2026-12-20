-- La ficha manda sobre el código del nombre de una pastilla (2026-12-20).
--
-- DUST y ZTTO numeran a su manera: la DS-02S es la forma antigua de Shimano y la
-- MS-02D es la de Avid Elixir. La regla leía sólo «02», así que dos pastillas
-- distintas podían quedar como una misma necesidad, y la misma forma comprada a dos
-- marcas quedaba en dos. Ahora decide la forma escrita en la ficha. Sin ella, el
-- código vale sólo dentro de su marca. B01 y BB5 conservan su clave de siempre.
begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_def text := pg_get_functiondef('public.stock_need_internal(text, text, jsonb)'::regprocedure);
  v_was constant text := $a$    elsif n ~ '(ds|ms)-?0?1\s?[sb]?\M|b0?1s' then label := 'Pastillas de disco B01'; need_key := 'pastillas:b01';
    elsif n ~ '(ds|ms)-?\d{2}' then
      m := regexp_match(n, '(?:ds|ms)-?(\d{2})');
      label := 'Pastillas de disco DS' || m[1]; need_key := 'pastillas:ds' || m[1];
    elsif n ~ 'zoom|db-?280' then label := 'Pastillas de disco Zoom'; need_key := 'pastillas:zoom';
    elsif n ~ 'bb5' then label := 'Pastillas de disco BB5'; need_key := 'pastillas:bb5';
    elsif btrim(regexp_replace(coalesce(f->>'pad_shape_code', ''), '\s*\(.*$', '')) <> '' then$a$;
  v_tail constant text := $a$      need_key := 'pastillas:' || btrim(regexp_replace(public.stock_need_fold_internal(v_kind), '[^a-z0-9]+', '-', 'g'), '-');
    else return; end if;$a$;
  v_becomes constant text := $b$    elsif n ~ '(ds|ms|mj)-?0?1\s?[sb]?\M|b0?1s' or coalesce(f->>'pad_shape_code', '') ~* '^\s*b0?1s?\M' then
      label := 'Pastillas de disco B01'; need_key := 'pastillas:b01';
    elsif n ~ 'bb5' or coalesce(f->>'pad_shape_code', '') ~* '^\s*avid bb5\M' then
      label := 'Pastillas de disco BB5'; need_key := 'pastillas:bb5';
    elsif btrim(regexp_replace(coalesce(f->>'pad_shape_code', ''), '\s*\(.*$', '')) <> '' then$b$;
  v_new_tail constant text := $b$      need_key := 'pastillas:' || btrim(regexp_replace(public.stock_need_fold_internal(v_kind), '[^a-z0-9]+', '-', 'g'), '-');
    elsif n ~ 'zoom|db-?280' then label := 'Pastillas de disco Zoom'; need_key := 'pastillas:zoom';
    elsif n ~ '\mds-?\d{2}' then
      m := regexp_match(n, '\mds-?(\d{2})');
      label := 'Pastillas de disco DS' || m[1]; need_key := 'pastillas:ds' || m[1];
    elsif n ~ '\mm[sj]-?\d{2}[a-z]?' then
      m := regexp_match(n, '\mm[sj]-?(\d{2}[a-z]?)');
      label := 'Pastillas de disco MS-' || upper(m[1]); need_key := 'pastillas:ms' || m[1];
    else return; end if;$b$;
begin
  -- Aplicada de nuevo, no hay nada que cambiar.
  if position(v_new_tail in v_def) > 0 then return; end if;
  if position(v_was in v_def) = 0 or position(v_tail in v_def) = 0 then
    raise exception 'stock_need_internal no tiene el texto esperado';
  end if;
  execute replace(replace(v_def, v_was, v_becomes), v_tail, v_new_tail);
end;
$patch$;

commit;
