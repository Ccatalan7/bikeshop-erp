-- Sólo lectura, después de 20261228180000. Reemplaza la huella de `redeem_bike_portrait_v1`
-- que trae la verificación de 20261222160000.
with esperadas (firma, huella, quien) as (values
  ('public.bike_portrait_path_internal(public.bike_photo_sets)', '8fbcff9e259c7f543cbded25c4505144', null),
  ('public.redeem_bike_portrait_v1(uuid,text)', '123877d77d5d66322988bdc25a2a7e1a', 'service_role'),
  ('public.redraw_bike_portrait_internal(uuid)', 'a03e85814e0bf596319b0fd8204cc98c', null)
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(md5(p.prosrc) = e.huella)
    and bool_and(has_function_privilege('service_role', p.oid, 'execute') = (e.quien is not null))
    and bool_and(not has_function_privilege('authenticated', p.oid, 'execute'))
    and bool_and(not has_function_privilege('anon', p.oid, 'execute'))
  then 1 else 0 end) as la_imagen_y_su_boleto
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);

select 1 / (case when count(*) = 1 and bool_and(is_nullable = 'NO' and column_default = '1') then 1 else 0 end) as que_vez_se_dibuja
from information_schema.columns
where table_schema = 'public' and table_name = 'bike_photo_sets' and column_name = 'portrait_take';

-- Las que ya estaban siguen en su dirección.
select 1 / (case when count(*) = 0 then 1 else 0 end) as ninguna_cambio_de_direccion
from public.bike_photo_sets s
where s.portrait_status = 'done' and s.portrait_take = 1
  and s.portrait_path is distinct from public.bike_portrait_path_internal(s);
