-- Sólo lectura, después de 20261231890000. Cada fila divide por cero si no es así.
select 1 / (case when position('owed.since is not null then ''first''' in p.prosrc) > 0 then 1 else 0 end) as lo_prometido_va_primero
  from pg_proc p where p.oid = 'public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure;
select 1 / (case when position('p_data ? ''owed''' in p.prosrc) > 0 then 1 else 0 end) as y_pesa_como_una_pregunta
  from pg_proc p where p.oid = 'public.agent_today_points_internal(text,text,text,numeric,jsonb,timestamptz,jsonb)'::regprocedure;
