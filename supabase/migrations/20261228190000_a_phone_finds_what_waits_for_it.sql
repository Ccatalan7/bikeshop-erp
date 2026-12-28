-- Lo que el computador mandó a un celular se abre al abrir la app, sin tocar la notificación.
--
-- «Seguir en el celular», en los cuatro primeros envíos reales (2026-12-28): la persona
-- apretaba el botón, tomaba el teléfono y abría la app ella misma. La notificación quedaba
-- atrás, la app mostraba lo de antes, y había que volver al computador a mandarla otra vez.
-- Ahora la app pregunta aquí al abrirse y al volver a ella.
--
-- · Sólo lo que esa persona se mandó a sí misma, o lo que va a un celular vinculado que
--   aceptó «Abrir automáticamente». Lo que manda otra persona se abre desde su notificación.
-- · Diez minutos: lo mismo que Google guarda la notificación (`phone_handoff_push.ts`).
--
-- Ver supabase/tests/a_computer_and_a_phone_are_linked.sql y bike-photo-intake-contract.md.
begin;
set local lock_timeout = '5s';

create function public.phone_handoff_waiting_v1(p_device_key uuid default null)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return (
    select public.phone_handoff_json_internal(h)
      from public.phone_handoffs h
      left join public.phone_links l on l.id = h.link_id and l.tenant_id = h.tenant_id
     where h.tenant_id = shop and h.to_user = auth.uid() and h.state = 'sent'
       and h.created_at > clock_timestamp() - interval '10 minutes'
       and case when h.link_id is null then h.created_by = h.to_user
                else l.phone_key = p_device_key and l.opens and l.ended_at is null end
     order by h.created_at desc
     limit 1);
end
$$;
revoke all on function public.phone_handoff_waiting_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.phone_handoff_waiting_v1(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
