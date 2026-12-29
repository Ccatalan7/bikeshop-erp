-- Vuelta atrás: la temporada vuelve a acotarse antes de mirar si hay dato.
begin;
do $back$
begin
  execute replace(pg_get_functiondef('public.purchase_month_internal(uuid, timestamptz)'::regprocedure),
    'least(greatest(coalesce((v_season->>to_char(span.month - interval ''1 year'', ''YYYY-MM-DD''))::numeric / nullif(v_base, 0), 1), 0.6), 1.15) as amount',
    'coalesce(least(greatest((v_season->>to_char(span.month - interval ''1 year'', ''YYYY-MM-DD''))::numeric / nullif(v_base, 0), 0.6), 1.15), 1) as amount');
end
$back$;
commit;
