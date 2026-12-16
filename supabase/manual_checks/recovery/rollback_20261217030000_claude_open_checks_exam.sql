-- Vuelta atrás de 20261217030000: sin examen. Los pendientes se siguen mirando
-- (20261217020000). Para apagar eso: company_settings.agent_open_checks_mode = 'off'.
begin;
do $patch$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('public.agent_open_reopen_v1(uuid)'::regprocedure);
  execute regexp_replace(v_def, '    insert into public\.agent_open_cases .*?facts\.value is not null;\n', '');
  v_def := pg_get_functiondef('public.agent_open_due_internal(uuid,text[],boolean)'::regprocedure);
  execute replace(v_def, ' and done.case_id is null)', ')');
  v_def := pg_get_functiondef('public.finish_agent_open_check(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure);
  execute regexp_replace(v_def, '  if v_check\.case_id is not null then.*?''exam''\);\n  end if;\n', '');
  v_def := pg_get_functiondef('public.redeem_agent_open_check(uuid,text)'::regprocedure);
  execute regexp_replace(v_def, '  if v_check\.case_id is not null then.*?\n  end if;', '  v_facts := public.agent_open_facts_internal(v_check.tenant_id, v_check.subject);');
end;
$patch$;
drop function if exists public.agent_open_exam_internal(uuid, timestamptz);
drop function if exists public.replay_agent_open_cases(uuid, text, uuid[]);
alter table public.agent_open_checks drop column if exists case_id, drop column if exists answer;
drop table if exists public.agent_open_cases;
commit;
