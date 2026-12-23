-- De una pieza que se nombra dos veces vale la frase que pide, no la que cuenta (2026-12-22, R-183).
--
-- «Llega sin freno atrás. Mantención de frenos» pide una mantención, y así quedaba; pero la frase guardada
-- era la primera, y con ella nadie sabe qué servicio es: «Lo que pidió» mostraba el freno sin precio.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  source text := pg_get_functiondef('public.job_request_asks_internal(text)'::regprocedure);
  anchor constant text := $a$          v_kinds[v_at] := v_part_kind;
$a$;
begin
  if strpos(source, 'v_saids[v_at] := v_piece;') > 0 then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la definición actual de job_request_asks_internal';
  end if;
  execute replace(source, anchor, anchor || $b$          v_saids[v_at] := v_piece;
$b$);
end
$patch$;
commit;
