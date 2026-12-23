-- Sólo lectura, después de 20261223130000.
select 1 / (case when obj_description('public.job_quote_kinds_v1(uuid,numeric)'::regprocedure) ~ '^Presupuestos de un trabajo y con qué otros repuestos'
  and obj_description('public.job_quote_kinds_v1(uuid,numeric)'::regprocedure) ~ 'no el precio del catálogo' then 1 else 0 end) as lo_dice;
