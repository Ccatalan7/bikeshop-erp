-- Lectura de 20261224010000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when public.bike_name_for_customer_internal('Generica', 'Para Niño') = 'bicicleta de niño'
  and public.bike_name_for_customer_internal('trek', 'marlin') = 'Trek Marlin'
  and public.bike_name_for_customer_internal('Oxford', 'ARMADA POR CLIENTE') = 'Oxford'
  and public.bike_name_for_customer_internal('Generica', 'Genérico') is null
  and public.bike_name_for_customer_internal('Trek', 'Marlin 7') = 'Trek Marlin 7' then 1 else 0 end) as la_bici_se_nombra_bien;
select 1 / (case when (select bool_and(paper.document ? 'bike_image_url' and paper.document ? 'city')
  from (select public.job_quote_document_projection_internal(job.id, job.tenant_id) as document
          from public.mechanic_jobs job where job.deleted_at is null order by job.created_at desc limit 3) paper) then 1 else 0 end) as el_presupuesto_lleva_foto_y_ciudad;
select 1 / (case when (select bool_and(public.job_delivery_document_projection_internal(document.id) ? 'bike_image_url')
  from (select id from public.mechanic_job_delivery_documents order by created_at desc limit 3) document) then 1 else 0 end) as la_entrega_lleva_foto;
select 1 / (case when pg_get_functiondef('public.job_delivery_document_snapshot_internal(uuid,uuid)'::regprocedure) like '%frame_size%' then 1 else 0 end) as la_entrega_guarda_la_talla;
select 1 / (case when not has_function_privilege('authenticated', 'public.job_bike_image_internal(public.mechanic_jobs)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.shop_city_internal(uuid)', 'EXECUTE') then 1 else 0 end) as lo_interno_queda_adentro;
