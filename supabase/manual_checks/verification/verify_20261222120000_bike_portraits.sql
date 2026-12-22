-- Sólo lectura, después de 20261222120000. Una firma ausente, una definición
-- distinta o un permiso de más debe fallar.
with esperadas (firma, huella, quien) as (values
  ('public.bike_photo_set_start_v1(uuid,text[],uuid)', '817d7f09e7f673d581271e05d5f48d1e', 'authenticated'),
  ('public.bike_portrait_host_internal()', '0d8f0d596f9b0343b364a024a83413c9', null),
  ('public.bike_portrait_path_internal(public.bike_photo_sets)', '8ef61be63e60ea8e6deda3c4fa37fd66', null),
  ('public.dispatch_bike_portraits(uuid)', 'da3df122c15b1031fc155b95b0f01aca', null),
  ('public.redeem_bike_portrait_v1(uuid,text)', '13e7a5e51458f943d739fc121c860b41', 'service_role'),
  ('public.finish_bike_portrait_v1(uuid,integer,text,numeric,text)', '4ac48940d6800da650e11c2bd99f2a7d', 'service_role'),
  ('public.bike_portrait_place_internal(public.bike_photo_sets)', '0cbab356b27481ea2f280c6e00ae6922', null),
  ('public.bike_portrait_landed_internal(uuid,timestamptz,timestamptz)', '2cfd5408bd6fb7cc7743b4156dde4517', null),
  ('public.bike_photo_set_moves_internal()', 'c82757d7eceba42e1bc08f11063cf1d1', null)
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(md5(p.prosrc) = e.huella)
    and bool_and(not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol
       where has_function_privilege(rol, p.oid, 'execute') is distinct from (rol = coalesce(e.quien, ''))))
  then 1 else 0 end) as ordenes_de_la_imagen
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);

-- Partir sin decir de qué bici ya no existe: habría dos y la app no sabría cuál llama.
select 1 / (case when to_regprocedure('public.bike_photo_set_start_v1(uuid,text[])') is null
  then 1 else 0 end) as una_sola_forma_de_partir;

-- El guardado de una bici reconoce su imagen y conserva todo lo demás.
select 1 / (case when p.prosrc like '%bike_portrait_landed_internal(p_bike_id, p_expected_bike_updated_at, v_existing_bike.updated_at)%'
    and p.prosrc like '%Bicycle changed since it was loaded; reload before saving%'
    and p.prosecdef and not has_function_privilege('anon', p.oid, 'execute')
  then 1 else 0 end) as guardado_de_la_bici
from pg_proc p where p.oid = to_regprocedure('public.save_bike_aggregate_internal(text,uuid,uuid,timestamptz,timestamptz,jsonb,jsonb)');

select 1 / (case when p.prosrc like '%''no_credit'' as kind%' and p.prosrc like '%claude_model_trials%'
  then 1 else 0 end) as aviso_de_saldo
from pg_proc p where p.oid = to_regprocedure('public.claude_model_notices_v1()');

-- El taller no ve lo que costó ni el boleto; el disparador y el barrido están puestos.
select 1 / (case when not has_column_privilege('authenticated', 'public.bike_photo_sets', 'portrait_usd', 'select')
    and not has_column_privilege('authenticated', 'public.bike_photo_sets', 'portrait_token_hash', 'select')
    and exists (select from pg_trigger t where t.tgrelid = 'public.bike_photo_sets'::regclass
                 and t.tgname = 'bike_photo_set_moves' and t.tgenabled = 'O')
    and (select count(*) from cron.job j where j.jobname = 'vinabike_bike_portraits' and j.active) = 1
  then 1 else 0 end) as disparador_y_barrido;

-- Sabe a qué servidor llamar, y es éste.
select 1 / (case when public.bike_portrait_host_internal() like 'https://%.supabase.co' then 1 else 0 end) as servidor;
