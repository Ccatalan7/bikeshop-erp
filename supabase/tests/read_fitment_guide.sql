-- La guía vive en el gateway. La base valida el recibo de una lectura
-- con un turno y una llamada al proveedor de prueba, sin ninguna conexión.
begin;
select plan(6);

select results_eq(
  $$select * from assistant_runtime.assistant_tool_receipt_contract_internal_v1('read_fitment_guide')$$,
  $$values ('read'::text, 'allowed'::text, 3)$$, 'la guía admite hasta tres temas');
select is_empty(
  $$select r from unnest(array['anon','authenticated','service_role']) r
     where has_function_privilege(r, 'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)', 'execute')$$,
  'la lista de recibos sigue siendo interna');

insert into public.tenants(id, shop_name, owner_email) values
  ('5f170000-0000-4000-8000-000000000001', 'Taller de prueba', 'guide@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
                       raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5f170000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'guide-user@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions) values
  ('5f170000-0000-4000-8000-000000000011', '5f170000-0000-4000-8000-000000000001', 'admin', '{}');

select set_config('request.jwt.claims','{"sub":"5f170000-0000-4000-8000-000000000011","role":"authenticated"}',true);
select set_config('request.jwt.claim.sub','5f170000-0000-4000-8000-000000000011',true);
set local role authenticated;
create temp table guide_run as select public.assistant_begin_run_v1(
  '5f170000-0000-4000-8000-000000000101', repeat('a',64),
  '¿Qué núcleo necesita?', 'fast', null, 5, 8, 2048, 'ai-agent-gateway-v1', 110
) as job;
reset role;

do $setup$
declare
  j jsonb := (select job from guide_run);
begin
  perform assistant_runtime.assistant_record_provider_attempt_v1(
    '5f170000-0000-4000-8000-000000000001', '5f170000-0000-4000-8000-000000000011',
    j->>'authorityFingerprint', (j->>'runId')::uuid, (j->>'leaseToken')::uuid, (j->>'fenceToken')::bigint,
    1, 'gemini', 'gemini-2.5-flash', 'fast', 'succeeded', 'tool_calls',
    10, 5, 20, repeat('c',64), repeat('d',64), null, now(), now());
end
$setup$;

create function pg_temp.guide_receipt(n integer, risk text) returns jsonb language sql as $$
  select assistant_runtime.assistant_record_tool_receipt_v1(
    '5f170000-0000-4000-8000-000000000001', '5f170000-0000-4000-8000-000000000011',
    job->>'authorityFingerprint', (job->>'runId')::uuid, (job->>'leaseToken')::uuid, (job->>'fenceToken')::bigint,
    1, 1, repeat('e',64), 'read_fitment_guide', 'v1', risk, 'allowed', 'succeeded',
    repeat('f',64), repeat('1',64), n, 300, false, true, null, now(), now())
  from guide_run;
$$;

select throws_ok($$select pg_temp.guide_receipt(4, 'read')$$,
  '22023', 'Invalid tool receipt counters', 'no se admiten cuatro temas');
select throws_ok($$select pg_temp.guide_receipt(1, 'public_research')$$,
  '22023', 'Invalid tool receipt counters', 'la guía local no es una consulta externa');
select is(pg_temp.guide_receipt(3, 'read')->>'status', 'succeeded', 'el turno puede registrar la lectura');
select is((select result_count from public.assistant_tool_receipts
            where run_id = (select (job->>'runId')::uuid from guide_run)
              and tool_name = 'read_fitment_guide' and read_back_verified and not approval_used),
          3, 'se anotan exactamente los tres temas leídos');

select * from finish();
rollback;
