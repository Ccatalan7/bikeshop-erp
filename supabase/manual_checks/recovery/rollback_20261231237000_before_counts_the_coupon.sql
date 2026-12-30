-- Vuelve atrás 20261231237000: «Antes», en AliExpress, vuelve a decir la línea sola, sin el cupón que se usó al pie de esa compra.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.aliexpress_variants_internal(uuid)', jsonb_build_array(
  jsonb_build_array($now$         order by invoice.date desc limit 1) line on true
      left join lateral (
        -- De qué compra es `bought_cost`: la misma que tomó la lista.
        select invoice.id as invoice_id
          from public.purchase_invoice_lines l
          join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id
         where line.on_day is null and l.tenant_id = p_tenant_id and l.product_id = parts.product_id and l.quantity > 0 and l.net_amount > 0
           and invoice.status in ('received', 'paid') and invoice.date::date = parts.product_bought_on
         order by (round(l.net_amount / l.quantity) = parts.bought_cost) desc, invoice.date desc limit 1) last on true
$now$,
  $before$         order by invoice.date desc limit 1) line on true
$before$),
  jsonb_build_array($now$        select invoice.date::date as on_day, l.unit_cost, invoice.id as invoice_id
$now$,
  $before$        select invoice.date::date as on_day, l.unit_cost
$before$),
  jsonb_build_array($now$           -- Con lo que se descontó al pie de esa misma factura.
           round(case when line.on_day is not null then line.unit_cost * parts.entered / parts.units else parts.bought_cost end
                 * coalesce(round(private.purchase_invoice_cost_factor_v1(p_tenant_id, coalesce(line.invoice_id, last.invoice_id)), 4), 1), 2) as paid_unit$now$,
  $before$           round(case when line.on_day is not null then line.unit_cost * parts.entered / parts.units else parts.bought_cost end, 2) as paid_unit$before$)));

commit;
