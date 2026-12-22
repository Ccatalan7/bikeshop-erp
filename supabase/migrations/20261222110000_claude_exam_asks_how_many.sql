-- El examen del asistente pregunta también cuántos se compraron.
--
-- El 2026-12-22 los dos modelos nombraron bien al proveedor de un producto, y
-- uno dijo 7 pares donde eran 3: había sumado otro parecido de la misma
-- factura. La prueba le dio por buena la respuesta, porque sólo miraba el
-- nombre. Una respuesta a medias correcta es la que más cuesta notar después.
--
-- Recuperación: los cuerpos anteriores están en 20261222070000.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $asks$
declare
  v_body text := pg_get_functiondef('public.claude_exam_assistant_cases_internal(uuid,text,timestamptz)'::regprocedure);
  v_before constant text := $old$ || ' la ultima vez?',$old$;
begin
  if array_length(string_to_array(v_body, v_before), 1) is distinct from 2 then
    raise exception 'Cambió claude_exam_assistant_cases_internal. Revisar antes de continuar.';
  end if;
  execute replace(v_body, v_before, $new$ || ' la ultima vez y cuantos fueron?',$new$);
end;
$asks$;

do $truth$
declare
  v_body text := pg_get_functiondef('public.claude_exam_truth_internal(uuid,text,jsonb,timestamptz)'::regprocedure);
  v_before constant text := $old$    when 'proveedor' then
      select array_remove(array[supplier.name, supplier.trade_name, supplier.legal_name] || coalesce(supplier.aliases, '{}'), null) into v_words
        from public.purchase_invoice_lines line
        join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
        join public.suppliers supplier on supplier.id = invoice.supplier_id and supplier.tenant_id = p_tenant_id
       where line.tenant_id = p_tenant_id and line.product_id = (p_args ->> 'product_id')::uuid
         and invoice.status not in ('draft', 'cancelled')
       order by invoice.date desc, invoice.id limit 1;
      return jsonb_build_object('any_text', to_jsonb(coalesce(v_words, '{}')));$old$;
begin
  if array_length(string_to_array(v_body, v_before), 1) is distinct from 2 then
    raise exception 'Cambió claude_exam_truth_internal. Revisar antes de continuar.';
  end if;
  execute replace(v_body, v_before, $new$    when 'proveedor' then
      -- A quién, y cuántos de ése: otro parecido en la misma factura no cuenta.
      select array_remove(array[supplier.name, supplier.trade_name, supplier.legal_name] || coalesce(supplier.aliases, '{}'), null), array[last.units]
        into v_words, v_numbers
        from (select invoice.supplier_id, sum(line.quantity) as units
                from public.purchase_invoice_lines line
                join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
               where line.tenant_id = p_tenant_id and line.product_id = (p_args ->> 'product_id')::uuid
                 and invoice.supplier_id is not null and invoice.status not in ('draft', 'cancelled')
               group by invoice.id, invoice.supplier_id, invoice.date
               order by invoice.date desc, invoice.id limit 1) last
        join public.suppliers supplier on supplier.id = last.supplier_id and supplier.tenant_id = p_tenant_id;
      return jsonb_build_object('lead', true, 'any_text', to_jsonb(coalesce(v_words, '{}')), 'any_number', to_jsonb(coalesce(v_numbers, '{}')));$new$);
end;
$truth$;

commit;
