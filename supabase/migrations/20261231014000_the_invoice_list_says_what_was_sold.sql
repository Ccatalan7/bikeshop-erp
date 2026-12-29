-- La lista de facturas dice qué se vendió. Hoy trae folio, cliente, monto y saldo: para saber de qué fue hay que abrir cada una,
-- y casi todas se abren sólo para mirar, cuando ya están pagadas.
--
-- Con `detail` en la consulta, cada fila trae además de qué trabajo es y su bici, o lo primero que se vendió y cuántas cosas más,
-- y con qué se pagó; y la respuesta, el total de cada día a la vista, cuántas deben y cuántas hay en cada estado. `owing` deja
-- sólo las que deben. Sin esas dos llaves contesta lo mismo que antes: las versiones instaladas no lo notan.
--
-- Es una lectura con los permisos de quien pregunta (la seguridad de cada tabla sigue mandando). Ninguna regla de plata cambia: qué
-- debe una factura lo dice `balance`, como siempre.
--
-- Contrato: docs/architecture/canonical-ui-surfaces.md «Factura de venta».
-- Prueba: supabase/tests/the_invoice_list_says_what_was_sold.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231014000_the_invoice_list_says_what_was_sold.sql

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
  jsonb_build_array($a$  patterns text[];
  answer jsonb;
$a$,
$b$  patterns text[];
  answer jsonb;
  -- La lista que dice qué se vendió (20261231014000).
  detailed boolean := scope='list' and coalesce((p_query->>'detail')::boolean,false);
  owing boolean := scope='list' and coalesce((p_query->>'owing')::boolean,false);
  shown_ids uuid[];
  zone text := case when detailed then coalesce((select nullif(btrim(t.timezone),'') from public.tenants t where t.id=shop),'America/Santiago') end;
$b$),
  jsonb_build_array($a$public.invoice_list_status_v1(i.status) as status,i.total,i.balance,
$a$,
$b$public.invoice_list_status_v1(i.status) as status,i.total,i.balance,
           case when detailed then greatest(i.total-coalesce(i.credited_amount,0),0) end as charged,
$b$),
  jsonb_build_array($a$        else concat_ws(E'\n',invoice_number,customer_name,customer_rut) end) ~ all(patterns))
$a$,
$b$        else concat_ws(E'\n',invoice_number,customer_name,customer_rut) end) ~ all(patterns))
      and (not owing or (b.balance>0 and b.status in ('confirmed','overdue','paid')))
$b$),
  jsonb_build_array($a$      count(*) filter(where collectible and due_date<instant) as overdue_count,
$a$,
$b$      count(*) filter(where collectible and due_date<instant) as overdue_count,
      count(*) filter(where collectible) as receivable_count,
$b$),
  jsonb_build_array($a$      from ranked r where r.pos>(s.page-1)*page_size and r.pos<=s.page*page_size
    ),'[]'::jsonb))
    into answer from stats s;
$a$,
$b$      from ranked r where r.pos>(s.page-1)*page_size and r.pos<=s.page*page_size
    ),'[]'::jsonb))
    || case when detailed then jsonb_build_object('receivable_count',s.receivable_count,
      -- Todas las del taller, no sólo las de esta búsqueda: es para saber que existen.
      'states',(select jsonb_object_agg(k.status,k.n) from (select b.status,count(*) as n from base b group by b.status) k),
      -- El día entero, aunque siga en la página siguiente.
      'days',case when sorting='date' then (
        select jsonb_object_agg(d.day,jsonb_build_object('n',d.n,'total',d.total))
          from (select (f.date at time zone zone)::date as day,count(*) filter(where f.status in ('confirmed','overdue','paid')) as n,
                       coalesce(sum(f.charged) filter(where f.status in ('confirmed','overdue','paid')),0) as total
                  from filtered f
                 where (f.date at time zone zone)::date=any(array(
                   select distinct (r.date at time zone zone)::date from ranked r where r.pos>(s.page-1)*page_size and r.pos<=s.page*page_size))
                 group by 1) d) end) else '{}'::jsonb end
    into answer from stats s;
  if detailed then
    -- De qué fue cada una. Se pregunta sólo por las que se muestran, todas de una vez y con los permisos de quien mira.
    shown_ids := array(select (r->>'id')::uuid from jsonb_array_elements(answer->'rows') r);
    answer := answer || jsonb_build_object('rows',coalesce((
      select jsonb_agg(line.value||jsonb_strip_nulls(jsonb_build_object(
               'job_id',job.id,'job_number',job.job_number,'bike',job.bike,
               'what',sold.what,'lines',coalesce(sold.lines,0),'paid_with',paid.methods)) order by line.n)
        from jsonb_array_elements(answer->'rows') with ordinality line(value,n)
        left join (
          select i.id,nullif(btrim(coalesce(i.items->0->>'product_name','')),'') as what,
                 case when jsonb_typeof(i.items)='array' then jsonb_array_length(i.items) else 0 end as lines
            from public.sales_invoices i
           where i.tenant_id=shop and i.id=any(shown_ids)) sold on sold.id=(line.value->>'id')::uuid
        left join (
          select distinct on (work.invoice_id) work.invoice_id,work.id,work.job_number,
                 nullif(btrim(concat_ws(' ',bike.brand,bike.model)),'') as bike
            from public.mechanic_jobs work
            left join public.bikes bike on bike.id=work.bike_id and bike.tenant_id=shop
           where work.tenant_id=shop and work.invoice_id=any(shown_ids) and work.deleted_at is null
           order by work.invoice_id,work.created_at) job on job.invoice_id=(line.value->>'id')::uuid
        left join (
          select used.invoice_id,jsonb_agg(used.name order by used.since,used.name) as methods
            from (select payment.invoice_id,method.name,min(payment.date) as since
                    from public.sales_payments payment
                    join public.payment_methods method on method.id=payment.payment_method_id and method.tenant_id=shop
                   where payment.tenant_id=shop and payment.invoice_id=any(shown_ids) and payment.deleted_at is null
                   group by payment.invoice_id,method.name) used
           group by used.invoice_id) paid on paid.invoice_id=(line.value->>'id')::uuid
      ),'[]'::jsonb));
  end if;
$b$)));

commit;
