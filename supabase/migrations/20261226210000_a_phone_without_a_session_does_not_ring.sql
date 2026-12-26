-- Al cerrar la sesión, el teléfono deja de sonar para esa cuenta. Desde 20261226200000 un aparato suena
-- para la última que entró; faltaba el rato en que no hay ninguna. Un navegador ya lo hace con
-- `forget_web_push_device_v1`.
--
-- Vuelta atrás: drop function public.forget_phone_v1(text); la app sigue sin eso.
begin;
set local lock_timeout = '5s';

create function public.forget_phone_v1(p_token text)
returns void language sql security definer set search_path = '' as $$
  delete from public.user_fcm_tokens mine where mine.fcm_token = p_token and mine.user_id = (select auth.uid())
$$;
comment on function public.forget_phone_v1(text) is
  'Este teléfono deja de recibir los avisos de quien pregunta (20261226210000). La app la llama antes de cerrar la sesión.';
revoke all on function public.forget_phone_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.forget_phone_v1(text) to authenticated;

commit;
