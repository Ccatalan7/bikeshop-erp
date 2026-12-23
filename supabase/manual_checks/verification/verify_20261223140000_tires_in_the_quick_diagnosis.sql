-- Sólo lectura, después de 20261223140000. La cuenta de una revisión sin pedido es la de antes: una
-- app anterior no sabe mostrar los neumáticos.
with routine as (select public.quick_review_progress_internal(null, '{}') as p)
select 1 / (case when
    (select p->>'total' = '3' and p->>'missing' = '3' from routine)
    and (select string_agg(part->>'key', ' ' order by n) from routine cross join lateral jsonb_array_elements(p->'parts') with ordinality x(part, n)) = 'drive brake wheel tire'
    and public.quick_review_progress_internal('Revisar neumáticos', '{}')->>'missing' = '1'
    and public.finding_work_internal('wheel:truing', '{"spoke_condition":"broken"}', null, false, false) @> '{"need":"vital","works":["true_wheel"]}'
    and public.finding_work_internal('wheel:truing', '{"rim_condition":"cracked"}', null, false, false) = '{"need":"vital"}'
    and public.finding_work_internal('pads:brakes', '{"pad_wear_percent":60}', null, false, false)->>'need' = 'soon'
    and public.finding_work_internal('pads:brakes', '{"pad_wear_percent":60,"symptom_keys":["low_power"]}', null, false, false)->>'need' = 'vital'
  then 1 else 0 end) as se_puede_marcar;
