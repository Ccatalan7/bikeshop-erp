-- Read-back de 20261215214128_product_sheet_conflict_answers_once: guardar la
-- ficha de un producto que cambió entremedio se rechaza con un código que la
-- app recibe una vez. Sólo lectura.

select p.oid::regprocedure as funcion,
       pg_get_functiondef(p.oid) like '%PT409%' as dice_pt409,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as equipo,
       has_function_privilege('service_role', p.oid, 'EXECUTE') as servidor
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('spec_save_product_with_specs_internal_v2',
                     'spec_apply_member_profiles_internal_v1',
                     'save_product_with_specs_v1', 'save_product_with_specs_v2')
 order by 1;

select 1 / (case when (
    select count(*)
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('spec_save_product_with_specs_internal_v2',
                         'spec_apply_member_profiles_internal_v1')
       and pg_get_functiondef(p.oid) like '%PT409%'
       and pg_get_functiondef(p.oid) not like '%40001%'
       and p.prosecdef
       and not has_function_privilege('authenticated', p.oid, 'EXECUTE')
       and not has_function_privilege('anon', p.oid, 'EXECUTE')) = 2
  then 1 else 0 end) as el_rechazo_no_se_repite;

select 1 / (case when
    has_function_privilege('authenticated',
      'public.save_product_with_specs_v2(jsonb, boolean, uuid, integer, jsonb, bigint, text, text, timestamptz, jsonb, jsonb)', 'EXECUTE')
    and not has_function_privilege('anon',
      'public.save_product_with_specs_v2(jsonb, boolean, uuid, integer, jsonb, bigint, text, text, timestamptz, jsonb, jsonb)', 'EXECUTE')
  then 1 else 0 end) as la_ficha_la_guarda_el_equipo;
