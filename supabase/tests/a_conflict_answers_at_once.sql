-- Un choque entre dos personas llega a la app al tiro (R-101, 20261231760000).
-- PostgREST 14 repite sin tope lo que falla con 40001: la app espera hasta el corte y la base da vueltas.
begin;

select plan(2);

select is(
  (select coalesce(string_agg(p.proname, ', ' order by p.proname), '')
     from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private')
      and p.prokind = 'f'
      and p.prosrc ~* $re$errcode\s*=\s*'(40001|serialization_failure)'$re$),
  'classify_mechanic_job_as_sale, create_billable_invoice_from_mechanic_job, '
    'decide_mechanic_job_warranty_claim, sync_job_to_invoice',
  '40001 queda sólo donde repetir la misma transacción la hace pasar: un choque contesta PT409');

select is(
  (select count(*)::integer
     from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private')
      and p.prokind = 'f'
      and p.prosrc ~* 'raise\s+(exception\s+)?(serialization_failure|sqlstate\s+''40001'')'),
  0,
  'tampoco con su nombre ni con «sqlstate»');

select * from finish();
rollback;
