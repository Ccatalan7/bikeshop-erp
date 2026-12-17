-- Vuelta atrás de 20261217190000: sin examen. Los chats se siguen leyendo igual.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure);
  execute regexp_replace(v_def, '\n    \+ \(select coalesce\(sum\(round\(run\.cost_usd \* 1000000\)\), 0\)::bigint.*?run\.cost_usd is not null\)', '');
  v_def := pg_get_functiondef('public.chat_review_lookup(uuid,text,jsonb)'::regprocedure);
  execute regexp_replace(v_def, '    -- El ERP de hoy no es el de ese día\.\n    return jsonb_build_object\(''error'', case.*?''La revisión ya terminó\.'' end\);',
    '    return jsonb_build_object(''error'', ''La revisión ya terminó.'');');
  v_def := pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure);
  execute replace(v_def, 'return public.finish_chat_review_case_internal(p_review_id, p_result, p_usage, p_model, p_cost_usd, p_error_code);',
    'return jsonb_build_object(''ok'', false, ''error'', ''not_running'');');
  v_def := pg_get_functiondef('public.redeem_chat_review(uuid,text)'::regprocedure);
  execute replace(v_def, '    -- Una pregunta del examen trae lo que se leyó ese día (20261217190000).
    return public.redeem_chat_review_case_internal(p_review_id, p_token);', '    return null;');
end;
$patch$;
drop function if exists public.chat_review_exam_internal(uuid, timestamptz);
drop function if exists public.chat_review_case_matches_internal(jsonb, jsonb);
drop function if exists public.replay_chat_review_cases(uuid, uuid[]);
drop function if exists public.finish_chat_review_case_internal(uuid, jsonb, jsonb, text, numeric, text);
drop function if exists public.redeem_chat_review_case_internal(uuid, text);
drop table if exists public.chat_review_case_runs;
drop table if exists public.chat_review_cases;
commit;
