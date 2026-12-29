-- Lo que Claude hace solo, tipo por tipo.
--
-- El dueño (2026-12-29): «simplemente cuando se aprueban cosas o lo que sea, ir cambiando los estatus en la
-- tabla de trabajo… los que tú consideres que no necesitan aprobación, que son muy obvios».
--
-- Hasta hoy había un solo interruptor para todo («Actúa solo» o «Sólo propone»): prenderlo soltaba también
-- las tareas, y apagarlo apagaba lo que no fallaba nunca. Además un paso que decía el chat («ya está lista»)
-- quedaba siempre propuesto, por claro que fuera.
--
--   1. Un interruptor por tipo, `company_settings.claude_act_<tipo>` = `on` | `propose`, bajo el de siempre
--      (`chat_review_mode`), que sigue cortando todo. Sin fila, propone.
--   2. Claude lee y la base decide (`claude_act_hold_internal`): la versión exacta del presupuesto que se
--      mandó, una sola bici de ese cliente, nadie escribió mientras leía, nada por cobrar. Si algo no calza,
--      queda propuesto con su razón (`result.would`), y así se mide solo también lo que está apagado.
--   3. El trabajo se mueve por el mismo comando que usa una persona, con la factura detrás
--      (`move_mechanic_job_internal`; `transition_mechanic_job_status_v2` queda como su puerta con sesión).
--   4. Se deshace mientras nadie haya movido el trabajo después. Dos veces deshecho, o una si tocó una factura
--      o le escribió al cliente, y ese tipo vuelve solo a proponer.
--   5. El botón «Lista para retiro» del chat deja el trabajo en Terminado (`job_ready_by_message_internal`).
--      Lo dispara 20261231121000.
--
-- No prende nada: cada tipo se enciende aparte, con su examen.
-- Contrato: docs/architecture/lo-que-claude-hace-solo.md.
-- Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231120000_claude_acts_type_by_type.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.edited_source(p_function regprocedure, p_edits jsonb)
returns text
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'edited_source: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  return v_source;
end;
$$;

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
begin
  execute pg_temp.edited_source(p_function, p_edits);
end;
$$;

-- 1. Un solo camino para mover un trabajo. Es el comando de la app, letra por letra, con el taller por
-- parámetro: quien entra sin sesión (Claude, una regla) pasa por las mismas puertas contables.
do $$
begin
  execute pg_temp.edited_source(
    'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)'::regprocedure,
    jsonb_build_array(
      jsonb_build_array('public.transition_mechanic_job_status_v2(p_job_id uuid, ',
                        'public.move_mechanic_job_internal(p_tenant_id uuid, p_job_id uuid, '),
      jsonb_build_array('p_seen_status_id uuid DEFAULT NULL::uuid)',
                        'p_seen_status_id uuid DEFAULT NULL::uuid, p_step_source text DEFAULT ''boton''::text)'),
      jsonb_build_array('v_tenant_id uuid := public.user_tenant_id();', 'v_tenant_id uuid := p_tenant_id;'),
      jsonb_build_array('case when v_step is null then '''' else ''boton'' end',
                        'case when v_step is null then '''' else coalesce(nullif(btrim(p_step_source), ''''), ''boton'') end'),
      jsonb_build_array('       or v_undo.occurred_at < clock_timestamp() - interval ''10 minutes'' then',
                        '       -- Lo que movió Claude se devuelve mientras nadie haya movido el trabajo después.' || E'\n'
                        || '       or (v_undo.occurred_at < clock_timestamp() - interval ''10 minutes''' || E'\n'
                        || '           and v_undo.step_source is distinct from ''claude'') then')));
end;
$$;

create or replace function public.transition_mechanic_job_status_v2(
  p_job_id uuid,
  p_status_id uuid,
  p_operation_key text,
  p_reason_code text default null,
  p_reason_note text default null,
  p_undoes_transition_id uuid default null,
  p_step text default null,
  p_approval_channel text default null,
  p_seen_status_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  return public.move_mechanic_job_internal(
    public.user_tenant_id(), p_job_id, p_status_id, p_operation_key, p_reason_code, p_reason_note,
    p_undoes_transition_id, p_step, p_approval_channel, p_seen_status_id);
end;
$$;

-- 2. Los tipos y su interruptor.
create function public.claude_act_on_internal(p_tenant_id uuid, p_type text)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select public.chat_review_tenant_mode_internal(p_tenant_id) = 'act'
     and exists (select 1 from public.company_settings setting
                  where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || p_type
                    and lower(btrim(setting.value)) = 'on');
$$;

-- Lo que no está aquí (rebajar, un precio nuevo, no aceptó, falta un repuesto, pausa) lo decide una persona.
create function public.claude_act_type_internal(p_action public.chat_review_actions)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case p_action.kind
           when 'quote_approval' then 'approval'
           when 'deadline' then 'deadline'
           when 'task' then case
             when p_action.payload->>'paso' in ('finish', 'start', 'deliver') then p_action.payload->>'paso'
             when p_action.payload->>'paso' is null and p_action.payload->'cambios' is null then 'task' end
         end;
$$;

-- Los otros trabajos del cliente que siguen en el taller: con uno más ya no se sabe de cuál se habla.
create function public.claude_act_other_open_internal(p_job public.mechanic_jobs, p_codes text[] default null)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (
    select 1 from public.mechanic_jobs other
     where other.tenant_id = p_job.tenant_id and other.customer_id = p_job.customer_id
       and other.id <> p_job.id and other.deleted_at is null
       and case when p_codes is null
             then upper(btrim(coalesce(other.status, ''))) not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO')
             else upper(btrim(coalesce(other.status, ''))) = any (p_codes) end);
$$;

-- Algo de este trabajo que cambia lo que se cobra y todavía nadie decide.
create function public.claude_act_price_open_internal(p_tenant_id uuid, p_job_id uuid, p_except uuid default null)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (
    select 1 from public.chat_review_actions open
     where open.tenant_id = p_tenant_id and open.job_id = p_job_id and open.id is distinct from p_except
       and open.state = 'proposed' and open.kind = 'task' and open.created_at > clock_timestamp() - interval '7 days'
       and (coalesce(nullif(open.payload->'lineas', '[]'::jsonb), nullif(open.payload->'cambios', '[]'::jsonb)) is not null
            or open.payload->>'paso' in ('adjust_quote', 'decline')));
$$;

-- 3. Lo que comprueba la base antes de hacerlo sola. Nulo: se puede. Si no, por qué queda propuesto.
create function public.claude_act_hold_internal(p_action public.chat_review_actions)
returns text
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_type text := public.claude_act_type_internal(p_action);
  v_job public.mechanic_jobs%rowtype;
  v_code text;
  v_said public.messages%rowtype;
  v_read_to bigint;
  v_version public.mechanic_job_quote_versions%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_total numeric;
  v_yes public.mechanic_job_approvals%rowtype;
begin
  if v_type is null then
    return 'la_decide_una_persona';
  elsif v_type = 'task' then
    return null;
  end if;
  if p_action.confidence <> 'alta' and not (v_type = 'deadline' and p_action.confidence = 'media') then
    return 'no_es_seguro';
  end if;
  select * into v_job from public.mechanic_jobs job
   where job.id = p_action.job_id and job.tenant_id = p_action.tenant_id and job.deleted_at is null;
  if not found then
    return 'sin_trabajo';
  end if;
  v_code := upper(btrim(coalesce(v_job.status, '')));
  select * into v_said from public.messages message
   where message.tenant_id = p_action.tenant_id
     and message.id = public.chat_review_quoted_message_internal(
           p_action.tenant_id, p_action.evidence_message_ids, p_action.quote);
  if v_said.id is null then
    return 'sin_mensaje';
  end if;

  -- Alguien siguió escribiendo mientras Claude leía: puede ser el «mejor no».
  select review.to_sequence into v_read_to from public.chat_reviews review
   where review.id = p_action.review_id and review.tenant_id = p_action.tenant_id;
  if exists (
    select 1 from public.messages later
     where later.tenant_id = p_action.tenant_id and later.conversation_id = p_action.conversation_id
       and later.message_sequence > coalesce(v_read_to, v_said.message_sequence)
       and coalesce(later.type, 'text') <> 'system'
       and (later.message_direction = 'inbound'
            or not public.chat_after_hours_is_automatic_internal(later.metadata))) then
    return 'siguieron_escribiendo';
  end if;

  if v_type = 'approval' then
    if not (v_code = any (public.chat_review_waiting_statuses_internal(p_action.tenant_id))) then
      return 'no_esperaba_el_si';
    elsif v_said.message_direction is distinct from 'inbound' then
      return 'no_lo_dijo_el_cliente';
    elsif v_said.type in ('file', 'audio', 'image') then
      return 'no_esta_escrito';
    elsif public.claude_act_other_open_internal(
            v_job, public.chat_review_waiting_statuses_internal(p_action.tenant_id)) then
      return 'otra_bici';
    elsif public.claude_act_price_open_internal(p_action.tenant_id, v_job.id, p_action.id) then
      return 'precio_por_decidir';
    end if;
    v_total := public.workshop_notice_quote_total_internal(v_job);
    if coalesce(v_total, 0) <= 0 then
      return 'sin_precio';
    end if;
    -- El sí vale por lo que el cliente tiene en la mano, línea por línea: un total igual no basta.
    select * into v_version from public.mechanic_job_quote_versions version
     where version.tenant_id = p_action.tenant_id and version.job_id = v_job.id
     order by version.version desc limit 1;
    if found then
      if cardinality(public.quote_version_sends_internal(v_version)) = 0 then
        return 'presupuesto_sin_enviar';
      elsif v_said.created_at < v_version.first_sent_at then
        return 'anterior_al_presupuesto';
      elsif (case when v_version.document is null then v_version.total is distinct from v_total
                  else v_version.content_hash is distinct from public.mechanic_job_quote_content_hash_internal(
                         public.job_quote_compare_internal(p_action.tenant_id, v_job.id)) end) then
        return 'presupuesto_cambio';
      end if;
    -- Sin presupuesto del ERP, el precio lo escribió el taller en el chat, antes del sí.
    elsif not exists (
      select 1 from public.messages told
       where told.tenant_id = p_action.tenant_id and told.conversation_id = p_action.conversation_id
         and told.message_direction = 'outbound' and told.message_sequence < v_said.message_sequence
         and told.created_at > v_job.created_at
         and regexp_replace(coalesce(told.content, ''), '(?<=\d)[.,](?=\d{3})', '', 'g')
               ~ ('(^|\D)' || round(v_total)::bigint || '(\D|$)')) then
      return 'presupuesto_sin_enviar';
    end if;
    return null;
  end if;

  -- De aquí para abajo se habla de «la bici»: con dos en el taller no se sabe cuál.
  if public.claude_act_other_open_internal(v_job)
     or (select count(*) from public.mechanic_job_bikes bike
          where bike.tenant_id = p_action.tenant_id and bike.job_id = v_job.id) > 1 then
    return 'otra_bici';
  end if;

  if v_type = 'deadline' then
    -- Llena la que falta o la que ya venció. Cambiar una que sigue en pie lo decide una persona.
    if v_job.deadline > clock_timestamp()
       and v_job.deadline is distinct from public.chat_review_local_time_internal(p_action.payload->>'plazo') then
      return 'ya_tiene_fecha';
    end if;
    return null;
  end if;

  if v_job.workflow_kind = 'warranty' or v_job.job_type = 'warranty' or coalesce(v_job.is_warranty_job, false) then
    return 'garantia';
  elsif v_said.created_at < clock_timestamp() - interval '24 hours' then
    return 'mensaje_antiguo';
  end if;

  if v_type in ('finish', 'start') then
    if v_said.message_direction is distinct from 'outbound'
       or public.chat_message_class_internal(v_said.metadata) <> 'chat' then
      return 'no_lo_dijo_el_taller';
    elsif v_type = 'start' then
      return case when v_code = any (public.chat_review_waiting_statuses_internal(p_action.tenant_id))
                  then 'espera_el_si' end;
    elsif coalesce(public.workshop_notice_quote_total_internal(v_job), 0) <= 0 then
      return 'sin_precio';
    elsif public.claude_act_price_open_internal(p_action.tenant_id, v_job.id, p_action.id) then
      return 'precio_por_decidir';
    end if;
    -- Terminado factura con el sí. Si ese sí también lo leyó Claude, entre los dos tiene que haber pasado
    -- una persona: dos lecturas no se prueban entre ellas.
    select * into v_yes from public.mechanic_job_approvals approval
     where approval.tenant_id = p_action.tenant_id and approval.job_id = v_job.id and approval.undone_at is null
     order by approval.approved_at desc, approval.created_at desc limit 1;
    if v_yes.id is not null and v_yes.operation_key like 'chat-review:%' and exists (
         select 1 from public.chat_review_actions read
          where read.tenant_id = p_action.tenant_id and 'chat-review:' || read.id::text = v_yes.operation_key
            and read.applied_auto)
       and not exists (
         select 1 from public.mechanic_job_standing_moves moved
          where moved.tenant_id = p_action.tenant_id and moved.job_id = v_job.id
            and moved.occurred_at > v_yes.created_at and moved.actor_user_id is not null) then
      return 'el_si_lo_leyo_claude';
    end if;
    return null;
  end if;

  -- Entregada: estaba lista y no debe nada. Con saldo es una pregunta, no un hecho.
  if v_code <> 'FINALIZADO' then
    return 'no_estaba_lista';
  end if;
  select * into v_invoice from public.sales_invoices invoice
   where invoice.id = v_job.invoice_id and invoice.tenant_id = p_action.tenant_id;
  return case
    when v_invoice.id is null or not public.sales_invoice_is_sale_internal(v_invoice.status, v_invoice.voided_at)
      then 'sin_cobrar'
    when coalesce(v_invoice.balance, 0) > 0 or coalesce(v_invoice.paid_amount, 0) <= 0 then 'debe' end;
end;
$$;

-- Anota si lo habría hecho, esté o no prendido ese tipo, y contesta si se hace.
create function public.claude_act_note_internal(p_action_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_action public.chat_review_actions%rowtype;
  v_type text;
  v_hold text;
begin
  select * into v_action from public.chat_review_actions action where action.id = p_action_id;
  v_type := public.claude_act_type_internal(v_action);
  if v_type is null or v_type = 'task' then
    return v_type is not null and public.claude_act_on_internal(v_action.tenant_id, v_type);
  end if;
  v_hold := public.claude_act_hold_internal(v_action);
  update public.chat_review_actions action
     set result = action.result || jsonb_build_object('would', coalesce(v_hold, 'act'))
   where action.id = v_action.id;
  return v_hold is null and public.claude_act_on_internal(v_action.tenant_id, v_type);
end;
$$;

-- 4. Mover el trabajo. `p_source`: `claude`, lo leyó en un chat; `accion`, salió de lo que hizo una persona.
create function public.claude_move_job_internal(
  p_tenant_id uuid, p_job_id uuid, p_step text, p_source text, p_key text, p_actor uuid default null, p_ref text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_target public.job_statuses%rowtype;
  v_moved jsonb;
  v_signed text;
  -- La firma de cada cambio es de 20261231160000: hasta que esté, queda el usuario en la fila.
  v_signs boolean := p_actor is not null and to_regprocedure('public.change_sign_internal(text,text,text,uuid)') is not null;
begin
  select * into v_job from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = p_tenant_id and job.deleted_at is null;
  select * into v_target from public.job_statuses status
   where status.tenant_id = p_tenant_id and status.is_active
     and upper(btrim(status.code)) = case p_step when 'finish' then 'FINALIZADO' when 'start' then 'EN_CURSO'
                                                 when 'deliver' then 'ENTREGADO' end
   order by status.sort_order limit 1;
  if v_job.id is null or v_target.id is null then
    raise exception 'El trabajo o el estado ya no están.';
  end if;
  if v_signs then
    execute 'select public.change_sign_internal($1, $2, $3, $4)' into v_signed using 'person', 'app', p_ref, p_actor;
  end if;
  v_moved := public.move_mechanic_job_internal(
    p_tenant_id, p_job_id, v_target.id, p_key, p_step => p_step, p_seen_status_id => v_job.status_id, p_step_source => p_source);
  if v_signs then
    execute 'select public.change_sign_back_internal($1)' using v_signed;
  end if;
  if p_actor is not null then
    update public.mechanic_job_status_transitions moved set actor_user_id = p_actor
     where moved.id = (v_moved->>'transition_id')::uuid and moved.tenant_id = p_tenant_id
       and moved.undoes_transition_id is null and moved.actor_user_id is null;
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'job_status', v_job.status, 'moved_to', upper(btrim(v_target.code)), 'moved_to_id', v_target.id, 'moved_to_name', v_target.name,
    'transition_id', v_moved->>'transition_id', 'invoice', v_moved#>>'{invoice,result}', 'invoice_id', v_moved#>>'{invoice,invoice_id}'));
end;
$$;

-- Devolverlo: sólo si es lo último que le pasó y nadie cobró después. Nulo: volvió donde estaba.
create function public.claude_unmove_job_internal(p_tenant_id uuid, p_job_id uuid, p_transition_id uuid, p_key text)
returns text
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_ours public.mechanic_job_status_transitions%rowtype;
begin
  select * into v_ours from public.mechanic_job_status_transitions moved
   where moved.tenant_id = p_tenant_id and moved.job_id = p_job_id
   order by moved.occurred_at desc, moved.created_at desc limit 1;
  if v_ours.id is distinct from p_transition_id or v_ours.from_status_id is null
     or exists (select 1 from public.mechanic_jobs job
                  join public.sales_payments payment on payment.invoice_id = job.invoice_id and payment.tenant_id = job.tenant_id
                 where job.id = p_job_id and job.tenant_id = p_tenant_id and payment.deleted_at is null
                   and payment.created_at > v_ours.occurred_at) then
    return 'estado_cambiado_despues';
  end if;
  perform public.move_mechanic_job_internal(
    p_tenant_id, p_job_id, v_ours.from_status_id, p_key, p_undoes_transition_id => v_ours.id);
  return null;
end;
$$;

-- 5. Lo que hizo solo cada tipo, y si lo devolvieron. Del botón «Lista para retiro» queda la fila del estado.
create function public.claude_act_log_internal(p_tenant_id uuid, p_type text)
returns table(done_at timestamptz, undone boolean, weighs boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select action.applied_at, action.state = 'undone',
         -- Tocó una factura o le mandó algo al cliente.
         coalesce(action.result->>'invoice', '') in ('confirmada', 'facturada') or public.claude_act_type_internal(action) = 'deliver'
    from public.chat_review_actions action
   where p_type <> 'ready_button' and action.tenant_id = p_tenant_id and action.applied_auto
     and public.claude_act_type_internal(action) = p_type
  union all
  select moved.occurred_at,
         exists (select 1 from public.mechanic_job_status_transitions back
                  where back.tenant_id = moved.tenant_id and back.job_id = moved.job_id
                    and (back.undoes_transition_id = moved.id
                         or (back.from_status_id = moved.to_status_id and back.occurred_at > moved.occurred_at
                             and back.occurred_at < moved.occurred_at + interval '24 hours'
                             and back.reason_code in ('error', 'trabajo_pendiente')))),
         coalesce(moved.accounting_gate_result, '') in ('confirmada', 'facturada')
    from public.mechanic_job_status_transitions moved
   where p_type = 'ready_button' and moved.tenant_id = p_tenant_id
     and moved.step = 'finish' and moved.step_source = 'accion';
$$;

-- Dos veces devuelto entre las últimas diez, o una si tocó plata o le escribió al cliente: vuelve a proponer.
create function public.claude_act_rest_internal(p_tenant_id uuid, p_type text)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_since timestamptz;
  v_weight integer;
  v_signs boolean := to_regprocedure('public.change_sign_internal(text,text,text,uuid)') is not null;
  v_signed text;
begin
  select setting.updated_at into v_since from public.company_settings setting
   where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || p_type and lower(btrim(setting.value)) = 'on'
   for update;
  if not found then
    return false;
  end if;
  select coalesce(sum(case when recent.weighs then 2 else 1 end), 0) into v_weight
    from (select log.* from public.claude_act_log_internal(p_tenant_id, p_type) log
           where log.done_at >= v_since order by log.done_at desc limit 10) recent
   where recent.undone;
  if v_weight < 2 then
    return false;
  end if;
  if v_signs then
    execute 'select public.change_sign_internal($1, $2, $3)' into v_signed using 'system', 'rule', 'claude_act_undone_twice';
  end if;
  update public.company_settings setting set value = 'propose', updated_at = clock_timestamp()
   where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || p_type;
  if v_signs then
    execute 'select public.change_sign_back_internal($1)' using v_signed;
  end if;
  insert into public.erp_notifications (tenant_id, type, title, body, route, entity_type, entity_id, severity, data)
  values (p_tenant_id, 'claude_act_rests', 'Claude vuelve a proponer: ' || public.claude_act_name_internal(p_type),
          'Se deshizo. Queda con un toque hasta que lo prendas de nuevo.', '/taller/claude', 'claude_act', gen_random_uuid(),
          'warning', jsonb_build_object('type', p_type));
  return true;
end;
$$;

create function public.claude_act_name_internal(p_type text)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select case p_type when 'ready_button' then '«Lista para retiro»' when 'approval' then 'el sí por escrito' when 'deadline' then 'la fecha acordada'
                     when 'finish' then '«ya está lista»' when 'start' then '«la estoy trabajando»' when 'deliver' then '«ya la retiré»'
                     when 'task' then 'las tareas del chat' else p_type end;
$$;

-- Lo que alguien devolvió a mano, sin tocar «Deshacer», también cuenta.
create function public.claude_acts_follow_internal(p_tenant_id uuid)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_row record;
begin
  for v_row in
    select action.id, public.claude_act_type_internal(action) as type, back.occurred_at, back.actor_user_id
      from public.chat_review_actions action
      join lateral (
        select moved.occurred_at, moved.actor_user_id from public.mechanic_job_status_transitions moved
         where moved.tenant_id = action.tenant_id and moved.job_id = action.job_id
           and moved.occurred_at > action.applied_at and moved.occurred_at < action.applied_at + interval '24 hours'
           and moved.from_status_id::text = action.result->>'moved_to_id'
           and (moved.undoes_transition_id::text = action.result->>'transition_id'
                or moved.to_status_id::text = action.before->>'status_id'
                or moved.reason_code in ('error', 'trabajo_pendiente'))
           and moved.reason_code is distinct from 'pedido_cliente'
         order by moved.occurred_at limit 1) back on true
     where action.tenant_id = p_tenant_id and action.applied_auto and action.state = 'applied'
       and action.result->>'moved_to_id' is not null and action.applied_at > clock_timestamp() - interval '3 days'
  loop
    update public.chat_review_actions action
       set state = 'undone', undone_at = v_row.occurred_at, undone_by = v_row.actor_user_id,
           result = action.result || jsonb_build_object('undo_note', 'lo_devolvieron')
     where action.id = v_row.id;
    perform public.claude_act_rest_internal(p_tenant_id, v_row.type);
  end loop;
  perform public.claude_act_rest_internal(p_tenant_id, 'ready_button');
end;
$$;

-- 6. Aplicar, deshacer y el orden dentro de una revisión.
select pg_temp.patch_function('public.chat_review_apply_action_internal(uuid,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;
$old$,
$new$  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;

  -- Solo, únicamente lo que está prendido y la base no ve nada que lo frene (20261231120000).
  if p_auto and not public.claude_act_note_internal(v_action.id) then
    return 'proposed';
  end if;
$new$),
  jsonb_build_array(
$old$    elsif v_action.kind = 'task' then
$old$,
$new$    elsif p_auto and public.claude_act_type_internal(v_action) in ('finish', 'start', 'deliver') then
      v_before := jsonb_build_object('status', v_job.status, 'status_id', v_job.status_id);
      v_result := public.claude_move_job_internal(v_action.tenant_id, v_job.id, v_action.payload->>'paso', 'claude',
                    'claude-act:' || v_action.id::text)
        || jsonb_build_object('closed_reason', 'already_moved', 'closed_at', clock_timestamp());

    elsif v_action.kind = 'task' then
$new$)));

select pg_temp.patch_function('public.chat_review_undo_action_internal(uuid,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  elsif v_action.kind = 'task' then
    select * into v_task
$old$,
$new$  elsif v_action.kind = 'task' and v_action.result->>'transition_id' is not null then
    v_note := public.claude_unmove_job_internal(v_action.tenant_id, v_action.job_id,
                (v_action.result->>'transition_id')::uuid, 'claude-act-undo:' || v_action.id::text);

  elsif v_action.kind = 'task' then
    select * into v_task
$new$),
  jsonb_build_array(
$old$           || jsonb_strip_nulls(jsonb_build_object('undo_note', v_note))
   where action.id = v_action.id;
$old$,
$new$           || jsonb_strip_nulls(jsonb_build_object('undo_note', v_note))
   where action.id = v_action.id;
  if v_action.applied_auto then
    perform public.claude_act_rest_internal(v_action.tenant_id, public.claude_act_type_internal(v_action));
  end if;
$new$)));

-- Se aplica con toda la lectura a la vista: el precio nuevo que Claude dijo después frena el término que dijo antes.
select pg_temp.patch_function('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($old$  v_done integer := 0;
$old$, $new$  v_done integer := 0;
  v_todo uuid[] := '{}';
$new$),
  jsonb_build_array(
$old$    if v_state = 'skipped' then
      v_done := v_done + 1;
    elsif v_review.mode = 'act' then
      v_state := public.chat_review_apply_action_internal(
        v_action_id, null, true);
      if v_state = 'applied' then
        v_applied := v_applied + 1;
      elsif v_state = 'skipped' then
        v_done := v_done + 1;
      end if;
    end if;
  end loop;
$old$,
$new$    if v_state = 'skipped' then
      v_done := v_done + 1;
    else
      v_todo := v_todo || v_action_id;
    end if;
  end loop;

  foreach v_action_id in array v_todo
  loop
    if v_review.mode = 'act' then
      v_state := public.chat_review_apply_action_internal(
        v_action_id, null, true);
      if v_state = 'applied' then
        v_applied := v_applied + 1;
      elsif v_state = 'skipped' then
        v_done := v_done + 1;
      end if;
    else
      perform public.claude_act_note_internal(v_action_id);
    end if;
  end loop;
$new$)));

-- Cada vuelta de la agenda mira si alguien devolvió algo.
select pg_temp.patch_function('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    perform public.chat_review_settle_internal(pending.tenant_id)
       from ($old$,
$new$    perform public.chat_review_settle_internal(pending.tenant_id), public.claude_acts_follow_internal(pending.tenant_id)
       from ($new$)));

-- 7. La campana suena sólo por el sí de un cliente: es lo que pone a alguien a trabajar. Lo demás está en
-- «Automático», y lo que queda por decidir, en «Hoy».
select pg_temp.patch_function('public.chat_review_notify_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$     and action.state in ('applied', 'proposed', 'failed');
$old$,
$new$     and action.state = 'applied' and action.kind = 'quote_approval';
$new$)));

-- 8. Lo que se lee de él.
create function public.claude_act_title_internal(p_action public.chat_review_actions)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select case public.claude_act_type_internal(p_action)
           when 'approval' then concat_ws(' · ', who.name, 'aprobó' || coalesce(' ' || public.chat_review_money_internal((p_action.result->>'total')::numeric), '')
                                                          || coalesce(', a ' || (p_action.result->>'moved_to_name'), ''))
           when 'deadline' then concat_ws(' · ', who.name, 'entrega ' || public.chat_review_when_internal((p_action.result->>'deadline')::timestamptz))
           when 'task' then p_action.payload->>'tarea_titulo'
           else concat_ws(' · ', who.name, coalesce('a ' || (p_action.result->>'moved_to_name'), p_action.payload->>'tarea_titulo')) end
    from (select (select coalesce(nullif(split_part(btrim(customer.name), ' ', 1), ''), job.job_number)
                    from public.mechanic_jobs job left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
                   where job.id = p_action.job_id and job.tenant_id = p_action.tenant_id) as name) who;
$$;

create function public.claude_acts_json_internal(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'type', types.type,
           'on', exists (select 1 from public.company_settings setting
                          where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || types.type and lower(btrim(setting.value)) = 'on'),
           'done', done.n, 'undone', nullif(done.undone, 0), 'last_at', done.last_at,
           -- Apagado: lo que habría hecho, y cuántas veces la persona hizo justo eso.
           'would', nullif(would.n, 0), 'would_right', nullif(would.fine, 0))) order by types.ord)
    from (values ('ready_button', 1), ('approval', 2), ('deadline', 3), ('start', 4), ('finish', 5), ('deliver', 6)) types(type, ord)
    left join lateral (
      select count(*)::integer as n, count(*) filter (where log.undone)::integer as undone, max(log.done_at) as last_at
        from public.claude_act_log_internal(p_tenant_id, types.type) log
       where log.done_at > clock_timestamp() - interval '90 days') done on true
    left join lateral (
      select count(*)::integer as n,
             count(*) filter (where (action.state = 'applied' and not action.applied_auto)
                                 or action.result->>'skip_reason' in ('already_moved', 'already_started', 'already_approved', 'same_deadline'))::integer as fine
        from public.chat_review_actions action
       where action.tenant_id = p_tenant_id and action.result->>'would' = 'act' and not action.applied_auto
         and public.claude_act_type_internal(action) = types.type
         and action.created_at > clock_timestamp() - interval '90 days') would on true;
$$;

select pg_temp.patch_function('public.chat_review_overview_v1(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($old$    'failure', v_failure,
$old$, $new$    'failure', v_failure,
    'acts', public.claude_acts_json_internal(p_tenant_id),
$new$)));

create function public.claude_act_set_v1(p_tenant_id uuid, p_type text, p_on boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  if not public.can_edit_tenant_settings(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  if p_on is null or p_type is null or p_type not in ('ready_button', 'approval', 'deadline', 'start', 'finish', 'deliver', 'task') then
    raise exception 'claude_act_invalid_type' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (p_tenant_id, 'claude_act_' || p_type, case when p_on then 'on' else 'propose' end, clock_timestamp())
  on conflict (tenant_id, key) do update set value = excluded.value, updated_at = excluded.updated_at
   where public.company_settings.value is distinct from excluded.value;
  return public.chat_review_overview_v1(p_tenant_id);
end;
$$;

-- 9. «Lista para retiro», el botón del chat: quien lo aprieta está diciendo que terminó. No hay nada que leer.
-- Contesta qué hizo; si no lo hace, por qué, y el trabajo se queda donde está.
create function public.job_ready_by_message_internal(p_message_id uuid)
returns text
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_message public.messages%rowtype;
  v_customer uuid;
  v_job public.mechanic_jobs%rowtype;
begin
  select * into v_message from public.messages message
   where message.id = p_message_id and message.message_direction = 'outbound' and message.sender_id is not null
     and public.chat_message_class_internal(message.metadata) in ('chat', 'elsewhere')
     and message.metadata->>'template_name' = coalesce((
           select nullif(btrim(setting.value), '') from public.company_settings setting
            where setting.tenant_id = message.tenant_id and setting.key = 'whatsapp_ready_pickup_template_name'), 'bicicleta_lista_retiro');
  if not found then
    return 'no_es_ese_aviso';
  elsif not public.claude_act_on_internal(v_message.tenant_id, 'ready_button') then
    return 'apagado';
  end if;
  select binding.customer_id into v_customer from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_message.tenant_id and binding.conversation_id = v_message.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last limit 1;
  select job.* into v_job from public.mechanic_jobs job
   where job.tenant_id = v_message.tenant_id and job.customer_id = v_customer and job.deleted_at is null
     and upper(btrim(coalesce(job.status, ''))) not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO')
   order by job.created_at desc limit 1;
  if not found then
    return 'sin_trabajo';
  elsif public.claude_act_other_open_internal(v_job)
     or (select count(*) from public.mechanic_job_bikes bike
          where bike.tenant_id = v_job.tenant_id and bike.job_id = v_job.id) > 1 then
    return 'otra_bici';
  elsif public.chat_review_job_phase_internal(v_job) = 'complete' then
    return 'ya_estaba';
  elsif v_job.workflow_kind in ('warranty', 'sale') or v_job.job_type = 'warranty' or coalesce(v_job.is_warranty_job, false) then
    return 'garantia';
  elsif coalesce(public.workshop_notice_quote_total_internal(v_job), 0) <= 0 then
    return 'sin_precio';
  elsif public.claude_act_price_open_internal(v_job.tenant_id, v_job.id) then
    return 'precio_por_decidir';
  end if;
  perform public.claude_move_job_internal(
    v_job.tenant_id, v_job.id, 'finish', 'accion', 'lista-para-retiro:' || v_message.id::text, v_message.sender_id, v_message.id::text);
  return 'terminado';
end;
$$;

-- El aviso automático de «lista» no sale si el taller ya se lo escribió: con su plantilla o, desde hoy, con sus
-- palabras, que es de donde Claude sacó que estaba lista.
select pg_temp.patch_function('public.workshop_notice_told_by_person_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$     and m.metadata->>'template_name' = 'bicicleta_lista_retiro'
$old$,
$new$     and (m.metadata->>'template_name' = 'bicicleta_lista_retiro'
          or exists (
            select 1 from public.chat_review_actions told
             where told.tenant_id = v_notice.tenant_id and told.job_id = v_job.id
               and told.state = 'applied' and told.applied_auto and told.payload->>'paso' = 'finish'
               and told.applied_at >= v_notice.source_at - interval '1 minute'
               and m.id = public.chat_review_quoted_message_internal(told.tenant_id, told.evidence_message_ids, told.quote)))
$new$),
  jsonb_build_array(
$old$         template_name = 'bicicleta_lista_retiro',
$old$,
$new$         template_name = v_message.metadata->>'template_name',
$new$)));

revoke all on function public.move_mechanic_job_internal(uuid, uuid, uuid, text, text, text, uuid, text, text, uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_on_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_type_internal(public.chat_review_actions) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_other_open_internal(public.mechanic_jobs, text[]) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_price_open_internal(uuid, uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_hold_internal(public.chat_review_actions) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_note_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.claude_move_job_internal(uuid, uuid, text, text, text, uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.claude_unmove_job_internal(uuid, uuid, uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_log_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_rest_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_name_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.claude_acts_follow_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_title_internal(public.chat_review_actions) from public, anon, authenticated, service_role;
revoke all on function public.claude_acts_json_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_ready_by_message_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.claude_act_set_v1(uuid, text, boolean) from public, anon, authenticated, service_role;
grant execute on function public.claude_act_set_v1(uuid, text, boolean) to authenticated;

commit;
