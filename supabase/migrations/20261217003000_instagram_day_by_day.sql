-- Instagram, día a día (dueño, 2026-12-16: «hacer un registro constante también
-- del desarrollo de redes sociales, de la página web»).
--
-- La web ya se guardaba cada día (`web_presence_*`, 20261014150000). De
-- Instagram quedaban sólo las fotos del collage, las 60 más nuevas: ni cuánta
-- gente sigue la cuenta, ni cuánto se publica, ni qué gustó. Instagram no
-- entrega los seguidores de una fecha pasada, así que lo que no se anota el
-- mismo día se pierde.
--
-- Lo anota el barrido que ya lee la cuenta cada quince minutos, con los
-- permisos que el canal tiene (`instagram_basic`). El alcance y los toques al
-- enlace de una historia piden `instagram_manage_insights`, que no tiene: esos
-- se siguen mirando en Instagram. No se guarda ningún texto ni ningún nombre.

begin;

set local lock_timeout = '5s';

create table public.web_presence_instagram_daily (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  followers integer not null check (followers >= 0),
  posts integer not null check (posts >= 0),
  read_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, day)
);
comment on table public.web_presence_instagram_daily is
  'Seguidores y publicaciones de la cuenta de Instagram al cierre de cada día del taller. La escribe meta-channel-sweep con record_web_presence_instagram_v1.';

create table public.web_presence_instagram_media (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  media_id text not null check (media_id ~ '^[A-Za-z0-9_.:-]{1,100}$'),
  kind text not null check (kind in ('story', 'post')),
  permalink text check (permalink ~ '^https://www\.instagram\.com/[A-Za-z0-9_./?=&%-]{1,255}$'),
  published_at timestamptz not null,
  likes integer check (likes >= 0),
  comments integer check (comments >= 0),
  counted_at timestamptz,
  removed_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, media_id)
);
create index web_presence_instagram_media_published_idx
  on public.web_presence_instagram_media (tenant_id, published_at desc);
comment on table public.web_presence_instagram_media is
  'Cada historia y cada publicación de la cuenta de Instagram, con sus me gusta y comentarios al día. removed_at: se borró en Instagram (una historia que vence a las 24 horas no es borrada).';

do $$
declare
  v_table text;
begin
  foreach v_table in array array['web_presence_instagram_daily', 'web_presence_instagram_media'] loop
    execute format('alter table public.%I enable row level security', v_table);
    execute format('revoke all on public.%I from public, anon, authenticated', v_table);
    execute format('grant select on public.%I to authenticated', v_table);
    execute format(
      'create policy %I on public.%I for select to authenticated using (tenant_id = (select public.user_tenant_id()))',
      v_table || '_read', v_table);
  end loop;
end;
$$;

-- Lo que leyó una pasada. Escribe sólo lo que cambió: la mayoría no cambia nada.
create or replace function public.record_web_presence_instagram_v1(
  p_channel_id uuid,
  p_media jsonb default '[]'::jsonb,
  p_live_story_ids text[] default null,
  p_listed_post_ids text[] default null,
  p_followers integer default null,
  p_posts integer default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid;
  v_now timestamptz := clock_timestamp();
  v_today date;
  v_written integer;
  v_removed integer;
  v_oldest timestamptz;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'web_presence_instagram_forbidden' using errcode = '42501';
  end if;
  select c.tenant_id into v_tenant
    from public.meta_channels c
   where c.id = p_channel_id and c.is_active and c.provider = 'instagram';
  if v_tenant is null then
    return null;
  end if;
  if jsonb_typeof(coalesce(p_media, '[]'::jsonb)) <> 'array' then
    raise exception 'web_presence_instagram_invalid' using errcode = '22023';
  end if;
  v_today := (v_now at time zone public.workshop_time_zone_internal(v_tenant))::date;

  insert into public.web_presence_instagram_media as m
    (tenant_id, media_id, kind, permalink, published_at, likes, comments, counted_at)
  select distinct on (x.id) v_tenant, x.id, x.kind, x.permalink, x.published_at, x.likes, x.comments,
         case when x.likes is not null or x.comments is not null then v_now end
    from jsonb_to_recordset(coalesce(p_media, '[]'::jsonb))
      x(id text, kind text, permalink text, published_at timestamptz, likes integer, comments integer)
   order by x.id
  on conflict (tenant_id, media_id) do update
    set likes = coalesce(excluded.likes, m.likes), comments = coalesce(excluded.comments, m.comments),
        permalink = coalesce(excluded.permalink, m.permalink), counted_at = coalesce(excluded.counted_at, m.counted_at),
        removed_at = null
    where m.removed_at is not null or m.permalink is null and excluded.permalink is not null
       or excluded.likes is distinct from m.likes and excluded.likes is not null
       or excluded.comments is distinct from m.comments and excluded.comments is not null;
  get diagnostics v_written = row_count;

  -- Se borró en Instagram: una historia que falta antes de sus 24 horas (23,
  -- para no confundirla con una que recién vence), o una publicación más nueva
  -- que la más antigua que la cuenta todavía lista.
  select min(m.published_at) into v_oldest
    from public.web_presence_instagram_media m
   where m.tenant_id = v_tenant and m.kind = 'post' and m.media_id = any(p_listed_post_ids);
  update public.web_presence_instagram_media m set removed_at = v_now
   where m.tenant_id = v_tenant and m.removed_at is null
     and (m.kind = 'story' and p_live_story_ids is not null and m.published_at > v_now - interval '23 hours'
            and m.media_id <> all(p_live_story_ids)
          or m.kind = 'post' and v_oldest is not null and m.published_at >= v_oldest
            and m.media_id <> all(p_listed_post_ids));
  get diagnostics v_removed = row_count;

  if p_followers is not null and p_posts is not null then
    insert into public.web_presence_instagram_daily as d (tenant_id, day, followers, posts, read_at)
    values (v_tenant, v_today, p_followers, p_posts, v_now)
    on conflict (tenant_id, day) do update
      set followers = excluded.followers, posts = excluded.posts, read_at = excluded.read_at;
  end if;

  -- Los seguidores se preguntan cada tres horas, y no cada quince minutos: el
  -- último del día es el que queda.
  return jsonb_build_object('written', v_written, 'removed', v_removed, 'profile_due', not exists (
    select 1 from public.web_presence_instagram_daily d
     where d.tenant_id = v_tenant and d.day = v_today and d.read_at > v_now - interval '3 hours'));
end;
$function$;

comment on function public.record_web_presence_instagram_v1(uuid, jsonb, text[], text[], integer, integer) is
  'Sólo el servicio: lo que meta-channel-sweep leyó de la cuenta de Instagram. Contesta si toca preguntar los seguidores. Null para otro canal.';
revoke all on function public.record_web_presence_instagram_v1(uuid, jsonb, text[], text[], integer, integer)
  from public, anon, authenticated, service_role;
grant execute on function public.record_web_presence_instagram_v1(uuid, jsonb, text[], text[], integer, integer)
  to service_role;

-- Lo que el collage ya había guardado: sus historias y publicaciones, con su
-- fecha. Las cuentas de me gusta llegan en la primera pasada.
insert into public.web_presence_instagram_media (tenant_id, media_id, kind, permalink, published_at)
select s.tenant_id, i->>'id', i->>'kind', i->>'permalink', (i->>'taken_at')::timestamptz
  from public.website_settings s
 cross join lateral jsonb_array_elements(private.website_instagram_media_items_v1(s.tenant_id)) i
 where s.key = 'instagram_media_v1' and i->>'kind' in ('story', 'post') and i->>'taken_at' is not null
on conflict do nothing;

commit;
