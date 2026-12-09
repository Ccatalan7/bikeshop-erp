-- R-33 · Funciones con privilegios abiertas a cualquiera (2026-12-09).
--
-- Postgres le da EXECUTE a PUBLIC (y por ahí a `anon`) a toda función nueva.
-- El endurecimiento de julio (20260726020000) quiso cerrarlo con
-- `alter default privileges in schema public revoke execute on functions
-- from public`, pero un default por esquema no puede restar lo que da el
-- default global: no hizo nada, y cada función nueva siguió naciendo para
-- PUBLIC. Once funciones con privilegios (SECURITY DEFINER) quedaron así
-- porque su migración no lo quitó a mano:
-- - ocho de disparador, que Postgres no deja llamar fuera de un disparador;
-- - la búsqueda de compras del asistente con período (20260821500000), que
--   pide su capacidad por dentro;
-- - la búsqueda en portales de proveedor de 13 argumentos, que pide un
--   taller por dentro;
-- - la envoltura de herramientas del asistente, que sólo arma un JSON.
-- Ninguna entregó datos. Quedan como sus hermanas: las de disparador sin
-- usuarios, las dos búsquedas sólo para el ERP y la envoltura sólo para el
-- dueño de la base.
--
-- Cerrar el default global rompe 18 suites cuyas funciones de ayuda corren
-- como usuario (medido en la copia el mismo día), así que la guardia va en
-- el despliegue: deploy_migration.sh lee scripts/db/deploy_invariants.sql
-- después de cada migración, antes del sello, y no sella si una función con
-- privilegios quedó para PUBLIC.
--
-- Además, lo que las suites de permisos marcan y no tiene usuario:
-- - 34 funciones de proveedores leían el rol con `auth.jwt()->>'role'`;
--   ahora con `auth.role()`, que lee el mismo claim (nadie en la base deja
--   uno distinto del otro). La suite prohíbe leer el JWT a mano en una
--   función con privilegios que un usuario puede llamar, para que una
--   autorización por `user_metadata` no pase inadvertida.
-- - El despacho de avisos por WhatsApp firma como quien pidió el aviso y
--   ahora devuelve la sesión como la encontró; antes la dejaba sin firma y
--   `send_job_quote_v1` tenía que reponerla. Para la pasada de cada minuto
--   es lo mismo: no trae sesión.
-- - `anon` deja de tener permisos sobre la vista `products_with_sets`
--   (costo y proveedor), que igual no podía leer: la vista es
--   `security_invoker` y `anon` no lee `products`.
-- - `assistant_preferences` fuerza RLS como las otras ocho tablas del
--   asistente; quien la usa (las funciones del asistente y service_role)
--   pasa por encima de RLS.
-- - Los dos disparadores de la proyección de contexto de mensajería dejan de
--   estar concedidos a service_role, como sus tres hermanas.
--
-- Reverso exacto:
-- supabase/manual_checks/recovery/rollback_20261209010000_privileged_functions_closed_to_public.sql

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Lo que se reescribe tiene que ser lo que se revisó.
do $reviewed$
begin
  if md5(pg_get_functiondef('public.send_job_quote_v1(uuid,uuid)'::regprocedure))
     is distinct from 'ae2124bc852d40e69154728916ea7df1' then
    raise exception 'send_job_quote_v1 cambió desde que se revisó (R-33)';
  end if;
  if md5(pg_get_functiondef(
       'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)'::regprocedure))
     is distinct from '712a6785dfb9f259665e6529d1e0218f' then
    raise exception 'workshop_notice_dispatch_whatsapp_internal cambió desde que se revisó (R-33)';
  end if;
end $reviewed$;

-- Las ocho de disparador: nadie las llama, sólo sus disparadores (Postgres no
-- revisa EXECUTE al dispararlas).
revoke all on function public.assign_online_shipping_tier_zone()
  from public, anon, authenticated;
revoke all on function public.conversations_relink_supplier_contact()
  from public, anon, authenticated;
revoke all on function public.handle_purchase_item()
  from public, anon, authenticated;
revoke all on function public.mirror_product_spec_into_facts_internal_v1()
  from public, anon, authenticated;
revoke all on function public.prevent_overlapping_online_shipping_zones()
  from public, anon, authenticated;
revoke all on function public.supplier_contacts_link_bindings()
  from public, anon, authenticated;
revoke all on function public.supplier_contacts_project_primary()
  from public, anon, authenticated;
revoke all on function public.whatsapp_bindings_link_supplier_contact()
  from public, anon, authenticated;
-- Los dos disparadores que cuidan la proyección de contexto de mensajería
-- quedaron con service_role; sus tres hermanas no tienen a nadie
-- (messaging_context_projection).
revoke all on function public.enforce_conversation_context_projection_at_commit()
  from service_role;
revoke all on function public.enforce_messaging_context_projection_audit_immutable()
  from service_role;

-- Las herramientas del asistente las llama el JWT de quien pregunta, nunca
-- service_role, como las otras once.
revoke all on function public.assistant_search_purchase_invoices_v1(text, integer, text)
  from public, anon, authenticated, service_role;
grant execute on function public.assistant_search_purchase_invoices_v1(text, integer, text)
  to authenticated;

-- La envoltura sólo la llaman otras funciones del asistente, con privilegios.
revoke all on function public.assistant_tool_envelope_internal_v1(uuid, jsonb, boolean, integer)
  from public, anon, authenticated, service_role;

-- La búsqueda en portales la llama el ERP, como sus dos versiones anteriores.
revoke all on function public.record_supplier_need_portal_search_v1(
  uuid, uuid, text, text, text, jsonb, jsonb, jsonb, bigint, bigint, uuid, text, text)
  from public, anon, authenticated, service_role;
grant execute on function public.record_supplier_need_portal_search_v1(
  uuid, uuid, text, text, text, jsonb, jsonb, jsonb, bigint, bigint, uuid, text, text)
  to authenticated;

revoke all on public.products_with_sets from anon;

alter table public.assistant_preferences force row level security;

-- El rol del que llama, por su lector: un solo cambio en cada cuerpo vivo.
do $role_reads$
declare
  v_signature regprocedure;
  v_before text;
  v_read constant text := $re$coalesce\(auth\.jwt\(\)\s*->>\s*'role',\s*auth\.role\(\),\s*''\)$re$;
begin
  foreach v_signature in array array[
    'public.append_supplier_accounting_evidence(uuid,uuid,jsonb)',
    'public.append_supplier_accounting_policy_version(uuid,uuid,date,jsonb,jsonb)',
    'public.append_supplier_engagement_version(uuid,uuid,date,jsonb)',
    'public.brand_directory_v1(uuid)',
    'public.brand_page_v1(uuid,uuid)',
    'public.brand_suppliers_v1(uuid,uuid)',
    'public.create_supplier_accounting_policy(uuid,uuid,jsonb,jsonb,jsonb)',
    'public.create_supplier_engagement(uuid,uuid,jsonb,jsonb)',
    'public.get_supplier_credential_status(uuid,uuid)',
    'public.get_supplier_credential_v2(uuid,uuid,text,text)',
    'public.get_supplier_foundation_reset_preflight(uuid)',
    'public.has_supplier_credential_reference(uuid,uuid)',
    'public.has_supplier_portal_credential(uuid,uuid)',
    'public.redact_supplier_passwords_from_backups(uuid,uuid[],boolean)',
    'public.remove_supplier_brand_v1(uuid,uuid,uuid)',
    'public.review_supplier_classification_candidate(uuid,uuid,text,text,text)',
    'public.save_supplier_brand_v1(uuid,uuid,uuid,boolean)',
    'public.save_supplier_contact(uuid,uuid,uuid,timestamp with time zone,uuid,jsonb)',
    'public.save_supplier_relationship_profile(uuid,uuid,timestamp with time zone,jsonb,jsonb,jsonb,jsonb)',
    'public.set_supplier_contact_status(uuid,uuid,uuid,timestamp with time zone,uuid,boolean)',
    'public.set_supplier_order_send_time_v1(uuid,uuid,text)',
    'public.supplier_brand_index_v1(uuid)',
    'public.supplier_brands_v1(uuid,uuid)',
    'public.supplier_order_send_settings_v1(uuid,uuid)',
    'public.tenant_business_date(uuid,timestamp with time zone)',
    'public.update_supplier_accounting_policy_shell(uuid,uuid,timestamp with time zone,jsonb)',
    'public.update_supplier_credential_origin_v1(uuid,uuid,text,text,uuid,timestamp with time zone,text,boolean)',
    'public.update_supplier_engagement_shell(uuid,uuid,timestamp with time zone,jsonb)',
    'public.update_supplier_image_url(uuid,uuid,text)',
    'public.update_supplier_is_also_brand(uuid,uuid,boolean)',
    'public.update_supplier_ocr_template(uuid,uuid,timestamp with time zone,uuid,jsonb)',
    'public.update_supplier_sales_rep(uuid,uuid,timestamp with time zone,uuid,jsonb)',
    'public.upsert_supplier_classification_definition_v2(uuid,text,jsonb,uuid,timestamp with time zone)',
    'public.upsert_supplier_credential_v2(uuid,uuid,text,text,uuid,timestamp with time zone,uuid,text,text,text,text,boolean,boolean)'
  ]::regprocedure[] loop
    v_before := pg_get_functiondef(v_signature);
    if (select count(*) from regexp_matches(v_before, v_read, 'g')) <> 1
       or length(v_before) - length(replace(v_before, 'auth.jwt()', '')) <> length('auth.jwt()') then
      raise exception '% no tiene exactamente la lectura del rol revisada (R-33)', v_signature;
    end if;
    execute regexp_replace(v_before, v_read, $to$coalesce(auth.role(), '')$to$);
  end loop;
end $role_reads$;

-- Quien cambia la sesión la devuelve como la encontró.
do $session$
declare
  v_body text;
  v_from text[];
  v_to text[];
  v_index integer;
begin
  v_body := pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)'::regprocedure);
  v_from := array[
    E'  v_request jsonb;\nbegin\n',
    E'  if v_reason is null then\n    begin\n      -- Como quien hizo el cambio:',
    E'    perform set_config(''request.jwt.claims'', '''', true);\n'
      || E'    perform set_config(''request.jwt.claim.sub'', '''', true);\n  end if;\n'];
  v_to := array[
    E'  v_request jsonb;\n  v_session_claims text;\n  v_session_sub text;\nbegin\n',
    E'  if v_reason is null then\n'
      || E'    -- La sesión de quien llamó se guarda y vuelve tal como estaba.\n'
      || E'    v_session_claims := current_setting(''request.jwt.claims'', true);\n'
      || E'    v_session_sub := current_setting(''request.jwt.claim.sub'', true);\n'
      || E'    begin\n      -- Como quien hizo el cambio:',
    E'    perform set_config(''request.jwt.claims'', coalesce(v_session_claims, ''''), true);\n'
      || E'    perform set_config(''request.jwt.claim.sub'', coalesce(v_session_sub, ''''), true);\n'
      || E'  end if;\n'];
  for v_index in 1 .. array_length(v_from, 1) loop
    if length(v_body) - length(replace(v_body, v_from[v_index], ''))
       <> length(v_from[v_index]) then
      raise exception 'El despacho de avisos no tiene el texto revisado % (R-33)', v_index;
    end if;
    v_body := replace(v_body, v_from[v_index], v_to[v_index]);
  end loop;
  execute v_body;

  v_body := pg_get_functiondef('public.send_job_quote_v1(uuid,uuid)'::regprocedure);
  v_from := array[
    E'  v_claims text := current_setting(''request.jwt.claims'', true);\n'
      || E'  v_sub text := current_setting(''request.jwt.claim.sub'', true);\n',
    E'  -- El despacho firma como quien lo pidió y deja la sesión sin firma: se\n'
      || E'  -- devuelve la de quien llamó.\n'
      || E'  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);\n'
      || E'  perform set_config(''request.jwt.claims'', coalesce(v_claims, ''''), true);\n'
      || E'  perform set_config(''request.jwt.claim.sub'', coalesce(v_sub, ''''), true);\n'];
  v_to := array[
    '',
    E'  -- El despacho firma como quien lo pidió y devuelve la sesión como la\n'
      || E'  -- encontró.\n'
      || E'  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);\n'];
  for v_index in 1 .. array_length(v_from, 1) loop
    if length(v_body) - length(replace(v_body, v_from[v_index], ''))
       <> length(v_from[v_index]) then
      raise exception 'send_job_quote_v1 no tiene el texto revisado % (R-33)', v_index;
    end if;
    v_body := replace(v_body, v_from[v_index], v_to[v_index]);
  end loop;
  execute v_body;
end $session$;

commit;
