-- 20261231022000 · «Disponible» resta lo que la cartola todavía no puede traer. Sólo lectura: divide por cero si algo falta.
select 1 / (case when public.bill_statement_covers_internal('2026-12-20', false, '2026-12-25') and not public.bill_statement_covers_internal('2026-12-20', false, '2026-12-24')
                  and public.bill_statement_covers_internal('2026-12-20', true, '2027-01-01') and not public.bill_statement_covers_internal('2026-12-20', true, '2026-12-31')
                  and public.bill_statement_says_internal('2026-12-24', '2026-12-20', false, '2026-12-16', '2026-12-17') = 'waits'
                  and public.bill_statement_says_internal('2026-12-29', '2026-12-20', false, '2026-12-25', '2026-12-28') = 'missing' then 1 else 0 end) as los_plazos;
-- En cada taller: el total es la suma de sus partes, lo que queda es ese total menos lo que falta que aparezca, y eso es la suma de sus pagos.
select 1 / (case when not exists (
  select 1 from public.tenants t cross join lateral (select public.cash_ahead_internal(t.id, 6, now()) as j) x
   where t.is_active and not (
         (x.j->>'total')::bigint = coalesce((x.j#>>'{funds,cash}')::bigint, 0) + coalesce((x.j#>>'{funds,bank}')::bigint, 0) + coalesce((x.j#>>'{funds,cards}')::bigint, 0)
     and (x.j->>'available')::bigint = (x.j->>'total')::bigint - coalesce((x.j#>>'{waiting,total}')::bigint, 0)
     and coalesce((x.j#>>'{waiting,total}')::bigint, 0) = coalesce((select sum((item->>'amount')::bigint) from jsonb_array_elements(x.j#>'{waiting,items}') item), 0))) then 1 else 0 end) as la_cuenta;
-- La lista de pagos no trae nada contestado, y ningún sueldo guardado sin pagar queda fuera de la cuenta.
select 1 / (case when not exists (
  select 1 from public.tenants t
   cross join lateral public.bills_ahead_internal(t.id, (now() + interval '40 days')::date, now()) bill
   where t.is_active and exists (select 1 from public.bill_settlements settled where settled.tenant_id = t.id and settled.bill_key = bill.bill_key and settled.source in ('bank', 'none')))
  and not exists (
  select 1 from public.tenants t
   cross join lateral (select public.cash_ahead_internal(t.id, 6, now()) as j) x
   cross join lateral public.wages_owed_internal(t.id, now()) owed
   where t.is_active and round(owed.amount) > 0
     and not exists (select 1 from jsonb_array_elements((x.j->'bills') || coalesce(x.j#>'{waiting,items}', '[]'::jsonb)) item where item->>'key' = 'wages:' || owed.week)) then 1 else 0 end) as nada_se_pierde;
select 1 / (case when not exists (select 1 from unnest(array['anon', 'authenticated']) r
                                    cross join unnest(array['bills_ahead_all_internal(uuid, date, timestamptz)', 'bills_ahead_internal(uuid, date, timestamptz)', 'cash_ahead_internal(uuid, integer, timestamptz)',
                                                            'wages_owed_internal(uuid, timestamptz)', 'bill_statement_covers_internal(date, boolean, date)']) f
                                   where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
                  and (select string_agg(f || ' ' || r, ', ' order by f, r) from unnest(array['assistant_available_funds_v2(numeric)', 'assistant_available_funds_v3(numeric)']) f
                        cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
                    = 'assistant_available_funds_v2(numeric) authenticated, assistant_available_funds_v3(numeric) authenticated' then 1 else 0 end) as quien_entra;
