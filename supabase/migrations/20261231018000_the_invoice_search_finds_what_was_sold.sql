-- Buscar una venta por lo que se vendió. La lista buscaba por folio, cliente y RUT: de una venta de mostrador sólo se recuerda el
-- producto o la bici, y no había cómo llegar a ella.
--
-- Con `detail` (la lista nueva) se busca además en los productos, la referencia (el pedido web), el trabajo y su bici, y cada fila
-- trae en `found` el producto que calzó, para mostrar eso y no lo primero que se vendió. Sin `detail` contesta lo mismo que antes, y sin texto no se lee nada de más.
--
-- Contrato: docs/architecture/canonical-ui-surfaces.md «Lista de facturas por día».
-- Prueba: supabase/tests/the_invoice_search_finds_what_was_sold.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231018000_the_invoice_search_finds_what_was_sold.sql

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

select pg_temp.patch_function('public.sales_invoice_page_v1(jsonb)', jsonb_build_array(
  jsonb_build_array($a$  shown_ids uuid[];
$a$,
$b$  shown_ids uuid[];
  searches boolean;
$b$),
  jsonb_build_array($a$  patterns := array(select jsonb_array_elements_text(p_query->'patterns'));

$a$,
$b$  patterns := array(select jsonb_array_elements_text(p_query->'patterns'));
  searches := detailed and cardinality(patterns)>0;

$b$),
  jsonb_build_array($a$  with base as materialized (
$a$,
$b$  with rides as materialized (
    -- El trabajo y la bici de cada factura, sólo si se está buscando.
    select work.invoice_id,string_agg(concat_ws(' ',work.job_number,bike.brand,bike.model),E'\n') as words
      from public.mechanic_jobs work
      left join public.bikes bike on bike.id=work.bike_id and bike.tenant_id=shop
     where searches and work.tenant_id=shop and work.invoice_id is not null and work.deleted_at is null
     group by work.invoice_id
  ), base as materialized (
$b$),
  jsonb_build_array($a$           case when scope='link' then i.job_number end as job_number
    from public.sales_invoices i where i.tenant_id=shop
$a$,
$b$           case when scope='link' then i.job_number end as job_number,
           case when searches then concat_ws(E'\n',i.reference,rides.words,
             (select string_agg(item->>'product_name',E'\n')
                from jsonb_array_elements(case when jsonb_typeof(i.items)='array' then i.items else '[]' end) item)) end as sold
    from public.sales_invoices i left join rides on rides.invoice_id=i.id where i.tenant_id=shop
$b$),
  jsonb_build_array($a$        else concat_ws(E'\n',invoice_number,customer_name,customer_rut) end) ~ all(patterns))
$a$,
$b$        else concat_ws(E'\n',invoice_number,customer_name,customer_rut,sold) end) ~ all(patterns))
$b$),
  jsonb_build_array($a$               'what',sold.what,'lines',coalesce(sold.lines,0),'paid_with',paid.methods)) order by line.n)
$a$,
$b$               'what',sold.what,'found',sold.found,'lines',coalesce(sold.lines,0),'paid_with',paid.methods)) order by line.n)
$b$),
  jsonb_build_array($a$                 case when jsonb_typeof(i.items)='array' then jsonb_array_length(i.items) else 0 end as lines
$a$,
$b$                 case when jsonb_typeof(i.items)='array' then jsonb_array_length(i.items) else 0 end as lines,
                 -- La línea que calza con más de lo buscado.
                 case when searches then (
                   select btrim(item.value->>'product_name')
                     from jsonb_array_elements(case when jsonb_typeof(i.items)='array' then i.items else '[]' end) with ordinality item(value,n)
                     cross join lateral (select count(*) as n from unnest(patterns) pattern
                                          where public.search_text_fold(coalesce(item.value->>'product_name','')) ~ pattern) hit
                    where hit.n>0
                    order by hit.n desc,item.n
                    limit 1) end as found
$b$)));

commit;
