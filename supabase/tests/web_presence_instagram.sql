-- El registro diario de Instagram (20261217003000): qué se publicó, cómo le fue
-- y cuánta gente sigue la cuenta. Lo escribe el barrido, lo lee el equipo.
begin;
select no_plan();

insert into public.tenants (id, shop_name) values
  ('1a57da60-0000-4000-8000-000000000001', 'Taller Uno'),
  ('1a57da60-0000-4000-8000-000000000002', 'Taller Dos');
insert into public.meta_channels (id, tenant_id, provider, external_account_id, display_name, is_active) values
  ('1a57da60-0001-4000-8000-000000000001', '1a57da60-0000-4000-8000-000000000001', 'instagram', 'ig-dia-uno', 'Instagram', true),
  ('1a57da60-0001-4000-8000-000000000002', '1a57da60-0000-4000-8000-000000000001', 'facebook_messenger', 'fb-dia-uno', 'Messenger', true);

create function pg_temp.pieza(p_id text, p_kind text, p_hace interval, p_likes integer default null, p_comments integer default null)
returns jsonb language sql as $f$
  select jsonb_build_object('id', p_id, 'kind', p_kind, 'permalink', 'https://www.instagram.com/p/' || p_id || '/',
    'published_at', clock_timestamp() - p_hace, 'likes', p_likes, 'comments', p_comments)
$f$;
create function pg_temp.lee(p_media jsonb, p_stories text[] default null, p_posts text[] default null,
  p_followers integer default null, p_count integer default null, p_channel uuid default '1a57da60-0001-4000-8000-000000000001')
returns jsonb language sql as $f$
  select public.record_web_presence_instagram_v1(p_channel, p_media, p_stories, p_posts, p_followers, p_count)
$f$;
create function pg_temp.quedo() returns text language sql as $f$
  select string_agg(concat_ws(' ', m.media_id, m.kind, coalesce(m.likes::text, '-'), coalesce(m.comments::text, '-'),
           case when m.removed_at is not null then 'borrada' end), ' | ' order by m.media_id)
    from public.web_presence_instagram_media m where m.tenant_id = '1a57da60-0000-4000-8000-000000000001'
$f$;

select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select throws_ok($$select pg_temp.lee('[]')$$, '42501', 'web_presence_instagram_forbidden', 'sólo el servicio escribe');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(pg_temp.lee('[]', p_channel => '1a57da60-0001-4000-8000-000000000002'), null, 'un canal que no es de Instagram no anota nada');

-- 1. Lo publicado queda una vez, con su cuenta al día.
select is(pg_temp.lee(jsonb_build_array(pg_temp.pieza('h1', 'story', '2 hours'), pg_temp.pieza('p1', 'post', '3 days', 10, 1),
                                        pg_temp.pieza('p2', 'post', '9 days', null, 0)), array['h1'], array['p1', 'p2']),
  '{"written": 3, "removed": 0, "profile_due": true}'::jsonb, 'anota lo nuevo y pide los seguidores');
select is(pg_temp.lee(jsonb_build_array(pg_temp.pieza('h1', 'story', '2 hours'), pg_temp.pieza('p1', 'post', '3 days', 10, 1)),
                      array['h1'], array['p1', 'p2'])->>'written', '0', 'si nada cambió no escribe');
select is(pg_temp.lee(jsonb_build_array(pg_temp.pieza('p1', 'post', '3 days', 14, 2)), array['h1'], array['p1', 'p2'])->>'written', '1', 'un me gusta más sí');
select is(pg_temp.quedo(), 'h1 story - - | p1 post 14 2 | p2 post - 0', 'una cuenta que esconde sus me gusta no dice cero');
select is(pg_temp.lee(jsonb_build_array(pg_temp.pieza('p1', 'post', '3 days', null, 2)), array['h1'], array['p1', 'p2'])->>'written', '0',
  'y lo que ya se sabía no se borra si un día no viene');

-- 2. Lo que se borró y lo que venció.
select is(pg_temp.lee('[]', null, null)->>'removed', '0', 'una lectura que falló no borra nada');
select is(pg_temp.lee('[]', '{}', array['p1', 'p2'])->>'removed', '1', 'una historia que falta antes de sus 24 horas se borró');
select is(pg_temp.lee(jsonb_build_array(pg_temp.pieza('h2', 'story', '23 hours 30 minutes')), array['h2'], array['p1', 'p2'])->>'removed', '0', '');
select is(pg_temp.lee('[]', '{}', array['p1', 'p2'])->>'removed', '0', 'la que vence no es borrada');
select is(pg_temp.lee('[]', '{}', array['p2'])->>'removed', '1', 'una publicación que ya no está en la lista se borró');
select is(pg_temp.lee(jsonb_build_array(pg_temp.pieza('p1', 'post', '3 days', 14, 2)), '{}', array['p1', 'p2'])->>'written', '1', 'si vuelve, vuelve');
select is(pg_temp.quedo(), 'h1 story - - borrada | h2 story - - | p1 post 14 2 | p2 post - 0', 'y así queda');

-- 3. Los seguidores, uno por día del taller.
select is(pg_temp.lee('[]', p_followers => 1204, p_count => 88)->>'profile_due', 'false', 'recién leídos no se piden de nuevo');
update public.web_presence_instagram_daily set read_at = now() - interval '4 hours' where tenant_id = '1a57da60-0000-4000-8000-000000000001';
select is(pg_temp.lee('[]')->>'profile_due', 'true', 'a las tres horas sí');
select pg_temp.lee('[]', p_followers => 1206, p_count => 89);
select is((select array_agg(concat_ws(' ', d.day = (clock_timestamp() at time zone 'America/Santiago')::date, d.followers, d.posts))
             from public.web_presence_instagram_daily d where d.tenant_id = '1a57da60-0000-4000-8000-000000000001'),
  array['t 1206 89'], 'queda el último del día');

-- 4. Lo lee el equipo del taller, y nadie escribe a mano.
set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select v.id::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v.mail, '', now(), now(), now(), '{}', '{}'
  from (values ('1a57da60-0002-4000-8000-000000000001', 'instagram-uno@example.invalid'), ('1a57da60-0002-4000-8000-000000000002', 'instagram-dos@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '1a57da60-0002-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('1a57da60-0002-4000-8000-000000000001', '1a57da60-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('1a57da60-0002-4000-8000-000000000002', '1a57da60-0000-4000-8000-000000000002', 'admin', '{}', true);
set local session_replication_role = origin;
create function pg_temp.entra(p_sub text) returns void language sql as $f$
  select set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p_sub, true);
$f$;
grant execute on function pg_temp.entra(text) to authenticated;
set local role authenticated;
select pg_temp.entra('1a57da60-0002-4000-8000-000000000001');
select is((select count(*)::integer from public.web_presence_instagram_media), 4, 'el taller lee lo suyo');
select throws_ok($$delete from public.web_presence_instagram_media$$, '42501', null, 'y no lo cambia a mano');
select pg_temp.entra('1a57da60-0002-4000-8000-000000000002');
select is((select count(*)::integer from public.web_presence_instagram_media) + (select count(*)::integer from public.web_presence_instagram_daily), 0, 'el vecino no ve nada');
reset role;

select * from finish();
rollback;
