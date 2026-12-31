-- El toque del cliente vuelve a aprobar aunque el trabajo esté cancelado.
begin;
set local lock_timeout = '3s';
do $back$
declare
  v_function regprocedure := (select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'apply_whatsapp_job_action');
  v_source text := pg_get_functiondef(v_function);
  v_cut text;
begin
  foreach v_cut in array array[$a$    -- Cancelado, no hay qué aprobar (20261231740000).
    if v_action = 'review_quote' and upper(btrim(coalesce(v_job.status, ''))) = 'CANCELADO' then
      raise exception 'El trabajo está cancelado'
        using errcode = '23514';
    end if;

$a$, $b$    -- Cancelado, no hay qué aprobar (20261231740000).
    if v_action in ('approve_quote', 'approve_budget', 'approve_estimate')
       and upper(btrim(coalesce(v_job.status, ''))) = 'CANCELADO' then
      raise exception 'El trabajo está cancelado'
        using errcode = '23514';
    end if;

$b$]
  loop
    if position(v_cut in v_source) = 0 then
      raise exception 'apply_whatsapp_job_action no trae ese trozo';
    end if;
    v_source := replace(v_source, v_cut, '');
  end loop;
  execute v_source;
end;
$back$;
commit;
