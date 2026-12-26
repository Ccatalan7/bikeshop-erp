-- La reseña que alguien del equipo pide a mano desde el chat también cuenta: la automática no se la vuelve
-- a pedir a ese cliente durante el año (20261227000000). Hasta aquí sólo se anotaban las automáticas, cada
-- una con su entrega; una pedida a mano no tiene entrega.
--
-- Prueba: supabase/tests/who_already_left_a_review.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261227010000_a_review_asked_by_hand_counts.sql

begin;
set local lock_timeout = '5s';

alter table public.whatsapp_review_requests
  alter column job_id drop not null,
  alter column delivery_event_id drop not null,
  add constraint whatsapp_review_requests_origin
    check ((job_id is not null and delivery_event_id is not null) or (reason is not distinct from 'by_hand'));
comment on column public.whatsapp_review_requests.job_id is
  'El trabajo entregado que la pidió. Null si alguien la pidió a mano desde el chat (reason = by_hand).';

create function public.note_google_review_asked_v1(p_customer_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.google_review_shop_internal();
begin
  insert into public.whatsapp_review_requests (tenant_id, customer_id, phone, actor_id, status, reason)
  select v_tenant, c.id, public.normalize_whatsapp_phone(c.phone), auth.uid(), 'sent', 'by_hand'
    from public.customers c
   where c.tenant_id = v_tenant and c.id = p_customer_id;
  if not found then raise exception 'customer_missing' using errcode = 'P0002'; end if;
end;
$$;
comment on function public.note_google_review_asked_v1(uuid) is
  'Anota que se le pidió la reseña a mano: la automática no se la vuelve a pedir en el año.';
revoke all on function public.note_google_review_asked_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.note_google_review_asked_v1(uuid) to authenticated;

commit;
