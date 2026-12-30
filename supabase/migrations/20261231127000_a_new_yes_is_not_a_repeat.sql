-- Un sí nuevo no es repetido.
--
-- Al guardar lo que Claude leyó, la base botaba por «repetido» lo que tuviera el mismo tipo, trabajo y paso que una
-- propuesta anterior y un mensaje en común. Una tarea sin paso valía igual que cualquier otra, y para adicionales
-- Claude siempre cita la oferta del taller, que ya había citado la pregunta anterior. El 29-dic-2026 se perdió así el
-- sí a un adicional, y «Hoy» seguía proponiendo terminar esa bici: facturar sin él y avisar que pase a retirarla.
-- En 45 días la regla botó cinco cosas en 258 lecturas; las cinco eran nuevas.
--
-- Ahora es repetido lo mismo (tipo, trabajo, paso, clase de tarea y, si lleva líneas, las mismas) cuando ningún
-- mensaje que lo sostiene llegó después de aquella lectura. Un «gracias» no cuenta como mensaje nuevo.
-- Además:
-- - lo que se bota queda escrito en `chat_reviews.usage.botadas` (qué era, qué citaba, a cuál repite);
-- - vale lo último: un adicional aceptado después reemplaza a «Marcar terminada», y un paso, un sí o una fecha dichos
--   de nuevo, a su propuesta anterior. Reemplazada es `skipped` con `superseded`: sigue en la historia;
-- - si una persona ya deshizo eso mismo en ese trabajo, vuelve preguntando: Claude no lo hace solo (`ya_se_deshizo`);
-- - «Hoy» muestra lo que el cliente escribió después de la lectura, junto a lo que Claude citó.
--
-- Contrato: docs/architecture/claude-en-los-chats.md. Prueba: supabase/tests/a_new_yes_is_not_a_repeat.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231127000_a_new_yes_is_not_a_repeat.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

-- «Gracias» no acepta nada. «Ya, gracias», un «ok» o un pulgar arriba sí pueden ser un sí: ésos no son sólo gracias.
create function public.chat_only_thanks_internal(p_text text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select public.mail_fold_internal(coalesce(p_text, ''))
           ~ '^\W*((hola|buenas|muchas|muchisimas|mil|super)\W+)*gracia+s+(\W+(por|a)\W+\w+(\W+\w+)?)?\W*$';
$$;
revoke all on function public.chat_only_thanks_internal(text) from public, anon, authenticated, service_role;

-- ¿Son las mismas líneas? Lo mismo en total y alguna palabra en común: una lectura dice «Pastillas y disco» y la
-- siguiente los separa, pero la cadena y las pastillas de $15.000 son dos cosas. Sin líneas en ninguna, sí.
create function public.chat_review_same_lines_internal(p_one jsonb, p_other jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  with words as (
    select distinct side.n, word
      from (values (1, p_one), (2, p_other)) side(n, payload)
     cross join lateral unnest(array[side.payload->'lineas', side.payload->'cambios']) agreed(lines)
     cross join lateral jsonb_array_elements(case when jsonb_typeof(agreed.lines) = 'array' then agreed.lines else '[]'::jsonb end) line
     cross join lateral regexp_split_to_table(public.mail_fold_internal(line.value->>'nombre'), '[^a-z0-9]+') word
     where length(word) >= 4)
  select public.chat_review_lines_delta_internal(p_one) is not distinct from public.chat_review_lines_delta_internal(p_other)
     and (not exists (select 1 from words) or exists (select 1 from words one join words other using (word) where one.n = 1 and other.n = 2));
$$;
revoke all on function public.chat_review_same_lines_internal(jsonb, jsonb) from public, anon, authenticated, service_role;

-- A cuál propuesta de otra lectura repite ésta. Nulo: es otra cosa, o llegó algo nuevo que la sostiene.
create function public.chat_review_repeats_internal(
  p_review public.chat_reviews, p_kind text, p_job_id uuid, p_step text, p_task_kind text, p_payload jsonb, p_evidence uuid[])
returns uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select previous.id
    from public.chat_review_actions previous
    join public.chat_reviews reading on reading.id = previous.review_id and reading.tenant_id = previous.tenant_id
   where previous.tenant_id = p_review.tenant_id and previous.conversation_id = p_review.conversation_id
     and previous.review_id <> p_review.id
     and (p_review.finished_at is null or previous.created_at < p_review.finished_at)
     and previous.kind = p_kind
     and previous.job_id is not distinct from p_job_id
     and previous.payload->>'paso' is not distinct from p_step
     and (p_kind <> 'task' or coalesce(previous.payload->>'tarea_tipo', 'otra') = coalesce(p_task_kind, 'otra'))
     and public.chat_review_same_lines_internal(previous.payload, p_payload)
     and previous.evidence_message_ids && p_evidence
     and not exists (
       select 1 from public.messages message
        where message.tenant_id = p_review.tenant_id and message.id = any (p_evidence)
          and message.message_sequence > reading.to_sequence
          and not public.chat_only_thanks_internal(public.message_said_internal(message.content, message.metadata)))
   order by previous.created_at desc
   limit 1;
$$;
revoke all on function public.chat_review_repeats_internal(public.chat_reviews, text, uuid, text, text, jsonb, uuid[]) from public, anon, authenticated, service_role;

-- ¿Lo recién leído deja atrás a algo que seguía propuesto de otra lectura? Dos tareas sin paso no: pueden pedir dos
-- cosas. Un adicional que es sólo una sospecha tampoco.
create function public.chat_review_supersedes_internal(p_fresh public.chat_review_actions, p_old public.chat_review_actions)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select p_old.state = 'proposed' and p_old.tenant_id = p_fresh.tenant_id and p_old.job_id = p_fresh.job_id
     and p_old.review_id <> p_fresh.review_id
     and case
       when p_fresh.payload->>'tarea_tipo' = 'adicional' then
         p_fresh.confidence <> 'baja' and p_old.payload->>'paso' = 'finish'
         and (select max(message_sequence) from public.messages where tenant_id = p_old.tenant_id and id = any (p_old.evidence_message_ids))
           < (select max(message_sequence) from public.messages where tenant_id = p_fresh.tenant_id and id = any (p_fresh.evidence_message_ids))
       else p_old.kind = p_fresh.kind and p_old.payload->>'paso' is not distinct from p_fresh.payload->>'paso'
         and (p_fresh.kind <> 'task' or p_fresh.payload->>'paso' is not null) end;
$$;
revoke all on function public.chat_review_supersedes_internal(public.chat_review_actions, public.chat_review_actions) from public, anon, authenticated, service_role;

-- Lo último que escribió el cliente después de esa lectura, si dice algo más que gracias.
create function public.chat_review_said_after_internal(p_tenant_id uuid, p_review_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select jsonb_build_object('text', case when length(said.text) > 280 then left(said.text, 279) || '…' else said.text end,
                            'at', message.created_at, 'from_customer', true)
    from public.chat_reviews reading
    join public.messages message on message.tenant_id = reading.tenant_id and message.conversation_id = reading.conversation_id
     and message.message_sequence > reading.to_sequence and message.message_direction = 'inbound'
     and coalesce(message.type, 'text') <> 'system' and not public.chat_after_hours_is_tap_internal(message.metadata)
   cross join lateral (select btrim(regexp_replace(coalesce(public.message_said_internal(message.content, message.metadata), ''), '\s+', ' ', 'g')) as text) said
   where reading.id = p_review_id and reading.tenant_id = p_tenant_id
     and said.text <> '' and not public.chat_only_thanks_internal(said.text)
   order by message.message_sequence desc
   limit 1;
$$;
revoke all on function public.chat_review_said_after_internal(uuid, uuid) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_todo uuid[] := '{}';
begin$old$,
$new$  v_todo uuid[] := '{}';
  v_repeats uuid;
  v_thrown jsonb := '[]'::jsonb;
begin$new$),
  -- Lo que no trae lo mínimo también queda escrito.
  jsonb_build_array(
$old$      v_dropped := v_dropped + 1;
      continue;$old$,
$new$      v_dropped := v_dropped + 1;
      v_thrown := v_thrown || jsonb_strip_nulls(jsonb_build_object('por', 'incompleta', 'tipo', left(v_action->>'tipo', 40),
        'trabajo', nullif(left(btrim(v_action->>'trabajo'), 40), ''), 'cita', nullif(left(btrim(v_action->>'cita'), 300), '')));
      continue;$new$),
  -- La comparación de antes miraba tipo, trabajo, paso y un mensaje en común: sale, y vuelve cuando ya se sabe qué es.
  jsonb_build_array(
$old$    -- Lo mismo, del mismo mensaje y para el mismo trabajo, ya se propuso en
    -- otra revisión: no se repite (ni vuelve lo que alguien deshizo). Un mismo
    -- mensaje puede decir dos cosas: que está lista y que cuesta más.
    if exists (
      select 1
        from public.chat_review_actions previous
       where previous.tenant_id = v_review.tenant_id
         and previous.conversation_id = v_review.conversation_id
         and previous.review_id <> v_review.id
         and previous.kind = v_kind
         and previous.job_id is not distinct from v_job_id
         and previous.payload->>'paso' is not distinct from v_step
         and previous.evidence_message_ids && v_evidence
    ) then
      v_repeated := v_repeated + 1;
      continue;
    end if;

$old$, ''),
  jsonb_build_array(
$old$      when v_action->>'tarea_tipo' = 'pago' then 'pago'
      else 'otra' end;
$old$,
$new$      when v_action->>'tarea_tipo' = 'pago' then 'pago'
      else 'otra' end;

    -- Lo mismo que ya se propuso en otra lectura, y sin un mensaje nuevo detrás: no se repite, ni vuelve lo que
    -- alguien deshizo. Citar la misma oferta no lo hace repetido: el sí que llegó después es otra cosa (20261231127000).
    v_repeats := public.chat_review_repeats_internal(v_review, v_kind, v_job_id, v_step, v_task_kind,
      jsonb_build_object('lineas', v_lines, 'cambios', v_changes), v_evidence);
    if v_repeats is not null then
      v_repeated := v_repeated + 1;
      v_thrown := v_thrown || jsonb_strip_nulls(jsonb_build_object('por', 'repetida', 'tipo', coalesce(v_step, v_task_kind, v_kind),
        'trabajo', nullif(left(btrim(v_action->>'trabajo'), 40), ''), 'cita', left(btrim(v_action->>'cita'), 300), 'repite_a', v_repeats));
      continue;
    end if;
$new$),
  jsonb_build_array(
$old$         and previous.kind = 'task' and previous.state = 'proposed' and previous.payload->>'paso' = 'adjust_quote';
    end if;
$old$,
$new$         and previous.kind = 'task' and previous.state = 'proposed' and previous.payload->>'paso' = 'adjust_quote';
    end if;
    -- Vale lo último que se dijo: terminar una bici a la que después se le agregó algo la facturaría sin eso.
    update public.chat_review_actions previous
       set state = 'skipped', dismissed_at = clock_timestamp(),
           result = previous.result || jsonb_build_object('skip_reason', 'superseded', 'settled', true, 'superseded_by', v_action_id)
      from public.chat_review_actions fresh
     where fresh.id = v_action_id and previous.tenant_id = v_review.tenant_id and previous.job_id = v_job_id
       and previous.state = 'proposed' and public.chat_review_supersedes_internal(fresh, previous);
$new$),
  jsonb_build_array(
$old$                                 'acciones_ya_hechas', v_done),
$old$,
$new$                                 'acciones_ya_hechas', v_done)
           || case when v_thrown <> '[]'::jsonb then jsonb_build_object('botadas', v_thrown) else '{}'::jsonb end,
$new$)));

select pg_temp.patch_function('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    return 'sin_mensaje';
  end if;
$old$,
$new$    return 'sin_mensaje';
  end if;
  -- Una persona ya dijo que no a esto mismo en este trabajo: puede volver, pero preguntando.
  if exists (select 1 from public.chat_review_actions earlier
              where earlier.tenant_id = p_action.tenant_id and earlier.job_id = p_action.job_id and earlier.id <> p_action.id
                and (earlier.state = 'undone' or earlier.dismissed_by is not null)
                and public.claude_act_type_internal(earlier) = v_type) then
    return 'ya_se_deshizo';
  end if;
$new$)));

select pg_temp.patch_function('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$           public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote) as messages
      from public.chat_review_actions action
$old$,
$new$           -- Y lo que el cliente escribió después de esa lectura: puede cambiarlo.
           nullif(coalesce(public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote), '[]'::jsonb)
                    || coalesce(since.item, '[]'::jsonb), '[]'::jsonb) as messages, since.item as said_after
      from public.chat_review_actions action
      cross join lateral (select public.chat_review_said_after_internal(p_tenant_id, action.review_id) as item) since
$new$),
  jsonb_build_array(
$old$             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id) end as said_item,
$old$,
$new$             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id, 'after', said.said_after) end as said_item,
$new$)));

select pg_temp.patch_function('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
$old$,
$new$      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone)
        || coalesce(', y después escribió «' || left(p_data#>>'{said,after,text}', 120) || '»', '') end,
$new$)));

commit;
