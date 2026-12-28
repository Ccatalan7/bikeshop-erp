-- Sólo lectura: el plazo de cada necesidad es el que decidió una persona, el
-- medido en las compras de su proveedor, o 30 y 7.
select 1/(case when to_regprocedure('public.patch_function_internal(regprocedure,jsonb)') is null then 1 else 0 end) as sin_la_funcion_de_apoyo,
       1/(case when not has_function_privilege('authenticated', 'public.stock_supplier_rhythm_internal(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.stock_supplier_rhythm_internal(uuid)', 'execute') then 1 else 0 end) as nadie_lo_llama_de_afuera,
       1/(case when not exists (select 1 from public.stock_supplier_cycles c where c.decided_by is null) then 1 else 0 end) as ningun_plazo_que_nadie_decidio;

select t.id as taller, count(*) as necesidades,
       1/(case when bool_and(p.every_days = coalesce(c.every_days, r.every_days, 30) and p.lead_days = coalesce(c.lead_days, r.lead_days, 7)) then 1 else 0 end) as con_su_plazo,
       1/(case when bool_and(p.every_days between 1 and 365 and p.lead_days between 0 and 365) then 1 else 0 end) as en_rango
  from public.tenants t
  cross join lateral public.stock_need_position_internal(t.id) p
  left join public.stock_supplier_cycles c on c.tenant_id = t.id and c.supplier_id = (p.buy ->> 'supplier_id')::uuid
  left join public.stock_supplier_rhythm_internal(t.id) r on r.supplier_id = (p.buy ->> 'supplier_id')::uuid
 group by t.id;

select t.id as taller, count(*) filter (where n.suggest > 0) as por_pedir, sum(n.suggest) as unidades,
       1/(case when bool_and(n.suggest >= 0 and n.topup >= 0 and (n.suggest = 0 or n.topup = 0)) then 1 else 0 end) as se_propone_o_se_suma
  from public.tenants t cross join lateral public.stock_needs_now_internal(t.id) n group by t.id;
