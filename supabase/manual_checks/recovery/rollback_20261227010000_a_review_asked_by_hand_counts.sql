-- Vuelta atrás de 20261227010000_a_review_asked_by_hand_counts.sql. Se pierden las pedidas a mano.
begin;
set local lock_timeout = '5s';
drop function if exists public.note_google_review_asked_v1(uuid);
delete from public.whatsapp_review_requests where job_id is null;
alter table public.whatsapp_review_requests
  drop constraint if exists whatsapp_review_requests_origin,
  alter column job_id set not null,
  alter column delivery_event_id set not null;
commit;
