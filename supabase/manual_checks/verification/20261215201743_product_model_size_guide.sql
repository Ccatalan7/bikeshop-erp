-- Read-back de 20261215201743_product_model_size_guide: la guía de tallas de
-- un modelo se guarda en la ficha de cada variante y la tienda la recibe con
-- el modelo. Sólo lectura; cada afirmación divide por cero si falta.

-- Lo que quedó, para leerlo si una afirmación falla.
select p.oid::regprocedure as funcion,
       p.prosecdef as con_privilegios,
       has_function_privilege('anon', p.oid, 'EXECUTE') as visitante,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as equipo,
       has_function_privilege('service_role', p.oid, 'EXECUTE') as servidor
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in (
     'product_size_fits_internal_v1', 'product_sheet_number_put_internal_v1',
     'product_sheet_reach_put_internal_v1', 'product_model_size_guide_save_v1',
     'product_model_detail_internal_v1', 'product_model_save_v1',
     'get_public_product_model_v1')
 order by 1;

select pm.name as modelo,
       count(*) as variantes,
       count(sized.fit) as con_guia
  from public.product_models pm
  join public.product_model_members mm
    on mm.tenant_id = pm.tenant_id and mm.model_id = pm.id
  left join public.product_size_fits_internal_v1(pm.tenant_id, array(
         select every.product_id from public.product_model_members every
          where every.tenant_id = pm.tenant_id and every.model_id = pm.id)) sized
    on sized.product_id = mm.product_id
 group by pm.id, pm.name
 order by count(sized.fit) desc, pm.name;

-- 1. El equipo guarda la guía; nadie más, y las de adentro son privadas.
select 1 / (case when
    has_function_privilege('authenticated',
      'public.product_model_size_guide_save_v1(uuid, uuid, jsonb)', 'EXECUTE')
    and not has_function_privilege('anon',
      'public.product_model_size_guide_save_v1(uuid, uuid, jsonb)', 'EXECUTE')
    and not has_function_privilege('service_role',
      'public.product_model_size_guide_save_v1(uuid, uuid, jsonb)', 'EXECUTE')
    and not has_function_privilege('authenticated',
      'public.product_size_fits_internal_v1(uuid, uuid[])', 'EXECUTE')
    and not has_function_privilege('anon',
      'public.product_size_fits_internal_v1(uuid, uuid[])', 'EXECUTE')
    and not has_function_privilege('authenticated',
      'public.product_sheet_number_put_internal_v1(uuid, uuid, uuid, numeric)', 'EXECUTE')
    and not has_function_privilege('authenticated',
      'public.product_sheet_reach_put_internal_v1(uuid, uuid, numeric)', 'EXECUTE')
    and not has_function_privilege('authenticated',
      'public.product_model_detail_internal_v1(uuid, uuid)', 'EXECUTE')
  then 1 else 0 end) as la_guia_la_guarda_el_equipo;

-- 2. La tienda sigue leyendo el modelo, ahora con la guía de cada variante.
select 1 / (case when
    has_function_privilege('anon',
      'public.get_public_product_model_v1(uuid, uuid)', 'EXECUTE')
    and pg_get_functiondef('public.get_public_product_model_v1(uuid, uuid)'::regprocedure)
        like '%product_size_fits_internal_v1%'
    and pg_get_functiondef('public.product_model_detail_internal_v1(uuid, uuid)'::regprocedure)
        like '%reach_applies%'
  then 1 else 0 end) as la_tienda_lee_la_guia;

-- 3. El modelo que otra persona guardó antes se rechaza sin reintentos.
select 1 / (case when
    pg_get_functiondef('public.product_model_save_v1(uuid, jsonb)'::regprocedure)
        like '%product_model_stale%PT409%'
    and pg_get_functiondef('public.product_model_save_v1(uuid, jsonb)'::regprocedure)
        not like '%40001%'
    and pg_get_functiondef('public.product_model_size_guide_save_v1(uuid, uuid, jsonb)'::regprocedure)
        not like '%40001%'
    and has_function_privilege('authenticated',
      'public.product_model_save_v1(uuid, jsonb)', 'EXECUTE')
  then 1 else 0 end) as el_rechazo_llega_a_la_app;

-- 4. Los datos son de definiciones globales, una de cada una.
select 1 / (case when (
    select count(*) from public.spec_definitions d
     where d.tenant_id is null
       and (d.key, d.data_type) in (
         ('rider_height_min_cm', 'number'), ('rider_height_max_cm', 'number'),
         ('frame_geometry_measurements', 'json'))) = 3
  then 1 else 0 end) as definiciones_globales;

-- 5. Toda estatura escrita en una ficha sale en su guía, y ninguna al revés.
select 1 / (case when not exists (
    select 1
      from public.spec_facts f
      join public.spec_definitions d
        on d.id = f.spec_definition_id
       and d.tenant_id is null
       and d.key in ('rider_height_min_cm', 'rider_height_max_cm')
      left join public.product_size_fits_internal_v1(f.tenant_id, array[f.subject_id]) sized
        on true
     where f.subject_type = 'product'
       and f.subject_scope is null
       and (sized.fit ->> replace(d.key, 'rider_', ''))::numeric is distinct from f.value_number)
    and not exists (
      select 1
        from public.product_model_members mm
        cross join lateral public.product_size_fits_internal_v1(
          mm.tenant_id, array[mm.product_id]) sized
       where (sized.fit ->> 'height_min_cm')::numeric
             > (sized.fit ->> 'height_max_cm')::numeric)
  then 1 else 0 end) as cada_estatura_en_su_guia;

-- 6. Cada modelo publicado responde con sus variantes, y la guía de cada una
-- es la de su ficha.
select 1 / (case when not exists (
    select 1
      from public.product_models pm
      join lateral (
        select mm.product_id
          from public.product_model_members mm
         where mm.tenant_id = pm.tenant_id and mm.model_id = pm.id
         order by mm.position limit 1) first_member on true
      cross join lateral jsonb_array_elements(coalesce(
        public.get_public_product_model_v1(pm.tenant_id, first_member.product_id)
          -> 'variants', '[]'::jsonb)) variant(value)
      left join public.product_size_fits_internal_v1(
        pm.tenant_id, array[(variant.value ->> 'id')::uuid]) sized on true
     where variant.value -> 'fit' is distinct from sized.fit
        or not (variant.value ? 'options'))
  then 1 else 0 end) as la_tienda_dice_lo_de_la_ficha;
