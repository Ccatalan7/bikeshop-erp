-- La cámara guiada mira si en el cuadro está la pieza que busca.
--
-- La foto del cambio y la del manubrio salían solas con el teléfono quieto, vieran lo
-- que vieran (el dueño, 2026-12-22: «uno apunta cualquier cosa y si uno se queda
-- quieto después saca la foto igual»). Ahora la app le pregunta a `bike-camera-look`
-- qué hay en el cuadro y sin la pieza no dispara.
--
-- Aquí va lo que esa función necesita de la base: de qué taller es quien pregunta y si
-- su cámara está prendida, y con qué modelo se mira. No guarda cuadros ni respuestas.
--
-- Recuperación: `drop function public.bike_camera_shop_v1()` y borrar la ruta
-- `bike_camera_look` y sus cambios.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- El taller de quien pregunta. Nulo con la cámara apagada; a quien no trabaja en un
-- taller lo rechaza `bike_photo_shop_internal`.
create function public.bike_camera_shop_v1()
returns uuid language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return case when public.bike_camera_mode_internal(shop) <> 'off' then shop end;
end
$$;
revoke all on function public.bike_camera_shop_v1() from public, anon, authenticated, service_role;
grant execute on function public.bike_camera_shop_v1() to authenticated;

-- Una palabra por cuadro, en el modelo más rápido. Cambia de modelo junto con los
-- comprobantes, que también se leen de una imagen y tienen su examen.
insert into public.claude_model_routes (route, label, line, model, switching, follows)
select mine.* from (values
  ('bike_camera_look', 'Cámara guiada', 'haiku', 'claude-haiku-5-5', 'auto', 'transfer_receipt')) mine
 where exists (select from public.claude_model_routes leader where leader.route = 'transfer_receipt')
on conflict (route) do nothing;
insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'función nueva', route.changed_at
  from public.claude_model_routes route
 where route.route = 'bike_camera_look'
   and not exists (select from public.claude_model_changes change where change.route = route.route);

notify pgrst, 'reload schema';
commit;
