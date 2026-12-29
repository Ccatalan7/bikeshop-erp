-- Vuelta atrás de 20261230190000. El gateway tiene que volver antes a la cabecera «1».
begin;
do $$
declare d text := pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure); n text;
begin
  n := replace(d, $x$if v_headers is not null and coalesce(v_headers ->> 'x-vinabike-stock-calendar', '') not in ('1', '2') then$x$,
                  $x$if v_headers is not null and v_headers ->> 'x-vinabike-stock-calendar' is distinct from '1' then$x$);
  n := replace(n, $x$  ) into v_calendar;
  -- El gateway que ya los entiende los pide con «2».
  if v_headers is null or v_headers ->> 'x-vinabike-stock-calendar' = '2' then
    v_calendar := v_calendar || public.assistant_supplier_carts_internal(v_tenant);
  end if;
  return$x$, $x$  ) into v_calendar;
  return$x$);
  if position('assistant_supplier_carts_internal' in n) > 0 or position('not in (''1'', ''2'')' in n) > 0 then raise exception 'no calza'; end if;
  execute n;
end $$;
drop function public.assistant_supplier_carts_internal(uuid);
commit;
