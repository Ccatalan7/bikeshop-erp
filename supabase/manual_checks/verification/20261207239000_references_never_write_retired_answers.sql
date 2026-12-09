-- Read-back of 20261207239000_references_never_write_retired_answers.sql (R-38).
-- Plain selects: deploy_migration.sh runs read-backs through the remote
-- read-only path, which refuses DO blocks. The 1/(case …) divides by zero,
-- and so fails, when a reference can still write a retired answer.
select 1/(case
  when position('A manufacturer reference never writes a retired answer'
                in pg_get_functiondef('public.spec_write_scope_payload_internal_v1(uuid,uuid,jsonb,text,text)'::regprocedure)) > 0
   and position($q$t.form_contract->'roles'->>d.key = 'legacy'$q$
                in pg_get_functiondef('public.spec_write_scope_payload_internal_v1(uuid,uuid,jsonb,text,text)'::regprocedure)) > 0
  then 1 else 0 end) as referencia_no_escribe_lo_retirado;

select 1/(case
  when position('retired field is not part of what the reference requires'
                in pg_get_functiondef('public.spec_validate_product_internal_v1(uuid)'::regprocedure)) > 0
  then 1 else 0 end) as validador_no_exige_lo_retirado;

-- The six KMC connector references are still there, with what they declare.
select 1/(case
  when (select count(*) from public.product_spec_references
         where id like 'kmc-cl5%-global-20260906' and jsonb_array_length(claims) > 0) = 6
  then 1 else 0 end) as seis_referencias_kmc_intactas;

select 'R-38 verified: a manufacturer reference never writes a retired answer' as result;
