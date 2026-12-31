-- R-130 (20261218225000): el error de la recolección de Google se anota en su taller.
-- Datos sintéticos, con rollback.
begin;
select plan(4);

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('13013000-0000-4000-8000-000000000200', 'Taller Google R-130', 'g130@example.invalid', 'America/Santiago');
-- Sembrar un taller dejaba fijado el usuario de la sesión antes de 20261207235000 (R-30).
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.web_presence_runs (tenant_id, task, status)
values ('13013000-0000-4000-8000-000000000200', 'collect', 'ok');
delete from vault.decrypted_secrets where name = 'web_presence_collect_secret';

select is(
  public.invoke_web_presence_collect('collect'),
  null::bigint,
  'without its secret the collection does not start'
);
select is(
  (select count(*)::integer from public.web_presence_runs
    where tenant_id = '13013000-0000-4000-8000-000000000200' and status = 'error'),
  1,
  'the error is noted in the tenant that reads the reports'
);
select is(
  (select count(*)::integer from public.web_presence_runs where tenant_id is null),
  0,
  'no run is left without a tenant'
);
-- Desde 20261231520000 la tabla lo exige: antes entraba a la sombra de R-130.
select throws_ok(
  $$insert into public.web_presence_runs (task, status) values ('collect', 'error')$$,
  '23502', null, 'a run without its shop is refused'
);

select * from finish();
rollback;
