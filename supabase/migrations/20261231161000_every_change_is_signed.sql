-- Cada cambio queda firmado por la base: una persona, Claude, el cliente, el proveedor o una regla.
--
-- La base guarda muchas historias (del trabajo, de sus estados, de una tarea, de un pedido, de la plata), y cada
-- una firmaba a su manera o no firmaba. Un cambio sin usuario podía ser Claude, el cliente apretando su botón, un
-- reloj o una función: quedaban iguales.
--
-- Ahora la base contesta quién hace el cambio en esa transacción (`change_actor_internal`), en este orden:
--   1. una firma puesta a mano para esa parte (`change_sign_internal`), donde la base no puede saberlo;
--   2. la puerta: PostgREST deja en cada pedido por dónde entró (`request.path`). `finish_chat_review` es Claude
--      leyendo un chat; `apply_whatsapp_job_action`, el botón del cliente. Una sola lista: `change_door_internal`;
--   3. la persona: su cuenta, con el nombre que tenía;
--   4. nadie: un reloj, una función del servidor o un arreglo hecho por SQL.
--
-- Lo escribe un disparador (`sign_change`) en la columna `change_actor` de cada historia, así que firma también lo
-- que se inserte mañana, sin tocar ninguna función. Nadie más la escribe: ni la app, ni quien inserte directo. Una
-- recuperación trae las firmas que el respaldo tenía. Las filas de antes quedan sin firma: no se inventa autor.
--
-- `change_actor`: {kind, source, user_id, name, on, ref, door, auto, depth, tx}
--   kind    person · claude · customer · supplier · system
--   source  person: app · proposal · assistant; claude: chat · supplier_chat · review · after_hours · sheet ·
--           maintenance; customer: whatsapp · link · web · account; supplier: portal; system: rule · clock · bank ·
--           function · sql
--   on      desde qué aparato escribió una persona: macos, android, ios, web, web_phone (lo dice la propia app en su
--           cabecera). Un teléfono es de su dueño; el computador del taller lo usan todos con la misma cuenta
--   door    la función por la que entró, cuando la lista no la conoce: se muestra sin firma y dice qué falta anotar
--   auto    se movió solo, como consecuencia de otra cosa que hizo ese mismo autor
--   depth   el cambio lo hizo otro disparador
--   tx      la operación: lo que se hizo de una vez se lee junto
--
-- Una firma que falla deja la fila sin firma; nunca detiene el cambio. Con `change_sign_mode` en `off`
-- (company_settings) no se firma nada.
--
-- Contrato: docs/architecture/quien-hizo-cada-cambio.md. Prueba: supabase/tests/every_change_is_signed.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231161000_every_change_is_signed.sql

begin;

set local lock_timeout = '3s';

-- 1. Por dónde entró.
create or replace function public.change_door_internal(p_door text)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select (case
    -- Claude leyó algo y lo decidió.
    when p_door = 'finish_chat_review' then '{"kind": "claude", "source": "chat"}'
    when p_door = 'finish_supplier_chat_read' then '{"kind": "claude", "source": "supplier_chat"}'
    when p_door = 'finish_agent_open_check' then '{"kind": "claude", "source": "review"}'
    when p_door in ('finish_chat_after_hours', 'chat_after_hours_delivered') then '{"kind": "claude", "source": "after_hours"}'
    when p_door = 'product_sheet_read_finish_v1' then '{"kind": "claude", "source": "sheet"}'
    -- El cliente, sin nadie del taller entremedio.
    when p_door = 'apply_whatsapp_job_action' then '{"kind": "customer", "source": "whatsapp"}'
    when p_door = 'sign_job_reception_by_link_v1' then '{"kind": "customer", "source": "link"}'
    when p_door in ('accept_public_customer_quote_v1', 'respond_public_customer_quote_v1', 'request_public_customer_quote_v1',
                    'create_public_online_order', 'create_public_online_order_with_access',
                    'process_mercadopago_payment_observation') then '{"kind": "customer", "source": "web"}'
    -- Una persona que aceptó algo que propuso Claude, o que se lo pidió al asistente y confirmó.
    when p_door = 'chat_review_action_command_v1' then '{"kind": "person", "source": "proposal"}'
    when p_door in ('assistant_apply_approval_v2', 'assistant_apply_task_approval_v1',
                    'assistant_apply_problem_report_approval_v1') then '{"kind": "person", "source": "assistant"}'
    -- Lo que dice el portal del proveedor.
    when p_door in ('store_aliexpress_reading', 'record_supplier_portal_orders_v1') then '{"kind": "supplier", "source": "portal"}'
    -- El banco avisó.
    when p_door in ('finish_online_transfer_receipt_v1', 'apply_bank_autopilot_v1') then '{"kind": "system", "source": "bank"}'
    -- Una regla fija.
    when p_door in ('claim_workshop_customer_notices_v1', 'complete_workshop_customer_notice_v1',
                    'process_workshop_customer_notices_v1', 'customer_quote_orders_check_arrivals_v1') then '{"kind": "system", "source": "rule"}'
    -- Un respaldo trae las firmas que tenía.
    when p_door like 'restore\_%' then '{"kind": "none"}'
  end)::jsonb
$$;

-- Desde qué aparato: `x-client-info: supabase-flutter/2.18.3; platform=macOS; …`. En el navegador la app no lo sabe y
-- lo dice el navegador.
create or replace function public.change_device_internal(p_headers jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select coalesce(
    lower(substring(p_headers->>'x-client-info' from 'platform=([A-Za-z]+)')),
    case when p_headers->>'user-agent' ~* '(iphone|ipad|android)' then 'web_phone'
         when p_headers->>'user-agent' ~* 'mozilla' then 'web' end)
$$;

-- 2. Quién está haciendo el cambio, en esta transacción.
create or replace function public.change_actor_internal()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_door text;
  v_claims jsonb;
  v_actor jsonb;
  v_signed boolean;
  v_app text;
  v_user uuid;
  v_tenant uuid;
  v_unknown boolean := false;
begin
  -- Se leen aquí y no arriba: lo que falla en las declaraciones no lo atrapa el `exception` de abajo.
  v_door := nullif(regexp_replace(coalesce(current_setting('request.path', true), ''), '^.*/', ''), '');
  v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  v_actor := nullif(current_setting('vinabike.change_actor', true), '')::jsonb;
  v_signed := v_actor is not null;
  v_app := coalesce(current_setting('application_name', true), '');
  v_actor := coalesce(v_actor, public.change_door_internal(v_door));
  if v_actor->>'kind' = 'none' then
    return null;
  end if;

  -- Un permiso de verdad trae su vencimiento. El que una función de la base se presta para poder escribir, no: ese
  -- permiso es de la persona y el cambio no lo es.
  v_user := nullif(v_actor->>'user_id', '')::uuid;
  if v_user is null and not v_signed and v_claims ? 'exp' then
    v_user := nullif(v_claims->>'sub', '')::uuid;
  elsif v_user is null and v_signed and v_actor->>'kind' = 'person' and v_claims ? 'exp' then
    v_user := nullif(v_claims->>'sub', '')::uuid;
  end if;

  if v_actor is null then
    if v_user is not null then
      v_actor := '{"kind": "person", "source": "app"}'::jsonb;
    elsif nullif(v_claims->>'sub', '') is not null then
      v_actor := '{"kind": "system", "source": "rule"}'::jsonb;
    elsif v_door is not null or v_claims->>'role' is not null then
      v_actor := '{"kind": "system", "source": "function"}'::jsonb;
      v_unknown := true;
    elsif v_app like 'pg_cron%' or host(inet_client_addr()) in ('127.0.0.1', '::1') then
      v_actor := '{"kind": "system", "source": "clock"}'::jsonb;
    elsif v_app = 'Supavisor' then
      -- Los guiones del repositorio, que sólo corre Claude.
      v_actor := '{"kind": "claude", "source": "maintenance"}'::jsonb;
    else
      v_actor := '{"kind": "system", "source": "sql"}'::jsonb;
    end if;
  end if;

  if v_actor->>'kind' = 'person' then
    if v_user is null then
      v_actor := '{"kind": "system", "source": "function"}'::jsonb;
      v_unknown := true;
    else
      if not v_signed then
        v_actor := v_actor || jsonb_build_object('on',
          public.change_device_internal(nullif(current_setting('request.headers', true), '')::jsonb));
      end if;
      select coalesce(
        (select p.tenant_id from public.user_profiles p where p.user_id = v_user order by p.is_active desc nulls last limit 1),
        (select w.tenant_id from public.employee_portal_accounts w where w.auth_user_id = v_user order by w.is_active desc nulls last limit 1))
        into v_tenant;
      if v_tenant is not null then
        v_actor := v_actor || jsonb_build_object('user_id', v_user, 'name', public.erp_actor_display_name(v_user, v_tenant));
      elsif exists (select 1 from public.customers c where c.auth_user_id = v_user) then
        -- Con su cuenta de la tienda. Su nombre ya está en la cosa que cambió.
        v_actor := '{"kind": "customer", "source": "account"}'::jsonb;
      else
        v_actor := v_actor || jsonb_build_object('user_id', v_user);
      end if;
    end if;
  end if;

  return jsonb_strip_nulls(v_actor || jsonb_build_object(
    'door', case when v_unknown then v_door end,
    'auto', case when current_setting('vinabike.job_step_source', true) = 'accion' then true end,
    'tx', pg_current_xact_id()::text));
exception when others then
  return null;
end;
$$;

-- 3. Firmar a mano una parte, donde la base no puede saberlo. Devuelve la firma que había, para reponerla.
create or replace function public.change_sign_internal(
  p_kind text, p_source text default null, p_ref text default null, p_user_id uuid default null)
returns text
language plpgsql
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_before text := coalesce(current_setting('vinabike.change_actor', true), '');
begin
  if p_kind is null or p_kind not in ('person', 'claude', 'customer', 'supplier', 'system') then
    raise warning 'change_sign_internal: «%» no es un autor', p_kind;
    return v_before;
  end if;
  perform set_config('vinabike.change_actor', jsonb_strip_nulls(jsonb_build_object(
    'kind', p_kind, 'source', nullif(btrim(p_source), ''), 'ref', left(nullif(btrim(p_ref), ''), 200),
    'user_id', p_user_id))::text, true);
  return v_before;
end;
$$;

create or replace function public.change_sign_back_internal(p_previous text)
returns void
language sql
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select set_config('vinabike.change_actor', coalesce(p_previous, ''), true)
$$;

-- 4. El disparador de cada historia.
create or replace function public.sign_change()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  if tg_op = 'UPDATE' then
    -- Una firma no se reescribe.
    new.change_actor := old.change_actor;
    return new;
  end if;
  new.change_actor := null;
  begin
    -- El interruptor: `change_sign_mode` en `off` deja de firmar, sin migración.
    if not exists (select 1 from public.company_settings s
                    where s.tenant_id = new.tenant_id and s.key = 'change_sign_mode' and s.value = 'off') then
      new.change_actor := public.change_actor_internal();
      -- 1 es este mismo disparador; 2, el que anota la historia; de ahí para arriba, el cambio lo hizo otro.
      if pg_trigger_depth() > 2 then
        new.change_actor := new.change_actor || jsonb_build_object('depth', pg_trigger_depth() - 1);
      end if;
    end if;
  exception when others then
    new.change_actor := null;
  end;
  return new;
end;
$$;

revoke all on function public.change_door_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.change_device_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.change_actor_internal() from public, anon, authenticated, service_role;
revoke all on function public.change_sign_internal(text, text, text, uuid) from public, anon, authenticated, service_role;
revoke all on function public.change_sign_back_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.sign_change() from public, anon, authenticated, service_role;

-- 5. Las historias. La columna entra vacía: lo de antes queda sin firma.
do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'mechanic_job_timeline', 'mechanic_job_status_transitions', 'mechanic_job_approvals', 'mechanic_job_declined_items',
    'mechanic_job_delivery_events', 'mechanic_job_mode_events', 'mechanic_job_quote_versions', 'smart_task_events',
    'supplier_order_events', 'inventory_accounting_operations', 'product_price_changes', 'workshop_customer_notices',
    'chat_review_actions', 'supplier_dues', 'bike_events']
  loop
    execute format('alter table public.%I add column if not exists change_actor jsonb', v_table);
    execute format('comment on column public.%I.change_actor is %L', v_table,
      'Quién hizo este cambio: lo pone la base (sign_change), nadie más. Vacío: es de antes, o no se sabe.');
    execute format('drop trigger if exists zz_sign_change on public.%I', v_table);
    execute format(
      'create trigger zz_sign_change before insert or update of change_actor on public.%1$I for each row '
      || 'when (not public.workshop_restore_effect_suppressed(''public.%1$I''::regclass, ''zz_sign_change''::name)) '
      || 'execute function public.sign_change()', v_table);
  end loop;
end $$;

-- 6. El presupuesto que sale por WhatsApp lo anota una función del servidor: lo mandó quien escribió el mensaje.
do $$
declare
  v_source text := pg_get_functiondef('public.mark_whatsapp_conversation_quote_sent(uuid,uuid,uuid,text,jsonb)'::regprocedure);
  v_old text := '  v_operation_key := ''whatsapp-quote-sent:'' || p_external_message_id;';
  v_new text := '  perform public.change_sign_internal(''person'', ''app'', p_message_id::text,
    (select message.sender_id from public.messages message where message.id = p_message_id));
  v_operation_key := ''whatsapp-quote-sent:'' || p_external_message_id;';
begin
  if position('change_sign_internal' in v_source) = 0 then
    if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then
      raise exception 'mark_whatsapp_conversation_quote_sent cambió: revisar dónde se firma';
    end if;
    execute replace(v_source, v_old, v_new);
  end if;
end $$;

commit;
