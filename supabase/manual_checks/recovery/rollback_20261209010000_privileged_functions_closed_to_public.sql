-- Reverso de 20261209010000_privileged_functions_closed_to_public.sql (R-33):
-- vuelve a dejar los permisos y los cuerpos vivos del 2026-12-09 antes del
-- cambio. Cada función recupera su ACL de ese día, las 34 de proveedores
-- vuelven a leer el rol con `auth.jwt()` (tres de ellas con espacios
-- alrededor de `->>`, como estaban), y el despacho de avisos vuelve a dejar
-- la sesión sin firma, con `send_job_quote_v1` reponiéndola. Probado en la
-- copia: migración y reverso dejan los 36 cuerpos con su md5 de ese día.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

grant execute on function public.assign_online_shipping_tier_zone() to public;
grant execute on function public.conversations_relink_supplier_contact() to public;
grant execute on function public.handle_purchase_item() to public, anon, authenticated;
grant execute on function public.mirror_product_spec_into_facts_internal_v1() to public;
grant execute on function public.prevent_overlapping_online_shipping_zones() to public;
grant execute on function public.supplier_contacts_link_bindings() to public;
grant execute on function public.supplier_contacts_project_primary() to public;
grant execute on function public.whatsapp_bindings_link_supplier_contact() to public;
grant execute on function public.enforce_conversation_context_projection_at_commit()
  to service_role;
grant execute on function public.enforce_messaging_context_projection_audit_immutable()
  to service_role;

revoke all on function public.assistant_search_purchase_invoices_v1(text, integer, text)
  from authenticated;
grant execute on function public.assistant_search_purchase_invoices_v1(text, integer, text)
  to public, service_role;
grant execute on function public.assistant_tool_envelope_internal_v1(uuid, jsonb, boolean, integer)
  to public, service_role;
revoke all on function public.record_supplier_need_portal_search_v1(
  uuid, uuid, text, text, text, jsonb, jsonb, jsonb, bigint, bigint, uuid, text, text)
  from authenticated;
grant execute on function public.record_supplier_need_portal_search_v1(
  uuid, uuid, text, text, text, jsonb, jsonb, jsonb, bigint, bigint, uuid, text, text)
  to public, service_role;

grant all on public.products_with_sets to anon;

alter table public.assistant_preferences no force row level security;

do $role_reads$
declare
  v_signature regprocedure;
  v_before text;
  v_read constant text := $re$coalesce\(auth\.role\(\), ''\)$re$;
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
       or position('auth.jwt()' in v_before) > 0 then
      raise exception '% no tiene la lectura del rol de R-33', v_signature;
    end if;
    execute regexp_replace(v_before, v_read,
      case when v_signature in (
          'public.redact_supplier_passwords_from_backups(uuid,uuid[],boolean)'::regprocedure,
          'public.set_supplier_order_send_time_v1(uuid,uuid,text)'::regprocedure,
          'public.supplier_order_send_settings_v1(uuid,uuid)'::regprocedure)
        then $to$coalesce(auth.jwt() ->> 'role', auth.role(), '')$to$
        else $to$coalesce(auth.jwt()->>'role', auth.role(), '')$to$
      end);
  end loop;
end $role_reads$;

do $session$
declare
  v_body text;
  v_from text[];
  v_to text[];
  v_index integer;
begin
  v_body := pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)'::regprocedure);
  v_to := array[
    E'  v_request jsonb;\nbegin\n',
    E'  if v_reason is null then\n    begin\n      -- Como quien hizo el cambio:',
    E'    perform set_config(''request.jwt.claims'', '''', true);\n'
      || E'    perform set_config(''request.jwt.claim.sub'', '''', true);\n  end if;\n'];
  v_from := array[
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
      raise exception 'El despacho de avisos no tiene el texto de R-33 %', v_index;
    end if;
    v_body := replace(v_body, v_from[v_index], v_to[v_index]);
  end loop;
  execute v_body;

  v_body := pg_get_functiondef('public.send_job_quote_v1(uuid,uuid)'::regprocedure);
  v_from := array[
    E'  v_tenant uuid := public.user_tenant_id();\n',
    E'  -- El despacho firma como quien lo pidió y devuelve la sesión como la\n'
      || E'  -- encontró.\n'
      || E'  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);\n'];
  v_to := array[
    E'  v_tenant uuid := public.user_tenant_id();\n'
      || E'  v_claims text := current_setting(''request.jwt.claims'', true);\n'
      || E'  v_sub text := current_setting(''request.jwt.claim.sub'', true);\n',
    E'  -- El despacho firma como quien lo pidió y deja la sesión sin firma: se\n'
      || E'  -- devuelve la de quien llamó.\n'
      || E'  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);\n'
      || E'  perform set_config(''request.jwt.claims'', coalesce(v_claims, ''''), true);\n'
      || E'  perform set_config(''request.jwt.claim.sub'', coalesce(v_sub, ''''), true);\n'];
  for v_index in 1 .. array_length(v_from, 1) loop
    if length(v_body) - length(replace(v_body, v_from[v_index], ''))
       <> length(v_from[v_index]) then
      raise exception 'send_job_quote_v1 no tiene el texto de R-33 %', v_index;
    end if;
    v_body := replace(v_body, v_from[v_index], v_to[v_index]);
  end loop;
  execute v_body;

  if md5(pg_get_functiondef('public.send_job_quote_v1(uuid,uuid)'::regprocedure))
     is distinct from 'ae2124bc852d40e69154728916ea7df1'
     or md5(pg_get_functiondef(
       'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)'::regprocedure))
     is distinct from '712a6785dfb9f259665e6529d1e0218f' then
    raise exception 'El reverso no dejó los cuerpos del 2026-12-09 (R-33)';
  end if;
end $session$;

commit;
