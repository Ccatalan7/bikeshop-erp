begin;

select plan(9);

-- Una reseña ya respondida deja de pedir respuesta en Correo (20261231780000).
-- Nombres y direcciones inventados.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('a9780000-0000-4000-8000-000000000001', 'Taller Reseñas', 'resenas@example.invalid', 'America/Santiago', true),
  ('a9780000-0000-4000-8000-000000000002', 'Otro Taller', 'otro@example.invalid', 'America/Santiago', true);

set local session_replication_role = replica;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('a9780000-0000-4000-8000-0000000000a1', 'a9780000-0000-4000-8000-000000000001', 'gmail', 'taller@resenas.example', true);
insert into public.mail_messages (id, tenant_id, mailbox_id, provider_message_id, provider_thread_id, direction, kind,
  from_address, subject, body_text, facts, received_at, provider_read)
select id::uuid, 'a9780000-0000-4000-8000-000000000001', 'a9780000-0000-4000-8000-0000000000a1', id, id, 'in', 'review',
       'businessprofile-noreply@google.example', asunto, '', '{}', now() - make_interval(days => dias), false
  from (values
    ('a9780000-0000-4000-8000-0000000000b1', 'Marisol left a review for Taller Reseñas', 5),
    ('a9780000-0000-4000-8000-0000000000b2', 'Ramón left a review for Taller Reseñas', 6),
    ('a9780000-0000-4000-8000-0000000000b3', 'Ramón left a review for Taller Reseñas', 30),
    ('a9780000-0000-4000-8000-0000000000b4', 'Review Business Profile policies', 4),
    ('a9780000-0000-4000-8000-0000000000b5', 'Celeste left a review for Taller Reseñas', 60),
    ('a9780000-0000-4000-8000-0000000000b6', 'Pía Luz left a review for Taller Reseñas', 3)
  ) as v(id, asunto, dias);
insert into public.google_reviews (id, tenant_id, author_name, stars, reply, replied_at, reviewed_at) values
  ('a9780000-0000-4000-8000-0000000000c1', 'a9780000-0000-4000-8000-000000000001', 'Marisol Inventada', 5, 'Gracias.', now() - interval '1 day', now() - interval '5 days 6 hours'),
  ('a9780000-0000-4000-8000-0000000000c2', 'a9780000-0000-4000-8000-000000000001', 'Ramon Primero', 5, 'Gracias.', now() - interval '1 day', now() - interval '6 days 2 hours'),
  ('a9780000-0000-4000-8000-0000000000c3', 'a9780000-0000-4000-8000-000000000001', 'Ramón Segundo', 4, null, null, now() - interval '30 days 5 hours'),
  ('a9780000-0000-4000-8000-0000000000c4', 'a9780000-0000-4000-8000-000000000002', 'Pía Luz Ajena', 5, 'Gracias.', now(), now() - interval '3 days 1 hour');
set local session_replication_role = origin;

create function pg_temp.estado(p_id text) returns text language sql as $$
  select concat_ws('/', case when s.actionable then 'pide' else 'no pide' end, case when s.done then 'hecho' else 'pendiente' end, s.done_text)
    from public.mail_message_state_parts_internal(p_id::uuid) s
$$;

select is(pg_temp.estado('a9780000-0000-4000-8000-0000000000b1'), 'pide/hecho/Respondida en Google', 'respondida en Google: el pendiente se cierra');
select is(pg_temp.estado('a9780000-0000-4000-8000-0000000000b2'), 'pide/hecho/Respondida en Google', 'el nombre calza sin tilde');
select is(pg_temp.estado('a9780000-0000-4000-8000-0000000000b3'), 'pide/pendiente', 'otra persona con el mismo nombre y otra fecha sigue pendiente');
select is(pg_temp.estado('a9780000-0000-4000-8000-0000000000b4'), 'no pide/pendiente', 'las políticas de Google no son una reseña');
select is(public.mail_state_matters_internal('review', 'in', now() - interval '60 days', null), false, 'con más de 45 días ninguna lista la muestra');
select is(pg_temp.estado('a9780000-0000-4000-8000-0000000000b6'), 'pide/pendiente', 'la reseña de otro taller no cierra la de éste');

-- Al llegar la respuesta, el correo se vuelve a calcular.
select is((select count(*)::int from pg_trigger where tgrelid = 'public.google_reviews'::regclass and tgname like 'mail_state_stale%' and tgenabled = 'O'),
  2, 'una reseña que cambia recalcula su correo');
update public.google_reviews set reply = 'Gracias.', replied_at = now() where id = 'a9780000-0000-4000-8000-0000000000c3';
select is(pg_temp.estado('a9780000-0000-4000-8000-0000000000b3'), 'pide/hecho/Respondida en Google', 'y al responderla queda cerrada');

update public.mail_messages set done_at = now() where id = 'a9780000-0000-4000-8000-0000000000b6';
select is(pg_temp.estado('a9780000-0000-4000-8000-0000000000b6'), 'pide/hecho/Marcado como hecho', 'marcarla a mano sigue valiendo');

select * from finish();
rollback;
