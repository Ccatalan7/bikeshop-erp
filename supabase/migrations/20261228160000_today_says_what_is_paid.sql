-- «Hoy» dice lo que se paga por lo que falta pedir, igual que «Lo que no puede
-- faltar».
--
-- Decía $494.898 neto y la lista, $564.107: la misma compra con dos cifras. Y
-- «neto» no era cierto para todo, porque a un proveedor que no cobra IVA aparte
-- (AliExpress) su costo guardado ya es lo que se paga. `payable` suma el IVA sólo
-- a quien lo cobra, con la misma función del carro y la caja
-- (`supplier_no_tax_internal`). `net` sigue para las versiones instaladas.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function public.patch_function_internal(p_function regprocedure, p_edits jsonb)
returns void language plpgsql
set search_path = pg_catalog, pg_temp as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if cardinality(string_to_array(v_source, v_edit ->> 'old')) <> 2 then
      raise exception 'Revisar %: %', p_function, left(v_edit ->> 'old', 80);
    end if;
    v_source := replace(v_source, v_edit ->> 'old', v_edit ->> 'new');
  end loop;
  execute v_source;
end
$$;

select public.patch_function_internal('public.agent_today_stock_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_object(
    'old', '''net'', (select sum(w.net) from wanted w),',
    'new', '''net'', (select sum(w.net) from wanted w),
           -- Lo que no tiene a quién pedirse no está en ningún pedido y no suma. Si a
           -- lo demás le falta un costo, no se dice un total a medias.
           ''payable'', (select case when bool_and(coalesce(w.net, 0) > 0) then round(sum(w.net *
                         case when taxed.no_tax then 1 else 1.19 end)) end
                       from (select distinct (x.buy->>''supplier_id'')::uuid as id from wanted x where x.buy->>''supplier_id'' is not null) b
                       cross join lateral (select public.supplier_no_tax_internal(p_tenant_id, b.id) as no_tax) taxed
                       join wanted w on (w.buy->>''supplier_id'')::uuid = b.id),')));

select public.patch_function_internal('public.agent_today_line_internal(text, jsonb, timestamptz, text)', jsonb_build_array(
  jsonb_build_object(
    'old', 'case when p_kind = ''stock_buy'' then public.agent_money_internal((p_data->>''net'')::numeric) || '' neto''',
    'new', 'case when p_kind = ''stock_buy'' then coalesce(public.agent_money_internal((p_data->>''payable'')::numeric) || '' con IVA'',
                                               public.agent_money_internal((p_data->>''net'')::numeric) || '' neto'')')));

drop function public.patch_function_internal(regprocedure, jsonb);

commit;
