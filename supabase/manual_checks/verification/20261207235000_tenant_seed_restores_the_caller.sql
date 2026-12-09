-- Read-back of 20261207235000_tenant_seed_restores_the_caller.sql (R-30).
-- Plain selects: deploy_migration.sh runs read-backs through the remote
-- read-only path, which refuses DO blocks. The 1/(case …) divides by zero,
-- and so fails, when the seed does not put the caller back.
select 1/(case
  when position('v_caller_sub text := current_setting(''request.jwt.claim.sub'', true);'
                in pg_get_functiondef('public.seed_payment_methods_for_tenant(uuid)'::regprocedure)) > 0
   and position('perform set_config(''request.jwt.claim.sub'', coalesce(v_caller_sub, ''''), true);'
                in pg_get_functiondef('public.seed_payment_methods_for_tenant(uuid)'::regprocedure)) > 0
  then 1 else 0 end) as la_semilla_devuelve_al_usuario;

select 'R-30 verified: the tenant seed puts the caller back' as result;
