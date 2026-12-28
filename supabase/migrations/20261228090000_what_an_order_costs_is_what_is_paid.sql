-- Lo que se paga por un pedido, según cómo cobra cada proveedor.
--
-- El carro sumaba 19 % al costo de la última compra: casi todos los
-- proveedores facturan con IVA y el costo se guarda neto. Pero una compra
-- registrada sin IVA, como las de AliExpress desde la primera, guarda como
-- costo todo lo que se pagó, y sumarle otro 19 % decía $115.191 donde se pagan
-- $96.799. La última compra recibida de cada proveedor dice cuál de los dos
-- casos es; lo leen el carro, el panel, el presupuesto y el asistente.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.stock_cart_suppliers_internal(p_tenant uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog,public,pg_temp as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id',s.id,'name',s.name,
      'ali',public.stock_cart_ali_internal(s.website,s.name),
      -- Sólo si es así: el costo ya trae todo lo que se pagó.
      'no_tax',nullif(last.tax_treatment = 'no_tax',false))) order by s.name,s.id),'[]'::jsonb)
    from public.suppliers s
    left join lateral (
      select i.tax_treatment from public.purchase_invoices i
       where i.tenant_id=p_tenant and i.supplier_id=s.id and i.status in ('received','paid')
       order by i.date desc,i.created_at desc,i.id limit 1) last on true
   where s.tenant_id=p_tenant and s.is_active
$$;

-- El asistente recibe `orderNet` como costo neto. De esos proveedores dice,
-- en la misma fila, que no hay IVA que sumarle.
do $assistant$
declare
  source text := pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure);
  anchor text := '             -- Lo que decide si calza. Sin esto buscaba la medida en internet o la suponía.';
begin
  if source like '%no lleva IVA aparte%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar lo que lee el asistente de la lista de compras';
  end if;
  execute replace(source, anchor,
$insert$             case when r.units > 0 and r.buy->>'supplier_id' in (
               select offer->>'id' from jsonb_array_elements(public.stock_cart_suppliers_internal(v_tenant)) offer
                where (offer->>'no_tax')::boolean)
                  then 'Ese costo es lo que se paga: no lleva IVA aparte' end,
$insert$ || anchor);
end
$assistant$;

-- El aviso de que vence la autorización abre el carro, donde está el botón.
do $notice$
declare
  source text := pg_get_functiondef('public.tell_aliexpress_connection_end_internal(uuid)'::regprocedure);
  anchor text := '''/purchases/needs''';
begin
  if source like '%/purchases/cart/%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar el aviso de vencimiento de AliExpress';
  end if;
  execute replace(source, anchor,
$insert$coalesce((select '/purchases/cart/' || (offer ->> 'id')
                  from jsonb_array_elements(public.stock_cart_suppliers_internal(p_tenant_id)) offer
                 where (offer ->> 'ali')::boolean limit 1), '/purchases/needs')$insert$);
end
$notice$;

commit;
