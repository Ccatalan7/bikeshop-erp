-- Lo que no tuvo nada no sale en la lista (20261217100000).
-- En cada taller, ninguna fila en cero que tampoco tuviera antes, y sigue sumando.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral (select (now() at time zone public.workshop_time_zone_internal(t.id))::date as today) d
     cross join (values ('goods', 'category'), ('goods', 'product'), ('margin', 'product'), ('sold', 'category')) m(measure, by)
     cross join lateral public.business_cut_internal(t.id, m.measure, m.by, null, d.today - 89, d.today, '[]', 'previous', 62, now()) c
     where t.is_active
       and (exists (select 1 from jsonb_array_elements(c->'rows') r where (r->>'value')::numeric = 0 and (r->>'previous')::numeric = 0)
         or abs((select coalesce(sum((r->>'value')::numeric), 0) from jsonb_array_elements(c->'rows') r) + (c->>'restValue')::numeric - (c->>'total')::numeric) > 62))
  then 1 else 0 end as nothing_empty_and_it_adds_up;
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral (select (now() at time zone public.workshop_time_zone_internal(t.id))::date as today) d
     cross join lateral public.business_cut_internal(t.id, 'goods', 'record', null, d.today - 29, d.today, '[]', 'none', 62, now()) c
     cross join lateral jsonb_array_elements(c->'records') r
     where t.is_active and (r->>'value')::numeric = 0)
  then 1 else 0 end as no_empty_documents;
select 1 / case when not has_function_privilege('authenticated', 'public.business_cut_internal(uuid,text,text,text,date,date,jsonb,text,integer,timestamptz)', 'execute')
  then 1 else 0 end as same_door;
