-- Vuelta atrás de 20261231200000_each_part_by_what_it_fits.sql.
--
-- Para volver a la agrupación anterior basta el ajuste: `company_settings.stock_need_groups` = before y
-- `refresh_stock_needs_internal`. Esto deja además las funciones como estaban.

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

-- Primero los datos: las líneas del carro vuelven a su grupo con su producto.
update public.company_settings set value = 'before' where key = 'stock_need_groups';
select public.refresh_stock_needs_internal(setting.tenant_id) from public.company_settings setting where setting.key = 'stock_need_groups';

select pg_temp.patch_function('public.stock_need_facts_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$                     'light_position', 'pedal_type', 'body_material',
                     'hub_rotor_mount_present', 'hub_axle_mount_kind', 'hub_axle_diameter_mm', 'hub_old_mm',
                     'cassette_spline_standard', 'rim_brake_family', 'lever_cable_pull', 'front_derailleur_tube_mm',
                     'front_derailleur_cable_pull', 'pump_kind', 'shift_actuation_family', 'rotor_nominal_thickness_mm',
                     'headset_standard', 'headset_lower_shis', 'steerer_fit', 'crank_arm_system_construction',
                     'control_part_kind', 'valve_part_kind', 'rim_pad_stud_type', 'shifter_control_style', 'lock_kind',
                     'chemical_kind', 'saddle_intended_use', 'intended_rider', 'pedal_thread_standard', 'axle_diameter_thread',
                     'crankset_construction', 'included_chainring_count', 'bb_construction', 'bb_shell_standard',
                     'spindle_interface_accepted', 'chain_profile_family')$old$,
$new$                     'light_position', 'pedal_type', 'body_material')$new$),
  jsonb_build_array($old$           || case when t.lo is null then '{}'::jsonb else jsonb_build_object('tube_min_mm', t.lo::text, 'tube_max_mm', t.hi::text) end
           || coalesce(mode.said, '{}'::jsonb)$old$,
$new$           || case when t.lo is null then '{}'::jsonb else jsonb_build_object('tube_min_mm', t.lo::text, 'tube_max_mm', t.hi::text) end$new$),
  jsonb_build_array($old$    from goods g left join facts f on f.subject_id = g.id left join tubes t on t.subject_id = g.id
   cross join (select public.stock_need_mode_internal(p_tenant_id) as said) mode$old$,
$new$    from goods g left join facts f on f.subject_id = g.id left join tubes t on t.subject_id = g.id$new$)));

select pg_temp.patch_function('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$public.stock_need_text_family_internal(line.description), line.description, public.stock_need_mode_internal(p_tenant_id)) guess on member.need_key is null$old$,
$new$public.stock_need_text_family_internal(line.description), line.description, null) guess on member.need_key is null$new$),
  jsonb_build_array($old$           case when member.bought_on is not null or supplier.id is not null then jsonb_strip_nulls($old$,
$new$           case when member.bought_on is not null then jsonb_strip_nulls($new$),
  jsonb_build_array($old$      left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
        and (member.supplier_id is not null or supplier.is_active)$old$,
$new$      left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id$new$),
  jsonb_build_array($old$said.product_id = member.product_id and said.supplier_id = supplier.id$old$,
$new$said.product_id = member.product_id and said.supplier_id = member.supplier_id$new$),
  jsonb_build_array($old$    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, entre lo que tiene a quién pedirse.$old$,
$new$    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, lo último que se compró.$new$),
  jsonb_build_array($old$(member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, member.sold_year desc$old$,
$new$(member.bought_on > current_date - 540) desc nulls last,
              member.sold_year desc$new$)));

select pg_temp.patch_function('public.refresh_stock_needs_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$        ('terminal-piola', case when s.n ~ 'fundas y piolas|cambio de piola' then 1 end),
        ('tope-funda', case when s.n ~ 'fundas y piolas' then 4 end)) used(need_key, units)$old$,
$new$        ('terminal-piola', case when s.n ~ 'fundas y piolas|cambio de piola' then 1 end)) used(need_key, units)$new$),
  jsonb_build_array($old$  perform public.stock_lines_follow_product_internal(p_tenant_id);

  drop table stock_need_goods, stock_need_lines, stock_need_usage, stock_need_weeks, stock_need_rates;$old$,
$new$  drop table stock_need_goods, stock_need_lines, stock_need_usage, stock_need_weeks, stock_need_rates;$new$)));

select pg_temp.patch_function('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($old$               where member.tenant_id = v_tenant and member.bought_on > current_date - 540
               union select product.supplier_id from public.stock_need_products member
                       join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                      where member.tenant_id = v_tenant and member.bought_on is null and member.sold_year > 0 and product.supplier_id is not null
               union select$old$,
$new$               where member.tenant_id = v_tenant and member.bought_on > current_date - 540
               union select$new$),
  jsonb_build_array($old$                   left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
                     and (member.supplier_id is not null or supplier.is_active)$old$,
$new$                   left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id$new$),
  jsonb_build_array($old$                         or member.bought_on > current_date - 540 or (member.product_id = (n.buy->>'product_id')::uuid and n.suggest + n.topup > 0)))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n
       where n.chosen or n.used_year > 0 or n.have > 0 or n.negatives > 0 or n.on_site + n.coming > 0
          or exists (select 1 from public.stock_need_products member
                      where member.tenant_id = v_tenant and member.need_key = n.need_key and member.bought_on > current_date - 540)
          or exists (select 1 from public.stock_cart_open_internal(v_tenant) line where line.need_key = n.need_key)), '[]'::jsonb));$old$,
$new$                         or member.bought_on > current_date - 540))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n), '[]'::jsonb));$new$)));

select pg_temp.patch_function('public.job_line_paper_name_internal(uuid, text, uuid, text, text)', jsonb_build_array(
  jsonb_build_array($old$               coalesce(regexp_replace(coalesce(own.label, read.label), ',? (económico|gama media)$', ''), p_short, '')$old$,
$new$               coalesce(own.label, read.label, p_short, '')$new$)));

do $before$
begin
  execute replace(pg_get_functiondef('public.stock_need_before_internal(text, text, jsonb)'::regprocedure),
                  'FUNCTION public.stock_need_before_internal(', 'FUNCTION public.stock_need_internal(');
end;
$before$;
drop function public.stock_need_before_internal(text, text, jsonb);
drop function public.stock_lines_follow_product_internal(uuid);
drop function public.stock_need_mode_internal(uuid);
delete from public.company_settings where key = 'stock_need_groups';

commit;
