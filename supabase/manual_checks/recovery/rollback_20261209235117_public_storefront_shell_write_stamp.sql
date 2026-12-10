-- Reverso de 20261209235117_public_storefront_shell_write_stamp.sql (R-40):
-- la pregunta del servidor de la tienda vuelve a armar el armazón entero en
-- cada llamada y a responder con su md5, con el cuerpo, el comentario y los
-- permisos que le dejó 20261031010000, y se va la estampa de escrituras. El
-- servidor guarda una estampa que deja de calzar y recibe el armazón una vez
-- por instancia. Probado en la copia de la forma de producción: migración y
-- reverso dejan el cuerpo con el md5 de pg_get_functiondef del 2026-12-09
-- (fc5b2d46df41009e0d1507ae763bec96).
begin;
set local lock_timeout = '5s';

create or replace function public.get_public_storefront_shell_if_changed_v1(
  p_tenant_id uuid,
  p_known_stamp text default null
)
returns jsonb
language sql
stable
set search_path = public, pg_temp
as $function$
  with shell as (
    select value, md5(value::text) as stamp
      from (
        select public.get_public_storefront_shell_v1(p_tenant_id) as value
      ) read
  )
  select case
    when p_known_stamp is not null and p_known_stamp = shell.stamp
      then jsonb_build_object('stamp', shell.stamp)
    else jsonb_build_object('stamp', shell.stamp, 'shell', shell.value)
  end
  from shell;
$function$;

comment on function public.get_public_storefront_shell_if_changed_v1(uuid, text) is
  'The shared shell of every public page with its stamp (md5 of the shell). When p_known_stamp is still current the answer is only {stamp}: the store server reads the ~200 kB shell only when it changed. Security invoker over get_public_storefront_shell_v1.';

revoke all on function public.get_public_storefront_shell_if_changed_v1(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.get_public_storefront_shell_if_changed_v1(uuid, text)
  to anon, authenticated, service_role;

drop function if exists public.get_public_storefront_shell_stamp_v1(uuid);

commit;
