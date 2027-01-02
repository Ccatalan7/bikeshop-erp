-- Lo que tiene que quedar después de 20270102200000.
select 1 / (case when (select count(*) from public.fit_unions where is_active) = 82 then 1 else 0 end) as uniones;
-- Cada unión nombra campos que existen en su ficha: si una ficha cambia, aquí se sabe.
select 1 / (case when not exists (select from public.fit_unions u where not exists (
   select from public.spec_templates t join public.spec_template_fields f on f.template_id = t.id join public.spec_definitions d on d.id = f.spec_definition_id
    where t.key = u.family and d.key = u.field and t.tenant_id is null and t.is_active)) then 1 else 0 end) as campos_vivos;
select 1 / (case when to_regprocedure('public.fit_wheel_internal(uuid,uuid,text,uuid,timestamptz)') is null
  and to_regprocedure('public.bike_fit_board_internal(uuid,uuid)') is not null then 1 else 0 end) as funciones;
select 1 / (case when not has_function_privilege('authenticated', 'public.bike_fit_board_internal(uuid,uuid)', 'execute')
  and not has_table_privilege('anon', 'public.fit_unions', 'select') then 1 else 0 end) as cerrado;
-- Las familias encendidas no cambian con esta migración.
select 1 / (case when coalesce((select value from public.company_settings where key = 'fit_families' limit 1), 'chain') = 'chain' then 1 else 0 end) as encendidas;
