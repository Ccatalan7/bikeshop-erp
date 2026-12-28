-- La publicación que se elige ocupa el lugar de la de siempre.
--
-- Quien ya había fijado una cantidad en el carro y después encontraba la misma cosa
-- en otra publicación quedaba con las dos: la suya y la de siempre. Se pedía el doble y
-- sólo se notaba leyendo línea por línea. Ahora la que calza deja en cero a la otra, y
-- si se saca vuelve a valer lo calculado. La que no calza, o la que no se sabe cuántas
-- trae, no reemplaza nada: quedan las dos a la vista, como antes.
--
-- Lo que alguien saca de un carro vuelve a proponerse a las tres semanas: era para ese
-- pedido. Antes un cero duraba para siempre.
--
-- Además el carro y la lista dicen cuántas trae cada caja también en lo que alguien ya
-- eligió (20261229080000).

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

do $patch$
declare
  v_edit record;
  v_source text;
begin
  for v_edit in
    select * from (values
      (1, 'public.stock_cart_save_v1(jsonb,integer)',
       '  select r.data into strict current_line from public.stock_cart_rows_internal(t) r where r.id=saved;',
       '  if kind_in=''listing'' and n is not null then
    if qty>0 and listing_in->>''verdict''=''match'' and coalesce((listing_in->>''pack_size'')::integer,0)>0 then
      update public.stock_cart_lines c set quantity=0, revision=c.revision+1, actor_id=auth.uid(), updated_at=clock_timestamp()
       where c.id in (select o.id from public.stock_cart_open_internal(t) o
                       where o.kind=''need'' and o.need_key=n and o.supplier_id=supplier and o.quantity>0 and o.ask_id is null);
    elsif qty=0 then
      update public.stock_cart_lines c set superseded=true
       where c.id in (select o.id from public.stock_cart_open_internal(t) o
                       where o.kind=''need'' and o.need_key=n and o.supplier_id=supplier and o.quantity=0);
    end if;
  end if;
  select r.data into strict current_line from public.stock_cart_rows_internal(t) r where r.id=saved;'),
      (2, 'public.stock_cart_rows_internal(uuid)',
       '''bought_on'',case when m.supplier_id=c.supplier_id then m.bought_on end,',
       '''bought_on'',case when m.supplier_id=c.supplier_id then m.bought_on end,
      ''contents'',(select nullif(public.stock_need_contents_internal(p.name,coalesce(case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost)),1)
                    from public.stock_needs eye where eye.tenant_id=c.tenant_id and eye.need_key=c.need_key and eye.by_eye),'),
      (3, 'public.stock_needs_v1()',
       '''bought_on'', member.bought_on,
                          ''supplier'', supplier.name',
       '''bought_on'', member.bought_on,
                          ''contents'', case when n.by_eye then nullif(public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)), 1) end,
                          ''supplier'', supplier.name'),
      (4, 'public.stock_cart_open_internal(uuid)',
       'and not c.superseded and c.paid_order_ref is null',
       'and not c.superseded and c.paid_order_ref is null
     and not (c.quantity=0 and c.updated_at < clock_timestamp() - interval ''21 days'')')
    ) as t(turn, fn, old, new)
     order by turn
  loop
    v_source := pg_get_functiondef(v_edit.fn::regprocedure);
    if cardinality(string_to_array(v_source, v_edit.old)) <> 2 then
      raise exception 'Revisar %: %', v_edit.fn, left(v_edit.old, 60);
    end if;
    execute replace(v_source, v_edit.old, v_edit.new);
  end loop;
end
$patch$;

commit;
