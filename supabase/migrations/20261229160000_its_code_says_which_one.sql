-- Qué pedido contesta cada línea lo dice primero su código (2026-12-29).
--
-- La cotización de un proveedor trae sus códigos, y la mayoría ya tiene su ficha. Con dos
-- cámaras casi iguales en el mismo pedido, lo que empareja Claude por el nombre vale sólo
-- si el código no lo dijo ya (20261229150000).

begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_fn regprocedure := 'public.supplier_chat_quote_internal(public.supplier_chat_reads,jsonb,boolean)'::regprocedure;
  v_source text := pg_get_functiondef(v_fn);
  v_edit record;
begin
  for v_edit in
    select * from (values
      ('             public.supplier_line_product_internal(r.tenant_id, r.supplier_id, l.code, l.description) as product_id,
             (select asked.product_id from public.supplier_asked_internal(r.tenant_id, r.supplier_id, v_message.created_at) asked
               where left(asked.product_id::text, 8) = l.asked limit 1) as answers',
       '             known.id as product_id,
             (select asked.product_id from public.supplier_asked_internal(r.tenant_id, r.supplier_id, v_message.created_at) asked
               where asked.product_id = known.id or left(asked.product_id::text, 8) = l.asked
               order by (asked.product_id = known.id) desc nulls last limit 1) as answers'),
      ('           limit 120) l) x;',
       '           limit 120) l
        cross join lateral (select public.supplier_line_product_internal(r.tenant_id, r.supplier_id, l.code, l.description) as id) known) x;')
    ) as t(old, new)
  loop
    if cardinality(string_to_array(v_source, v_edit.old)) <> 2 then
      raise exception 'Revisar %: %', v_fn, left(v_edit.old, 80);
    end if;
    v_source := replace(v_source, v_edit.old, v_edit.new);
  end loop;
  execute v_source;
end
$patch$;

commit;
