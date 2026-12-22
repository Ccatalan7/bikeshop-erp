-- Sólo lectura, después de 20261222230000.
select 1 / (case when
    (select count(*) from (values ('{"chain_wear_band":"over_75"}'::jsonb, 'Muy gastada'), ('{"chain_wear_band":"50_to_75"}', 'Gastada'),
       ('{"chain_wear_percent":80}', 'Muy gastada'), ('{"chain_wear_percent":60}', 'Gastada')) v (sheet, reason)
      where exists (select from public.job_sheet_asks_internal(jsonb_build_object('drivetrain', v.sheet), null) a
                     where a.key = 'chain:chain' and a.seen and a.reason = v.reason)) = 4
    and exists (select from public.job_sheet_asks_internal('{"drivetrain":{"chain_wear_band":"below_50"}}', null) a
                 where a.key = 'chain:chain' and a.seen and a.reason is null)
  then 1 else 0 end) as lee_rangos;
