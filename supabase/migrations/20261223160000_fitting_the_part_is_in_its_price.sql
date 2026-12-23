-- Ponerlo va dentro del precio del repuesto, también en el Diagnóstico rápido (2026-12-22, R-180).
--
-- El taller no cobra la puesta en una línea aparte: la suma al repuesto. En 200 días, unas pastillas
-- sin un servicio de frenos se cobraron $4.000 sobre el catálogo en 12 de 15 casos, y a precio de
-- catálogo en 26 de 34 cuando el freno además se reguló; un piñón, 25 de 34 (lo del medio, $4.000);
-- un neumático, $2.000; un disco, $5.000. Eso vivía en la cabeza de quien cotiza, y el Diagnóstico
-- rápido proponía el precio pelado: aceptarlo tal cual era no cobrar la puesta.
--
-- El monto es uno por repuesto, en `company_settings` (`install_price:<pregunta>`), y sin monto no se
-- suma nada. La cadena no lleva: su precio de catálogo ya es puesta. Un producto que se vende en el
-- mesón o en la tienda sigue costando lo que dice el catálogo.
begin;
set local lock_timeout = '5s';

create function public.install_price_internal(p_tenant_id uuid, p_key text)
returns numeric language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select value::numeric from public.company_settings
   where tenant_id = p_tenant_id and key = 'install_price:' || p_key and value ~ '^[1-9]\d{2,5}$'
$$;

-- El precio del repuesto queda aparte del que se cobra: el segundo depende de qué más se haga.
create or replace function public.quick_review_with_parts_internal(p_tenant uuid, p_items jsonb, p_chosen jsonb)
returns jsonb language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select coalesce(jsonb_agg(case when p.id is null then item else item || jsonb_strip_nulls(jsonb_build_object(
           'product_id', p.id, 'product_name', btrim(regexp_replace(p.name, '\s+', ' ', 'g')), 'sku', p.sku, 'unit_price', p.price, 'part_price', p.price,
           'stock', greatest(coalesce(p.inventory_qty, 0), 0), 'needs_quote', false, 'picked', p_chosen#>array[item->>'slot', 'picked'])) end order by n), '[]')
    from jsonb_array_elements(p_items) with ordinality x(item, n)
    left join public.products p on p.tenant_id = p_tenant and p.is_active and p.price > 0 and not coalesce(p.is_service, false)
     and jsonb_typeof(item->'required_part') = 'object' and p.id = (p_chosen#>>array[item->>'slot', 'product_id'])::uuid
$$;

drop function public.quote_kind_applied_internal(jsonb, text, text[], jsonb);
create function public.quote_kind_applied_internal(p_items jsonb, p_kind text, p_added text[], p_chosen jsonb, p_removed text[] default '{}')
returns jsonb language sql immutable set search_path to 'pg_catalog', 'pg_temp' as $$
  with applied as (
    select n, case when item->>'source' <> 'sheet' then item else
             (item - 'out' - 'installed') || coalesce((
               select jsonb_build_object('service_product_id', w->'id', 'service_name', w->'name', 'sku', w->'sku', 'unit_price', w->'price', 'needs_quote', false)
                 from jsonb_array_elements(item->'works') w
                order by (w->>'id' = p_chosen#>>array[item->>'slot', 'service_id']) is true desc, w->'kinds' ? p_kind desc, (w->>'price')::numeric
                limit 1), '{}')
             || case when item->'kinds' ? p_kind or item->>'slot' = any (p_added) then '{}' else '{"out": true}' end::jsonb end as item
      from jsonb_array_elements(p_items) with ordinality x(item, n)
  )
  select coalesce(jsonb_agg(applied.item || coalesce(fitted.price, '{}') order by applied.n), '[]')
    from applied left join lateral (
      select jsonb_strip_nulls(jsonb_build_object('unit_price', (applied.item->>'part_price')::numeric + due.amount,
               'estimate', (applied.item->>'guess')::numeric + due.amount, 'installed', nullif(due.amount, 0))) as price
        from (select case when applied.item->>'key' = 'pads:brakes' and exists (
                 -- Regular ese freno ya es ponerle las pastillas, si se hacen juntos.
                 select from applied other
                  where other.item->>'source' = 'sheet' and (other.item->>'service')::boolean and other.item->>'unit_price' is not null
                    and other.item->>'part' = applied.item->>'part' and other.item->>'side' = applied.item->>'side'
                    and other.item ? 'out' = applied.item ? 'out' and not (other.item->>'slot' = any (p_removed)))
               then 0 else coalesce((applied.item->>'install')::numeric, 0) end as amount) due
       where applied.item->>'source' = 'sheet' and not (applied.item->>'service')::boolean) fitted on true
$$;

create or replace function public.quote_kinds_internal(p_items jsonb, p_covered text[], p_removed text[], p_added text[], p_chosen jsonb)
returns jsonb language sql immutable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  with priced as (
    select kinds.kind, kinds.i, item->>'slot' as slot, item, item ? 'out' as waits, coalesce((item->>'unit_price')::numeric, (item->>'estimate')::numeric) as price,
           not coalesce(item ? 'unit_price' and item->'unit_price' <> 'null'::jsonb, false) as guessed
      from unnest(array['essential', 'recommended', 'complete']) with ordinality kinds(kind, i)
      cross join lateral jsonb_array_elements(public.quote_kind_applied_internal(p_items, kinds.kind, p_added, p_chosen, p_removed)) item
     where item->>'source' = 'sheet' and not (item->>'slot' = any (p_covered || p_removed))
  ), summed as (
    select kind, i, count(*) filter (where not waits) as many, coalesce(sum(price) filter (where not waits), 0) as total,
           -- Todas, también las que esperan: cambiar de uno a otro no pregunta de nuevo.
           jsonb_object_agg(slot, jsonb_strip_nulls(jsonb_build_object('service_product_id', item->'service_product_id', 'service_name', item->'service_name',
             'unit_price', item->'unit_price', 'estimate', item->'estimate', 'installed', item->'installed', 'out', item->'out'))) as lines,
           coalesce(bool_or(guessed and price is not null) filter (where not waits), false) as about, count(*) filter (where price is null and not waits) as open
      from priced group by kind, i
  ), next as (
    select summed.*, lead(total) over (order by i) as above, lead(many) over (order by i) as more from summed
  )
  select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'total', total, 'about', about, 'open', open, 'lines', lines) order by i), '[]')
    from next where many > 0 and (total, many) is distinct from (above, more)
$$;

-- Un servicio de ese freno que ya está en el trabajo, o una mantención completa, también las pone.
create function public.brake_serviced_internal(p_tenant uuid, p_job_id uuid, p_job_bike_id uuid, p_side text, p_except uuid[])
returns boolean language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select exists (
    select from public.mechanic_job_items i
     cross join lateral public.job_line_kind_internal(p_tenant, coalesce(i.service_product_id, i.product_id), i.item_type, i.system_key, i.product_name) kind
     where i.tenant_id = p_tenant and i.job_id = p_job_id and (i.job_bike_id is null or i.job_bike_id = p_job_bike_id) and not (i.id = any (p_except))
       and kind.is_service and (kind.whole or kind.part = 'brakes' and coalesce(i.location_key, 'none') in ('none', p_side)))
$$;

do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.quote_plan_internal(uuid,jsonb,jsonb,jsonb,text,integer,boolean)', $a$           'works', services.list)) end$a$,
     $b$           'install', case when not (judged.item->>'service')::boolean then public.install_price_internal(p_tenant, judged.item->>'key') end,
           'works', services.list)) end$b$),
    ('public.quick_review_quote_internal(uuid,uuid,boolean,text[],text[],jsonb,text)',
     $a$    proposal := proposal || jsonb_build_object('items',public.quote_kind_applied_internal(proposal->'items',shown_kind,added,chosen));$a$,
     $b$    -- Lo que ya está en el trabajo sin haberlo puesto la revisión, o cambiado después por alguien.
    proposal := proposal || jsonb_build_object('items',(select coalesce(jsonb_agg(case when item->>'key' = 'pads:brakes' and item ? 'install'
        and public.brake_serviced_internal(p_tenant,job.id,bike.id,item->>'side',array(select i.id from jsonb_each(link.managed) m
              join public.mechanic_job_items i on i.id = (m.value->>'id')::uuid and i.tenant_id = p_tenant and public.quick_review_line_internal(i) = m.value))
        then item - 'install' else item end order by n),'[]') from jsonb_array_elements(proposal->'items') with ordinality x(item, n)));
    proposal := proposal || jsonb_build_object('items',public.quote_kind_applied_internal(proposal->'items',shown_kind,added,chosen,
      array(select k from unnest(coalesce(link.removed,'{}') || coalesce(p_remove,'{}')) k where not (k = any (coalesce(p_restore,'{}'))))));$b$),
    ('public.quick_review_quote_internal(uuid,uuid,boolean,text[],text[],jsonb,text)',
     $a$jsonb_strip_nulls(jsonb_build_object('picked',entry.value->'picked'));$a$,
     $b$jsonb_strip_nulls(jsonb_build_object('picked',entry.value->'picked','installed',entry.value->'installed'));$b$),
    ('public.quick_review_to_quote_v1(uuid,text[],text[],boolean,jsonb,text)', $a$jsonb_strip_nulls(jsonb_build_object('estimate', guess.price))$a$,
     $b$jsonb_strip_nulls(jsonb_build_object('guess', guess.price))$b$),
    ('public.quick_review_to_quote_v1(uuid,text[],text[],boolean,jsonb,text)', $a$         order by o.place limit 1) guess on true));
$a$, $b$         order by o.place limit 1) guess on true));
  proposal := proposal || jsonb_build_object('items', public.quote_kind_applied_internal(proposal->'items', proposal->>'kind',
    array(select jsonb_array_elements_text(proposal->'added')), proposal->'chosen', array(select jsonb_array_elements_text(proposal->'removed'))));
$b$),
    ('public.job_quote_works_internal(uuid,uuid,boolean)', $a$    left join lateral (select o.price from public.job_part_options_internal($a$,
     $b$    left join lateral (select o.price + case when item->>'key' = 'pads:brakes' and (public.brake_serviced_internal(p_tenant, p_job_id, planned.id, item->>'side', '{}')
                                  or exists (select from found f where f.job_bike_id = planned.id and f.part = 'brakes' and f.side = item->>'side' and (f.item->>'service')::boolean and f.item ? 'works'))
                                then 0 else coalesce((item->>'install')::numeric, 0) end as price from public.job_part_options_internal($b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %: %', change.fn, left(change.anchor, 70);
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;

-- A la vista y para cambiarlos: cuánto se suma y cuánto se ha estado cobrando.
create function public.install_prices_v1()
returns table (key text, part text, amount numeric, usual numeric, times integer, usual_times integer, unless_serviced boolean, decides boolean)
language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  with tenant as (
    select public.user_tenant_id() as id where public.messaging_is_staff_in_tenant(public.user_tenant_id())
  ), parts(ord, key, part, path, unless_serviced) as (values
    (1, 'pads:brakes', 'Pastillas o patines', '/ frenos / (pastillas|v-brake / gomas)', true),
    (2, 'rotor:brakes', 'Disco de freno', '/ frenos / rotor', false),
    (3, 'sprockets:sprockets', 'Piñón o cassette', '/ transmision / pinones(?! / espaciadores)', false),
    (4, 'chainrings:chainrings', 'Volante', '/ transmision / volantes', false),
    (5, 'derailleur:shifting', 'Cambio trasero', '/ desviadores / desviador trasero', false),
    (6, 'shifter:shifting', 'Manilla de cambio', '/ cambios / shifters', false),
    (7, 'tire:tires', 'Neumático', '/ ruedas / neumaticos', false)
  ), charged as (
    select parts.key, item.unit_price - product.price as over
      from tenant
      join public.mechanic_job_items item on item.tenant_id = tenant.id and item.created_at > now() - interval '183 days' and item.unit_price > 0
      join public.mechanic_jobs job on job.id = item.job_id and job.tenant_id = tenant.id and job.deleted_at is null
      join public.products product on product.id = item.product_id and product.tenant_id = tenant.id and not coalesce(product.is_service, false) and product.price > 0
      join public.product_categories category on category.id = product.category_id
      join parts on translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') ~ parts.path
     where not (parts.unless_serviced and public.brake_serviced_internal(tenant.id, item.job_id, item.job_bike_id, coalesce(item.location_key, 'none'), '{}'))
  )
  select parts.key, parts.part, public.install_price_internal(tenant.id, parts.key),
         (select percentile_cont(0.5) within group (order by c.over)::numeric from charged c where c.key = parts.key and c.over >= 500),
         (select count(*)::integer from charged c where c.key = parts.key),
         (select count(*)::integer from charged c where c.key = parts.key and c.over >= 500),
         parts.unless_serviced, public.service_prices_decides_internal(tenant.id)
    from tenant cross join parts order by parts.ord
$$;
comment on function public.install_prices_v1() is
  'Cuánto suma el taller al precio de un repuesto por ponerlo (pastillas, disco, piñón, volante, cambio, manilla, neumático): «¿cuánto sale cambiar las pastillas?», «¿y puesto?», «¿cuánto cobramos por instalar?». El precio puesto es el del catálogo más «amount». Con «unless_serviced» no se suma si ese freno además se regula o se le hace mantención. «usual» es lo que se ha cobrado de más en 183 días y «usual_times» de «times», en cuántas líneas. Una cadena no aparece: su precio de catálogo ya es puesta.';

create function public.set_install_price_v1(p_key text, p_amount numeric)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or tenant is null or public.service_prices_decides_internal(tenant) is not true then
    raise exception 'Los precios los aprueba el dueño.' using errcode = '42501';
  end if;
  if p_key not in ('pads:brakes', 'rotor:brakes', 'sprockets:sprockets', 'chainrings:chainrings', 'derailleur:shifting', 'shifter:shifting', 'tire:tires')
     or p_amount is null or p_amount < 0 or p_amount > 100000 or p_amount <> round(p_amount) or p_amount between 1 and 99 then
    raise exception 'Ese monto no sirve.' using errcode = '22023';
  end if;
  insert into public.company_settings as s (tenant_id, key, value) values (tenant, 'install_price:' || p_key, p_amount::bigint::text)
  on conflict (tenant_id, key) do update set value = excluded.value, updated_at = clock_timestamp() where s.value is distinct from excluded.value;
  return jsonb_build_object('key', p_key, 'amount', p_amount);
end
$$;

revoke all on function public.install_price_internal(uuid, text), public.quote_kind_applied_internal(jsonb, text, text[], jsonb, text[]),
  public.brake_serviced_internal(uuid, uuid, uuid, text, uuid[]), public.install_prices_v1(), public.set_install_price_v1(text, numeric) from public, anon, authenticated;
grant execute on function public.install_prices_v1(), public.set_install_price_v1(text, numeric) to authenticated;

commit;
