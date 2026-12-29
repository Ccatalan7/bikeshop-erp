-- Qué tan buena es una marca en cada tipo de pieza.
--
-- El dueño, 2026-12-18: «para hacer comparación de precios de proveedores
-- también se hace comparación de calidad… un sistema de ratings por tipo de
-- producto». Hasta aquí «Sirven para lo mismo» sólo mostraba el costo: el 15 de
-- diciembre se compró la cámara de una marca más cara que otra mejor, y nada en
-- la pantalla lo decía.
--
-- La nota va de 1 a 5, de a media, por marca y tipo (la misma marca puede ser
-- muy buena en cadenas y justa en pedales). Una ficha puede tener la suya: en
-- las pruebas publicadas, dos cadenas de una misma marca sacaron 10 y 4 de 10.
-- Claude propone la primera y la del equipo manda; corregirla no borra la
-- propuesta. Nada se compra ni deja de comprarse por esto: se muestra al lado
-- del costo y la lee el asistente. Las notas de cada taller son datos: no van
-- en el repositorio.

begin;
set local lock_timeout = '3s';

create table if not exists public.part_grades (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  -- El tipo de la necesidad, lo que va antes de los dos puntos: camara, cadena…
  kind text not null,
  brand_id uuid references public.product_brands(id) on delete cascade,
  product_id uuid references public.products(id) on delete cascade,
  grade numeric(2,1) not null,
  reason text,
  proposed numeric(2,1),
  proposed_reason text,
  source text not null default 'claude',
  actor uuid,
  updated_at timestamptz not null default clock_timestamp(),
  constraint part_grades_of check (num_nonnulls(brand_id, product_id) = 1),
  constraint part_grades_kind check (kind ~ '^[a-z][a-z0-9-]{1,39}$'),
  constraint part_grades_grade check (grade between 1 and 5 and grade * 2 = trunc(grade * 2)),
  constraint part_grades_proposed check (proposed is null or (proposed between 1 and 5 and proposed * 2 = trunc(proposed * 2))),
  constraint part_grades_reason check (length(reason) <= 200 and length(proposed_reason) <= 200),
  constraint part_grades_source check (source in ('claude', 'team'))
);
create unique index if not exists part_grades_brand on public.part_grades (tenant_id, kind, brand_id) where brand_id is not null;
create unique index if not exists part_grades_product on public.part_grades (tenant_id, product_id) where product_id is not null;

comment on table public.part_grades is
  'La nota de calidad de una marca en un tipo de pieza, o de una ficha sola (20261230010000): 5 la mejor de su tipo, 3 cumple, 1 no conviene. grade es la que vale; proposed, la que propuso Claude.';

alter table public.part_grades enable row level security;
revoke all on public.part_grades from public, anon, authenticated;
grant all on public.part_grades to service_role;

-- Lo que se lee de una nota, igual en la lista y al guardarla.
create or replace function public.part_grade_json_internal(p_grade public.part_grades)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select case when p_grade.id is not null then jsonb_strip_nulls(jsonb_build_object(
    'value', p_grade.grade, 'reason', p_grade.reason, 'own', nullif(p_grade.product_id is not null, false),
    'team', nullif(p_grade.source = 'team', false), 'at', case when p_grade.source = 'team' then p_grade.updated_at end,
    'proposed', p_grade.proposed)) end
$function$;

-- La pone alguien del equipo. Sin nota vuelve a la propuesta. El motivo es del
-- que la puso: el de Claude no queda debajo de una nota que él no puso.
create or replace function public.part_grade_save_v1(p_kind text, p_brand_id uuid, p_product_id uuid, p_grade numeric, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_row public.part_grades%rowtype;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'part_grade_forbidden' using errcode = '42501';
  end if;
  if num_nonnulls(p_brand_id, p_product_id) <> 1
     or not exists (select 1 from public.stock_needs need where need.tenant_id = v_tenant and split_part(need.need_key, ':', 1) = p_kind)
     or (p_brand_id is not null and not exists (
           select 1 from public.product_brands brand where brand.id = p_brand_id and (brand.tenant_id = v_tenant or brand.tenant_id is null)))
     or (p_product_id is not null and not exists (
           select 1 from public.stock_need_products member
            where member.tenant_id = v_tenant and member.product_id = p_product_id and split_part(member.need_key, ':', 1) = p_kind)) then
    raise exception 'part_grade_unknown' using errcode = '22023';
  end if;
  if p_grade is not null and (p_grade not between 1 and 5 or p_grade * 2 <> trunc(p_grade * 2)) then
    raise exception 'part_grade_invalid' using errcode = '22023';
  end if;
  if p_grade is null then
    delete from public.part_grades g
     where g.tenant_id = v_tenant and g.kind = p_kind and g.proposed is null
       and (g.brand_id = p_brand_id or g.product_id = p_product_id);
    update public.part_grades g
       set grade = g.proposed, reason = g.proposed_reason, source = 'claude', actor = null, updated_at = clock_timestamp()
     where g.tenant_id = v_tenant and g.kind = p_kind and (g.brand_id = p_brand_id or g.product_id = p_product_id)
    returning * into v_row;
  elsif p_brand_id is not null then
    insert into public.part_grades as g (tenant_id, kind, brand_id, grade, reason, source, actor)
    values (v_tenant, p_kind, p_brand_id, p_grade, left(nullif(btrim(p_reason), ''), 200), 'team', auth.uid())
    on conflict (tenant_id, kind, brand_id) where brand_id is not null do update
       set grade = excluded.grade, source = 'team', actor = excluded.actor, updated_at = clock_timestamp(),
           reason = case when p_reason is null and g.source = 'team' then g.reason else excluded.reason end
    returning * into v_row;
  else
    insert into public.part_grades as g (tenant_id, kind, product_id, grade, reason, source, actor)
    values (v_tenant, p_kind, p_product_id, p_grade, left(nullif(btrim(p_reason), ''), 200), 'team', auth.uid())
    on conflict (tenant_id, product_id) where product_id is not null do update
       set kind = excluded.kind, grade = excluded.grade, source = 'team', actor = excluded.actor, updated_at = clock_timestamp(),
           reason = case when p_reason is null and g.source = 'team' then g.reason else excluded.reason end
    returning * into v_row;
  end if;
  return public.part_grade_json_internal(v_row);
end;
$function$;

-- Las que propone Claude, de a varias. La nota que puso el equipo no se toca:
-- la propuesta nueva queda guardada al lado.
create or replace function public.part_grade_propose_internal(p_tenant_id uuid, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_count integer;
begin
  with asked as (
    select r.kind, brand.id as brand_id, r.product_id, r.grade, left(nullif(btrim(r.reason), ''), 200) as reason
      from jsonb_to_recordset(p_rows) as r(kind text, brand text, product_id uuid, grade numeric, reason text)
      left join lateral (
        select b.id from public.product_brands b
         where r.product_id is null and lower(b.name) = lower(r.brand) and (b.tenant_id = p_tenant_id or b.tenant_id is null)
         -- La del taller manda sobre la del catálogo compartido.
         order by (b.tenant_id is not null) desc, b.created_at limit 1) brand on true
  ), brands as (
    insert into public.part_grades as g (tenant_id, kind, brand_id, grade, reason, proposed, proposed_reason)
    select p_tenant_id, a.kind, a.brand_id, a.grade, a.reason, a.grade, a.reason from asked a where a.brand_id is not null
    on conflict (tenant_id, kind, brand_id) where brand_id is not null do update
       set proposed = excluded.proposed, proposed_reason = excluded.proposed_reason,
           grade = case when g.source = 'team' then g.grade else excluded.grade end,
           reason = case when g.source = 'team' then g.reason else excluded.reason end,
           updated_at = case when g.source = 'team' then g.updated_at else clock_timestamp() end
    returning 1
  ), own as (
    insert into public.part_grades as g (tenant_id, kind, product_id, grade, reason, proposed, proposed_reason)
    select p_tenant_id, a.kind, product.id, a.grade, a.reason, a.grade, a.reason
      from asked a join public.products product on product.id = a.product_id and product.tenant_id = p_tenant_id
    on conflict (tenant_id, product_id) where product_id is not null do update
       set kind = excluded.kind, proposed = excluded.proposed, proposed_reason = excluded.proposed_reason,
           grade = case when g.source = 'team' then g.grade else excluded.grade end,
           reason = case when g.source = 'team' then g.reason else excluded.reason end,
           updated_at = case when g.source = 'team' then g.updated_at else clock_timestamp() end
    returning 1
  )
  select (select count(*) from brands) + (select count(*) from own) into v_count;
  return v_count;
end;
$function$;

revoke all on function public.part_grade_json_internal(public.part_grades) from public, anon, authenticated;
revoke all on function public.part_grade_save_v1(text, uuid, uuid, numeric, text) from public, anon, authenticated, service_role;
revoke all on function public.part_grade_propose_internal(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.part_grade_save_v1(text, uuid, uuid, numeric, text) to authenticated;
grant execute on function public.part_grade_propose_internal(uuid, jsonb) to service_role;

-- Es del catálogo: recuperar un trabajo no la toca.
do $policy$
declare
  v_old text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  v_anchor constant text := '''product_gama_overrides''';
begin
  if v_old like '%part_grades%' then return; end if;
  if cardinality(string_to_array(v_old, v_anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(v_old, v_anchor, v_anchor || ', ''part_grades''');
end
$policy$;

-- Quién las lee: la lista, con la marca de cada ficha, y el asistente.
do $patch$
declare
  v_edit record;
  v_old text;
begin
  for v_edit in
    select * from (values
      (1, 'public.stock_needs_v1()',
       E'''supplier'', supplier.name, ''supplier_id'', supplier.id))\n',
       E'''supplier'', supplier.name, ''supplier_id'', supplier.id,\n'
       '                          ''brand'', brand.name, ''brand_id'', brand.id, ''brand_logo'', nullif(btrim(brand.logo_url), ''''),\n'
       '                          ''grade'', coalesce(public.part_grade_json_internal(own), public.part_grade_json_internal(shared))))\n'),
      (2, 'public.stock_needs_v1()',
       E'                   left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id\n',
       E'                   left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = v_tenant or brand.tenant_id is null)\n'
       '                   left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = product.id\n'
       '                   left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = product.brand_id\n'
       '                     and shared.kind = split_part(n.need_key, '':'', 1)\n'
       '                   left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id\n'),
      (3, 'public.assistant_list_stock_needs_v1(text, text, integer)',
       E'select ''Fichas del grupo: '' || string_agg(m.name || '' ('' || m.units || '')'', ''; '' order by m.n)\n',
       E'select ''Fichas del grupo (cuántas hay, nota de calidad y último costo): '' || string_agg(m.name || '' ('' || concat_ws('', '', m.units,\n'
       '                        ''nota '' || replace(trim_scale(m.grade)::text, ''.'', '',''), m.cost || '' en '' || m.supplier) || '')'', ''; '' order by m.n)\n'),
      (4, 'public.assistant_list_stock_needs_v1(text, text, integer)',
       E'                              coalesce(p.stock_quantity, p.inventory_qty, 0) as units, count(*) over () as total,\n',
       E'                              coalesce(p.stock_quantity, p.inventory_qty, 0) as units, count(*) over () as total,\n'
       '                              coalesce(own.grade, shared.grade) as grade, supplier.name as supplier,\n'
       '                              case when s.bought_on > v_day - 540 then round(nullif(s.bought_cost, 0)) end as cost,\n'),
      (5, 'public.assistant_list_stock_needs_v1(text, text, integer)',
       E'                         join public.products p on p.id = s.product_id and p.tenant_id = s.tenant_id\n'
       '                        where s.tenant_id = v_tenant and s.need_key = r.need_key\n',
       E'                         join public.products p on p.id = s.product_id and p.tenant_id = s.tenant_id\n'
       '                         left join public.suppliers supplier on supplier.id = s.supplier_id and supplier.tenant_id = s.tenant_id\n'
       '                         left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = p.id\n'
       '                         left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = p.brand_id\n'
       '                           and shared.kind = split_part(r.need_key, '':'', 1)\n'
       '                        where s.tenant_id = v_tenant and s.need_key = r.need_key\n'),
      -- Primero lo que hay y lo que se puede comprar: son las que se comparan.
      (6, 'public.assistant_list_stock_needs_v1(text, text, integer)',
       E'row_number() over (order by coalesce(p.stock_quantity, p.inventory_qty, 0) desc, p.name, p.id) as n\n',
       E'row_number() over (order by coalesce(p.stock_quantity, p.inventory_qty, 0) > 0 desc, (s.bought_on > v_day - 540) is true desc,\n'
       '                                coalesce(p.stock_quantity, p.inventory_qty, 0) desc, s.sold_year desc nulls last, p.name, p.id) as n\n')
    ) as edits(n, f, anchor, becomes) order by n
  loop
    v_old := pg_get_functiondef(v_edit.f::regprocedure);
    if position(v_edit.becomes in v_old) > 0 then continue; end if;
    if length(v_old) - length(replace(v_old, v_edit.anchor, '')) <> length(v_edit.anchor) then
      raise exception 'Revisar %: el ancla % no aparece una vez', v_edit.f, v_edit.n;
    end if;
    execute replace(v_old, v_edit.anchor, v_edit.becomes);
  end loop;
end
$patch$;

commit;
