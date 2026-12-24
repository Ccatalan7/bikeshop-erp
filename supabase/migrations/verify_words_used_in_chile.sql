-- Lectura de 20261223560000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when not exists (select from public.assistant_diagnosis_field_registry_internal_v1() f where to_jsonb(f)::text ~* 'pedalier|manillar|zapata') then 1 else 0 end) as el_diagnostico;
select 1 / (case when public.bike_fact_requirement_advice('handlebarClampMm') like 'Un tee aprieta%en un tee más grande%' then 1 else 0 end) as el_aviso_del_tee;
select 1 / (case when pg_get_functiondef('public.job_request_asks_internal(text)'::regprocedure) not like '%''Sillín''%'
  and pg_get_functiondef('public.stock_need_internal(text,text,jsonb)'::regprocedure) not like '%''Sillín''%' then 1 else 0 end) as lo_que_pidio_y_lo_que_falta;
select 1 / (case when not exists (select from public.job_subjects s where s.name ~* 'pedalier|manillar|potencia|sill[ií]n|maneta|\(rim\)|frame') then 1 else 0 end) as los_temas;
