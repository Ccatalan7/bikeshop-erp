-- Vuelta atrás de 20261220060000: la ficha deja de decir qué presupuestos recibió el
-- cliente, y la huella y el cierre vuelven a decidir por su lado si salió.
begin;

do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure);
  v_from integer := position(E'\n      -- Lo que el cliente tiene en la mano, hasta los tres últimos.' in v_def);
  v_to integer := position(E'\n      ''historia'', (' in v_def);
begin
  if v_from = 0 or v_to < v_from then
    raise exception 'chat_review_job_card_internal no tiene el texto esperado';
  end if;
  execute left(v_def, v_from - 1) || substr(v_def, v_to);

  v_def := pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure);
  if position('version.content_hash' in v_def) = 0 then
    raise exception 'agent_open_evidence_internal no tiene el texto esperado';
  end if;
  execute regexp_replace(v_def, ', version\.content_hash,\s+cardinality\(public\.quote_version_sends_internal\(version\.\*\)\)\)', ')');

  v_def := pg_get_functiondef('public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure);
  if position('and v_read_at < any (public.quote_version_sends_internal(version.*))' in v_def) = 0 then
    raise exception 'chat_review_other_task_done_internal no tiene el texto esperado';
  end if;
  execute replace(v_def, 'and v_read_at < any (public.quote_version_sends_internal(version.*))', $b$and version.last_sent_at > v_read_at
         and (version.last_message_id is null or exists (
               select 1
                 from public.messages sent
                where sent.id = version.last_message_id
                  and sent.tenant_id = version.tenant_id
                  and coalesce(sent.external_status, '') <> 'failed'
                  and coalesce(sent.metadata->>'whatsapp_status', '') <> 'failed'
                  and (sent.external_provider is null or sent.external_message_id is not null)))$b$);
end;
$patch$;

drop function public.quote_document_works_internal(jsonb);
drop function public.quote_version_sends_internal(public.mechanic_job_quote_versions);

-- Las variantes del examen se retiran; no se borran.
update public.agent_open_cases set retired_at = coalesce(retired_at, clock_timestamp()), source = 'history' where source = 'variant';
alter table public.agent_open_cases drop constraint agent_open_cases_source_check;
alter table public.agent_open_cases add constraint agent_open_cases_source_check check (source in ('history', 'reopened'));

commit;
