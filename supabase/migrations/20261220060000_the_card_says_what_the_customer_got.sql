-- La ficha que lee Claude dice qué presupuestos recibió el cliente (2026-12-20, R-125).
--
-- El 19 de diciembre el taller mandó el presupuesto que respondía una promesa («mañana le
-- envío el diagnóstico») y «Hoy» la siguió mostrando atrasada: la revisión contestó «sólo
-- llegó el presupuesto». La ficha decía que el presupuesto estaba por decidir, pero no que
-- había salido, cuándo ni qué traía, y Claude tomó el diagnóstico por un papel aparte.
--
-- * `presupuesto.enviados`: cada presupuesto que le llegó al cliente, con su hora, su
--   bicicleta, su total y sus trabajos como los leyó él.
-- * Qué cuenta como enviado tiene un solo dueño, `quote_version_sends_internal`: el mensaje
--   que lo llevó no falló. Antes lo decidía cada función por su lado.
-- * La huella de un pendiente incluye qué decía el presupuesto que salió. Los que ya se
--   habían contestado sin verlo se miran otra vez, una sola; los demás no se tocan.
--
-- Orden: primero la función `chat-review`, que explica el campo nuevo; después esta
-- migración, que hace la pregunta de nuevo.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261220060000_the_card_says_what_the_customer_got.sql

begin;

set local lock_timeout = '5s';

-- Las horas en que esa versión salió de verdad. Sin mensaje (la historia anterior a las
-- versiones) vale la hora anotada; con uno que falló o sigue en la cola, no.
create or replace function public.quote_version_sends_internal(p_version public.mechanic_job_quote_versions)
returns timestamptz[]
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce(array_agg(distinct send.at), '{}')
    from (values (p_version.first_message_id, p_version.first_sent_at),
                 (p_version.last_message_id, p_version.last_sent_at)) send(message_id, at)
   where send.at is not null
     and (send.message_id is null
          or exists (select 1 from public.messages sent
                      where sent.id = send.message_id and sent.tenant_id = p_version.tenant_id
                        and not public.agent_today_message_failed_internal(sent.external_status, sent.metadata)
                        and (sent.external_provider is null or sent.external_message_id is not null)))
$function$;

-- Los trabajos de un presupuesto como los lee el cliente: «Mantención de maza (Rueda
-- trasera): Con juego».
create or replace function public.quote_document_works_internal(p_lines jsonb)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_agg(left(concat_ws(': ',
           concat_ws(' ', coalesce(nullif(btrim(line.item->>'name'), ''), nullif(btrim(line.item->>'catalog_name'), ''), 'Sin nombre'),
                     '(' || nullif(btrim(line.item->>'detail'), '') || ')'),
           nullif(btrim(line.item->>'reason'), '')), 160) order by line.n)
    from jsonb_array_elements(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end)
         with ordinality as line(item, n)
$function$;

revoke all on function public.quote_version_sends_internal(public.mechanic_job_quote_versions) from public, anon, authenticated, service_role;
revoke all on function public.quote_document_works_internal(jsonb) from public, anon, authenticated, service_role;

do $patch$
declare
  v_change record;
  v_def text;
begin
  for v_change in
    select * from (values
      ('public.chat_review_job_card_internal(public.mechanic_jobs)',
       $a$      'por_decidir', case when public.job_quote_open_internal(p_job) then true end,$a$,
       $b$      'por_decidir', case when public.job_quote_open_internal(p_job) then true end,
      -- Lo que el cliente tiene en la mano, hasta los tres últimos.
      'enviados', (
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'cuando', public.chat_review_stamp_internal(sent.sends[1]),
                 'otra_vez', public.chat_review_stamp_internal(sent.sends[2]),
                 'bici', nullif(btrim(sent.document->>'item'), ''),
                 'total', sent.total,
                 'trae', public.quote_document_works_internal(sent.document->'lines'),
                 'para_despues', public.quote_document_works_internal(sent.document->'later')
               )) order by sent.version)
          from (
            select version.version, version.total, version.document, went.sends
              from public.mechanic_job_quote_versions version
              cross join lateral public.quote_version_sends_internal(version.*) went(sends)
             where version.tenant_id = p_job.tenant_id
               and version.job_id = p_job.id
               and cardinality(went.sends) > 0
             order by version.version desc
             limit 3) sent),$b$),
      ('public.agent_open_evidence_internal(uuid,text)',
       $a$         concat_ws('|', version.sends, version.last_sent_at), version.last_sent_at$a$,
       $b$         concat_ws('|', version.sends, version.last_sent_at, version.content_hash,
                   cardinality(public.quote_version_sends_internal(version.*))), version.last_sent_at$b$),
      ('public.chat_review_other_task_done_internal(public.chat_review_actions)',
       $a$         and version.last_sent_at > v_read_at
         and (version.last_message_id is null or exists (
               select 1
                 from public.messages sent
                where sent.id = version.last_message_id
                  and sent.tenant_id = version.tenant_id
                  and coalesce(sent.external_status, '') <> 'failed'
                  and coalesce(sent.metadata->>'whatsapp_status', '') <> 'failed'
                  and (sent.external_provider is null or sent.external_message_id is not null)))$a$,
       $b$         and v_read_at < any (public.quote_version_sends_internal(version.*))$b$)
    ) as change(fn, was, becomes)
  loop
    v_def := pg_get_functiondef(v_change.fn::regprocedure);
    if position(v_change.was in v_def) = 0 then
      raise exception '% no tiene el texto esperado', v_change.fn;
    end if;
    execute replace(v_def, v_change.was, v_change.becomes);
  end loop;
end;
$patch$;

-- El examen de lo pendiente acepta variantes armadas de un caso real: el mismo chat con un
-- hecho cambiado, para probar lo que no se debe cerrar.
alter table public.agent_open_cases drop constraint agent_open_cases_source_check;
alter table public.agent_open_cases add constraint agent_open_cases_source_check
  check (source in ('history', 'reopened', 'variant'));

commit;
