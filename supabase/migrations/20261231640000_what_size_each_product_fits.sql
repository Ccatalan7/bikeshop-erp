-- Qué medida calza cada producto de una categoría.
--
-- El bloque «Productos» del editor del sitio se puede elegir por la medida
-- que dice el costado del neumático (2026-12-31, guía «Medidas de neumáticos
-- de bicicleta»): el visitante marca 26 x 2.10 y ve las cámaras que hay para
-- ésa. La página necesita saber de una vez qué dice la ficha de cada producto
-- de la categoría. Lo que había, `get_public_product_fits_v1` (20261024020000),
-- contesta por un producto a la vez.
--
-- Es sólo lectura y sólo de lo que el público ya ve en la ficha: productos
-- activos, publicados y a la vista en el sitio, y datos marcados para el
-- cliente. No dice precio ni stock: los productos que se muestran salen, como
-- siempre, de `get_public_products`.
--
-- Una fila por cada aro que un producto calza, con el ancho en milímetros:
-- una cámara, las filas de su ficha (`tube_fit_rows`); un neumático, su aro y
-- su ancho, que es uno solo.

begin;

set local lock_timeout = '5s';

create or replace function public.get_public_product_size_fits_v1(
  p_tenant_id uuid,
  p_category_ids uuid[]
)
returns table(
  product_id uuid,
  rim_mm numeric,
  width_min_mm numeric,
  width_max_mm numeric,
  valve text
)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $sizes$
  with facts as materialized (
    -- What the sheets of those products say of the four things the finder
    -- reads, by the product's own key.
    select f.id, f.subject_id, d.key, f.value_number, f.value_json
      from public.products p
      join public.spec_facts f
        on f.tenant_id = p.tenant_id
       and f.subject_type = 'product'
       and f.subject_id = p.id
       and f.subject_scope is null
      join public.spec_definitions d
        on d.id = f.spec_definition_id
       and d.is_customer_visible
       and d.key in ('tube_fit_rows', 'bead_seat_diameter_mm', 'tire_width_mm', 'valve_standard')
     where p.tenant_id = p_tenant_id
       and p.category_id = any (p_category_ids)
       and p.is_active
       and p.is_published
       and p.show_on_website
       -- A page asks for a category or two, not for the whole shop.
       and cardinality(p_category_ids) <= 12
  ),
  tubes as (
    select facts.subject_id,
           (tube_row->'values'->>'bead_seat_diameter_mm')::numeric as rim_mm,
           (tube_row->'values'->>'width_min_mm')::numeric as width_min_mm,
           (tube_row->'values'->>'width_max_mm')::numeric as width_max_mm
      from facts
      cross join lateral jsonb_array_elements(
             case when jsonb_typeof(facts.value_json->'rows') = 'array'
               then facts.value_json->'rows' else '[]'::jsonb end) tube_row
     where facts.key = 'tube_fit_rows'
       and tube_row->'values'->>'bead_seat_diameter_mm' ~ '^[0-9]+(\.[0-9]+)?$'
       and tube_row->'values'->>'width_min_mm' ~ '^[0-9]+(\.[0-9]+)?$'
       and tube_row->'values'->>'width_max_mm' ~ '^[0-9]+(\.[0-9]+)?$'
  ),
  tyres as (
    -- Its rim and its width, in one pass over the facts. What has tube rows is
    -- a tube, whatever else its sheet says.
    select facts.subject_id,
           max(facts.value_number) filter (where facts.key = 'bead_seat_diameter_mm') as rim_mm,
           max(facts.value_number) filter (where facts.key = 'tire_width_mm') as width_mm
      from facts
     group by facts.subject_id
    having bool_and(facts.key <> 'tube_fit_rows')
  ),
  valves as (
    -- The option the sheet picked; none when it picked two.
    select facts.subject_id, min(option.label) as label
      from facts
      join public.spec_fact_values picked on picked.fact_id = facts.id
      join public.spec_definition_values option on option.id = picked.value_id
     where facts.key = 'valve_standard'
     group by facts.subject_id
    having count(*) = 1
  )
  select sized.subject_id,
         sized.rim_mm,
         sized.width_min_mm,
         sized.width_max_mm,
         valves.label
    from (
           select tubes.subject_id, tubes.rim_mm, tubes.width_min_mm, tubes.width_max_mm
             from tubes
           union all
           select tyres.subject_id, tyres.rim_mm, tyres.width_mm, tyres.width_mm
             from tyres
         ) sized
    left join valves on valves.subject_id = sized.subject_id
   where sized.rim_mm > 0
     and sized.width_min_mm > 0
     and sized.width_max_mm >= sized.width_min_mm
   order by 1, 2, 3, 4
$sizes$;

comment on function public.get_public_product_size_fits_v1(uuid, uuid[]) is
  'What the sheets of a category''s public products say they fit: rim and widths in mm, and the valve. For the products block chosen by size. Read only; no price, no stock.';

revoke all on function public.get_public_product_size_fits_v1(uuid, uuid[])
  from public, anon, authenticated, service_role;
grant execute on function public.get_public_product_size_fits_v1(uuid, uuid[])
  to anon, authenticated, service_role;

commit;
