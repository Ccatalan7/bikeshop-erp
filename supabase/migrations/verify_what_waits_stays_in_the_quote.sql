-- Lectura de 20261231750000: lo que se deja para después queda dicho, y lo que falta en un presupuesto no repite lo que ya
-- se descartó ni lo que salió de él. Cada fila divide por cero si no es así.
select 1 / (case when count(*) = 0 then 1 else 0 end) as es_de_adentro
  from unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.job_quote_works_internal(uuid, uuid, boolean)', 'execute');
select 1 / (case when pg_get_function_result(p.oid) like '%waits uuid, gap jsonb%' then 1 else 0 end) as dice_que_espera_y_con_que_se_agrega
  from pg_proc p where p.oid = 'public.job_quote_works_internal(uuid, uuid, boolean)'::regprocedure;
select 1 / (case when count(*) = 3 then 1 else 0 end) as la_marca_se_pone_y_se_lee
  from pg_proc p
 where p.oid in ('public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text)'::regprocedure,
                 'public.job_line_left_for_real_internal(public.mechanic_job_declined_items)'::regprocedure,
                 'public.bike_pending_work_internal(uuid, uuid[], uuid)'::regprocedure)
   and p.prosrc like '%''later:%';
select 1 / (case when count(*) = 2 then 1 else 0 end) as vencido_por_fecha_se_ajusta
  from pg_proc p
 where p.oid in ('public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text)'::regprocedure, 'public.job_quote_adjust_v1(uuid, uuid, jsonb)'::regprocedure)
   and p.prosrc like '%''pending'' then v_job.quotation_valid_until := null%';
select 1 / (case when p.prosrc like '%''waits'', w.waits, ''missing'', w.item_id is null and w.waits is null or null, ''gap'', w.gap,%' then 1 else 0 end) as la_lectura_los_entrega
  from pg_proc p where p.oid = 'public.job_quote_kinds_internal(uuid, uuid, numeric)'::regprocedure;
select 1 / (case when obj_description('public.job_quote_kinds_v1(uuid, numeric)'::regprocedure) like '%waits = salió de él y quedó para después%' then 1 else 0 end) as el_asistente_lo_sabe;
-- Con los trabajos de verdad de los últimos dos meses.
with works as materialized (
  select job.id as job_id, work.*
    from public.mechanic_jobs job
   cross join lateral public.job_quote_works_internal(job.tenant_id, job.id) work
   where job.deleted_at is null and job.workflow_kind in ('quotation', 'service') and job.created_at > now() - interval '60 days'
)
select 1 / (case when count(*) filter (where works.item_id is null and works.waits is null and (works.gap ? 'reason') is not true) = 0 then 1 else 0 end) as todo_lo_que_falta_dice_con_que_y_por_que,
       1 / (case when count(*) filter (where mark.id is not null) = 0 then 1 else 0 end) as nada_descartado_vuelve,
       1 / (case when count(*) filter (where works.item_id is not null and works.waits is not null) = 0 then 1 else 0 end) as nadie_esta_y_espera
  from works
  left join public.mechanic_job_declined_items mark
    on mark.job_id = works.job_id and mark.dismissed_at is not null and mark.note = works.reason
   and mark.operation_key = 'gap:' || (works.gap->>'job_bike_id') || ':' || (works.gap->>'key');
