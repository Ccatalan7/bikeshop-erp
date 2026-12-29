-- Un mes sin su par del año pasado se espera a su ritmo (R-290, 2026-12-29).
-- El presupuesto de compra acota la temporada entre 0,6 y 1,15 y dejaba el «1» de
-- «no hay con qué comparar» por fuera. `greatest` y `least` saltan los nulos: sin
-- dato quedaba el piso, y el mes salía al 60 %. El 1 va adentro, antes de acotar.
-- Con un año de ventas guardado no cambia nada: hoy da lo mismo antes y después.
begin;

do $patch$
declare
  v_old text := pg_get_functiondef('public.purchase_month_internal(uuid, timestamptz)'::regprocedure);
  v_new text;
begin
  v_new := replace(v_old,
    'coalesce(least(greatest((v_season->>to_char(span.month - interval ''1 year'', ''YYYY-MM-DD''))::numeric / nullif(v_base, 0), 0.6), 1.15), 1) as amount',
    'least(greatest(coalesce((v_season->>to_char(span.month - interval ''1 year'', ''YYYY-MM-DD''))::numeric / nullif(v_base, 0), 1), 0.6), 1.15) as amount');
  if v_new = v_old then
    raise exception 'purchase_month_internal ya no trae la cuenta que se corrige';
  end if;
  execute v_new;
end
$patch$;

commit;
