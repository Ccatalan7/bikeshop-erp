-- Quién ya dejó su reseña en Google (dueño, 2026-12-26: «que tenemos un registro de las personas que ya
-- han dejado review, como en su perfil formal de cliente… para no volver a ofrecerle que pongan review a
-- personas que ya lo han hecho»).
--
-- Medido ese día en producción: 93 pedidos a 93 clientes distintos desde el 5 de noviembre, y ninguno
-- miraba si la persona ya la había dejado. A una clienta que la dejó el 23 de octubre se le pidió el 21 de
-- noviembre. De las 51 reseñas, sólo se guardaban las cinco últimas, sin decir de qué cliente eran.
--
-- Desde aquí:
-- - `google_reviews` guarda cada reseña del local y de qué cliente es. Lo reconoce la base: el nombre de
--   Google calza con el del cliente y, si se puede, con el pedido o la visita de esos días. Un nombre que
--   calza con dos clientes no se asigna a ninguno. Una persona corrige en un toque, y su corrección manda.
-- - A quien ya la dejó no se le vuelve a pedir: ni el mensaje automático (`already_reviewed`) ni el chat.
-- - La ficha del cliente y la lista de clientes la muestran.
--
-- Google deja guardar sus textos y fotos hasta 30 días sin volver a leerlos
-- (https://developers.google.com/my-business/content/policies): lo que deja de leerse pierde el texto y la
-- foto. Que ese cliente ya dejó su reseña, sus estrellas y el día son un dato del taller y se quedan.
--
-- Sin llave foránea al cliente a propósito, como en `whatsapp_review_requests`: restaurar un respaldo borra
-- y vuelve a poner clientes, y no debe olvidar de quién es cada reseña.
--
-- Prueba: supabase/tests/who_already_left_a_review.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261227000000_who_already_left_a_review.sql

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. Las reseñas
-- ---------------------------------------------------------------------------

create table public.google_reviews (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  source text not null default 'google',
  author_name text,
  author_key text,
  review_key text,
  author_url text,
  author_photo_url text,
  stars smallint,
  comment text,
  reply text,
  replied_at timestamptz,
  reviewed_at timestamptz,
  reviewed_precision text not null default 'time',
  read_at timestamptz,
  gone_at timestamptz,
  customer_id uuid,
  match_basis text,
  matched_by uuid,
  matched_at timestamptz,
  not_customer_ids uuid[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint google_reviews_source check (source in ('google', 'person')),
  constraint google_reviews_stars check (stars between 1 and 5),
  constraint google_reviews_precision check (reviewed_precision in ('time', 'month', 'year')),
  constraint google_reviews_basis check (match_basis in ('asked', 'visit', 'name', 'person')),
  constraint google_reviews_match check ((customer_id is null) = (match_basis is null)),
  constraint google_reviews_shape check (
    case source when 'google' then author_name is not null and stars is not null
                else customer_id is not null and match_basis = 'person' end)
);

create unique index google_reviews_author on public.google_reviews (tenant_id, author_key) where author_key is not null;
create unique index google_reviews_review on public.google_reviews (tenant_id, review_key) where review_key is not null;
create unique index google_reviews_told on public.google_reviews (tenant_id, customer_id) where source = 'person';
create index google_reviews_customer on public.google_reviews (tenant_id, customer_id) where customer_id is not null;

comment on table public.google_reviews is
  'Las reseñas de Google del local y de qué cliente es cada una (customer_id). Quien ya la dejó no vuelve a recibir el pedido de reseña. source = person: alguien del equipo anotó que ese cliente ya la dejó, sin saber cuál es.';
comment on column public.google_reviews.stars is 'Estrellas, de 1 a 5.';
comment on column public.google_reviews.author_key is 'La persona en Google Maps (el número de su perfil); una persona deja una sola reseña por local.';
comment on column public.google_reviews.review_key is 'El id de la reseña en Google Business Profile, con la cuenta conectada.';
comment on column public.google_reviews.reviewed_precision is 'time: se sabe el día y la hora. month o year: Google sólo dijo «hace 5 meses» o «hace 2 años».';
comment on column public.google_reviews.read_at is 'La última vez que Google la mostró. A los 30 días sin leerla se borran su texto y su foto.';
comment on column public.google_reviews.gone_at is 'Ya no aparece en Google.';
comment on column public.google_reviews.match_basis is
  'Cómo se supo de quién es. asked: se le había pedido esos días. visit: vino esos días. name: sólo por el nombre. person: lo dijo alguien del equipo.';
comment on column public.google_reviews.not_customer_ids is 'Clientes que una persona descartó para esta reseña.';

alter table public.google_reviews enable row level security;
create policy google_reviews_staff_read on public.google_reviews
  for select to authenticated
  using (coalesce(tenant_id = any ((select public.rls_member_tenant_ids())::uuid[]), false));
revoke all on public.google_reviews from public, anon, authenticated;
grant select on public.google_reviews to authenticated;
grant all on public.google_reviews to service_role;

alter table public.google_business_connections
  add column reviews_read_at timestamptz,
  add column reviews_error text;
comment on column public.google_business_connections.reviews_read_at is 'La última vez que se leyeron todas las reseñas con esta cuenta.';

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || E'\n    (''De qué cliente es cada reseña de Google. Sigue vigente: restaurar un trabajo no la toca.'',\n'
    || '      array[''google_reviews'']),');
end
$policy$;

-- ---------------------------------------------------------------------------
-- 2. De quién es una reseña
-- ---------------------------------------------------------------------------

create function public.google_review_name_words_internal(p_name text)
returns text[]
language sql
immutable parallel safe
set search_path = pg_catalog, public
as $$
  -- Las palabras de un nombre, en orden, sin tildes ni partículas: «Mª Ofelia de la Serna» → maria, ofelia, serna.
  select coalesce(array_agg(case when part.word = 'ma' then 'maria' else part.word end order by part.n), '{}'::text[])
    from regexp_split_to_table(
           public.search_text_fold(replace(replace(p_name, 'ª', 'a'), 'º', 'o')), '[^a-z0-9]+') with ordinality as part(word, n)
   where length(part.word) >= 2
     and part.word not in ('de', 'del', 'la', 'las', 'los', 'da', 'di', 'do', 'dos');
$$;

create function public.google_review_name_fit_internal(p_author text[], p_customer text[])
returns integer
language sql
immutable parallel safe
set search_path = pg_catalog, public
as $$
  -- Cuánto calzan el nombre de Google y el del cliente:
  -- 3: uno contiene entero al otro, con dos palabras o más («Cirilo Marte», «Cirilo Marte Lindor»).
  -- 2: lo mismo, con una letra distinta en una palabra larga («Orquezza», «Orqueza»).
  -- 1: el nombre de pila, y nada lo contradice salvo el apellido («Ofelia»; «Olga Inés» con otro apellido).
  -- 0: no calzan.
  with sides as (
    select case when cardinality(p_author) <= cardinality(p_customer) then p_author else p_customer end as small,
           case when cardinality(p_author) <= cardinality(p_customer) then p_customer else p_author end as large
  ), sums as (
    select count(*) as words,
           count(*) filter (where word = any (sides.large)) as same,
           count(*) filter (where word = any (sides.large) or exists (
             select 1 from unnest(sides.large) other
              where length(word) >= 5 and length(other) >= 5 and abs(length(word) - length(other)) <= 1
                and public.levenshtein(word, other) <= 1)) as almost
      from sides cross join lateral unnest(sides.small) word
  )
  select case
           when words >= 2 and same = words then 3
           when words >= 2 and almost = words then 2
           when p_author[1] = p_customer[1] and (words = 1 or same >= 2) then 1
           else 0
         end
    from sums;
$$;

create function public.google_review_customer_internal(p_review public.google_reviews)
returns table (customer_id uuid, basis text)
language sql
stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with asking as (
    select public.google_review_name_words_internal(p_review.author_name) as words,
           case p_review.reviewed_precision when 'time' then p_review.reviewed_at
             else date_trunc(p_review.reviewed_precision, p_review.reviewed_at) end as since,
           case p_review.reviewed_precision when 'time' then p_review.reviewed_at + interval '10 minutes'
             when 'month' then date_trunc('month', p_review.reviewed_at) + interval '1 month'
             else date_trunc('year', p_review.reviewed_at) + interval '1 year' end as until
  ), people as (
    select c.id, coalesce(public.normalize_whatsapp_phone(c.phone), c.id::text) as person,
           public.google_review_name_fit_internal(asking.words, public.google_review_name_words_internal(c.name)) as fit,
           asking.since, asking.until
      from asking
      join public.customers c on c.tenant_id = p_review.tenant_id
     where not public.is_test_name_internal(c.name)
       and not c.id = any (p_review.not_customer_ids)
       -- Sólo se comparan los que comparten alguna palabra.
       and exists (select 1 from unnest(asking.words) word where strpos(public.search_text_fold(c.name), word) > 0)
  ), known as (
    select people.*,
           (select max(request.created_at) from public.whatsapp_review_requests request
             where request.tenant_id = p_review.tenant_id and request.status = 'sent' and request.customer_id = people.id
               and request.created_at between people.since - interval '30 days' and people.until) as asked_at,
           exists (select 1 from public.mechanic_jobs job
                    cross join lateral (values (job.arrival_date), (job.completed_at), (job.delivered_at)) seen(at)
                    where job.tenant_id = p_review.tenant_id and job.customer_id = people.id and job.deleted_at is null
                      and seen.at between people.since - interval '60 days' and people.until + interval '1 day')
             or exists (select 1 from public.sales_invoices sale
                         where sale.tenant_id = p_review.tenant_id and sale.customer_id = people.id
                           and sale.date between people.since - interval '60 days' and people.until + interval '1 day') as came
      from people
     where people.fit > 0
  ), ranked as (
    select known.id, known.person,
           case
             when known.fit >= 2 and known.asked_at is not null then 1
             when known.fit >= 2 and known.came then 2
             -- Sólo el nombre de pila: se le pidió hasta tres días antes.
             when known.fit = 1 and known.asked_at >= known.since - interval '3 days' then 3
             when known.fit = 3 then 4
           end as place
      from known
  ), best as (
    select ranked.* from ranked where ranked.place = (select min(place) from ranked)
  )
  -- Dos fichas con el mismo celular son la misma persona; dos personas, ninguna.
  select (array_agg(best.id order by best.id))[1],
         case min(best.place) when 2 then 'visit' when 4 then 'name' else 'asked' end
    from best
  having count(distinct best.person) = 1;
$$;

create function public.match_google_reviews_internal(p_tenant_id uuid)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_review public.google_reviews;
  v_found record;
  v_count integer := 0;
begin
  -- Un cliente que ya no existe (se borró o se unió a otro) deja su reseña por reconocer.
  delete from public.google_reviews review
   where review.tenant_id = p_tenant_id and review.source = 'person'
     and not exists (select 1 from public.customers c where c.tenant_id = review.tenant_id and c.id = review.customer_id);
  update public.google_reviews review
     set customer_id = null, match_basis = null, matched_by = null, matched_at = null, updated_at = now()
   where review.tenant_id = p_tenant_id and review.customer_id is not null
     and not exists (select 1 from public.customers c where c.tenant_id = review.tenant_id and c.id = review.customer_id);

  for v_review in
    select * from public.google_reviews review
     where review.tenant_id = p_tenant_id and review.source = 'google' and review.customer_id is null
       and review.reviewed_at is not null
  loop
    select * into v_found from public.google_review_customer_internal(v_review);
    if v_found.customer_id is not null then
      update public.google_reviews
         set customer_id = v_found.customer_id, match_basis = v_found.basis, matched_by = null, matched_at = now(), updated_at = now()
       where id = v_review.id;
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Lo que se lee de Google
-- ---------------------------------------------------------------------------

create function public.google_reviews_due_v1(p_tenant_id uuid default null)
returns boolean
language sql
stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Toca leerlas una vez al día, al recién conectar la cuenta de Google, y apenas Google avisa por correo
  -- que hay una nueva.
  select exists (
    select 1
      from public.website_settings place
      left join public.website_settings synced
        on synced.tenant_id = place.tenant_id and synced.key = 'google_reviews_last_synced_at'
      cross join lateral (
        select case when pg_input_is_valid(synced.value, 'timestamptz') then synced.value::timestamptz end as at) last
     where place.key = 'google_maps_place_id' and btrim(place.value) <> ''
       and (p_tenant_id is null or place.tenant_id = p_tenant_id)
       and (last.at is null or last.at < now() - interval '23 hours'
         or exists (select 1 from public.google_business_connections account
                     where account.tenant_id = place.tenant_id and account.vault_secret_id is not null
                       and account.reviews_read_at is null and account.reviews_error is null)
         or exists (select 1 from public.mail_messages mail
                     where mail.tenant_id = place.tenant_id and mail.kind = 'review' and mail.received_at > last.at)));
$$;

create function public.note_google_reviews_v1(
  p_tenant_id uuid,
  p_reviews jsonb,
  p_complete boolean default false,
  p_error text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_started timestamptz := clock_timestamp();
  v_item record;
  v_id uuid;
  v_new integer := 0;
begin
  -- Una lectura a la vez por taller.
  perform pg_advisory_xact_lock(hashtextextended('google_reviews:' || p_tenant_id, 0));

  for v_item in
    select nullif(btrim(item.author_name), '') as author_name, nullif(item.author_key, '') as author_key,
           nullif(item.review_key, '') as review_key, nullif(item.author_url, '') as author_url,
           nullif(item.author_photo_url, '') as author_photo_url, item.stars,
           nullif(btrim(item.comment), '') as comment, nullif(btrim(item.reply), '') as reply, item.replied_at, item.reviewed_at
      from jsonb_to_recordset(coalesce(p_reviews, '[]'::jsonb)) as item(
        author_name text, author_key text, review_key text, author_url text, author_photo_url text, stars smallint,
        comment text, reply text, replied_at timestamptz, reviewed_at timestamptz)
     where nullif(btrim(item.author_name), '') is not null and item.stars between 1 and 5 and item.reviewed_at is not null
  loop
    -- La misma reseña llega por dos lados (lo público y la cuenta del local) con ids distintos: si le falta
    -- uno, es la del mismo nombre.
    select review.id into v_id
      from public.google_reviews review
     where review.tenant_id = p_tenant_id and review.source = 'google'
       and (review.review_key = v_item.review_key
         or review.author_key = v_item.author_key
         or ((review.review_key is null or v_item.review_key is null)
             and (review.author_key is null or v_item.author_key is null)
             and public.search_text_fold(review.author_name) = public.search_text_fold(v_item.author_name)))
     order by (review.review_key = v_item.review_key) is true desc, (review.author_key = v_item.author_key) is true desc,
              abs(extract(epoch from review.reviewed_at - v_item.reviewed_at)) nulls last
     limit 1;

    if v_id is null then
      insert into public.google_reviews (
        tenant_id, author_name, author_key, review_key, author_url, author_photo_url, stars, comment, reply, replied_at,
        reviewed_at, read_at)
      values (
        p_tenant_id, v_item.author_name, v_item.author_key, v_item.review_key, v_item.author_url, v_item.author_photo_url,
        v_item.stars, v_item.comment, v_item.reply, v_item.replied_at, v_item.reviewed_at, now());
      v_new := v_new + 1;
    else
      update public.google_reviews review
         set author_name = v_item.author_name,
             author_key = coalesce(v_item.author_key, review.author_key),
             review_key = coalesce(v_item.review_key, review.review_key),
             author_url = coalesce(v_item.author_url, review.author_url),
             author_photo_url = coalesce(v_item.author_photo_url, review.author_photo_url),
             stars = v_item.stars,
             comment = v_item.comment,
             -- Lo público no trae la respuesta del local.
             reply = case when v_item.review_key is null then review.reply else v_item.reply end,
             replied_at = case when v_item.review_key is null then review.replied_at else v_item.replied_at end,
             reviewed_at = v_item.reviewed_at,
             reviewed_precision = 'time',
             read_at = now(),
             gone_at = null,
             updated_at = now()
       where review.id = v_id;
    end if;
  end loop;

  if p_complete then
    update public.google_reviews review
       set gone_at = now(), updated_at = now()
     where review.tenant_id = p_tenant_id and review.source = 'google' and review.gone_at is null
       and (review.read_at is null or review.read_at < v_started - interval '1 minute');
    update public.google_business_connections
       set reviews_read_at = now(), reviews_error = null
     where tenant_id = p_tenant_id;
  elsif p_error is not null then
    update public.google_business_connections set reviews_error = left(p_error, 60) where tenant_id = p_tenant_id;
  end if;

  update public.google_reviews review
     set comment = null, author_photo_url = null, reply = null, updated_at = now()
   where review.tenant_id = p_tenant_id and review.read_at < now() - interval '30 days'
     and (review.comment is not null or review.author_photo_url is not null or review.reply is not null);

  return jsonb_build_object('new', v_new, 'matched', public.match_google_reviews_internal(p_tenant_id));
end;
$$;

-- La lectura pasa de una vez al día a mirar cada hora si toca. La llamada (con su clave) queda igual.
do $cron$
declare
  v_job record;
  v_command text;
begin
  select * into v_job from cron.job where jobname = 'google-public-data-refresh-daily';
  if v_job.jobid is null then return; end if;
  v_command := rtrim(v_job.command, E'; \n\t');
  if v_command not ilike '%net.http_post(%' or v_command ilike '%google_reviews_due_v1%' then
    raise exception 'Revisar la tarea google-public-data-refresh-daily';
  end if;
  perform cron.schedule('google-public-data-refresh-daily', '17 * * * *',
    v_command || E'\nwhere public.google_reviews_due_v1();');
end
$cron$;

-- ---------------------------------------------------------------------------
-- 4. No se le vuelve a pedir
-- ---------------------------------------------------------------------------

create function public.customer_left_google_review_internal(p_tenant_id uuid, p_customer_id uuid, p_phone text)
returns boolean
language sql
stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Él, o la misma persona en otra ficha (el mismo celular).
  select exists (
    select 1
      from public.google_reviews review
      left join public.customers reviewer on reviewer.tenant_id = review.tenant_id and reviewer.id = review.customer_id
     where review.tenant_id = p_tenant_id
       and review.customer_id is not null
       and (review.customer_id = p_customer_id or public.normalize_whatsapp_phone(reviewer.phone) = p_phone));
$$;

do $patch$
declare
  v_body text;
  v_before text := $old$    elsif exists (
      select 1 from public.whatsapp_review_requests r
       where r.tenant_id = v_row.tenant_id
         and r.status = 'sent'
         and r.created_at > p_now - interval '365 days'$old$;
begin
  select pg_get_functiondef(p.oid) into v_body from pg_proc p
   where p.oid = 'public.process_whatsapp_review_requests_v1(timestamptz)'::regprocedure
     and md5(p.prosrc) = '7d5624315fb511d048c7fa40f99e448e';
  if v_body is null or cardinality(string_to_array(v_body, v_before)) <> 2 then
    raise exception 'Revisar la versión instalada de process_whatsapp_review_requests_v1';
  end if;
  execute replace(v_body, v_before, $new$    elsif public.customer_left_google_review_internal(v_row.tenant_id, v_row.customer_id, v_phone) then
      v_reason := 'already_reviewed';
$new$ || v_before);
end
$patch$;
comment on function public.process_whatsapp_review_requests_v1(timestamptz) is
  'Pide por WhatsApp una reseña de Google a quien retiró su bicicleta (3 h a 3 días después, 10-20 h de Chile, una vez al año por cliente y nunca a quien ya la dejó).';

-- ---------------------------------------------------------------------------
-- 5. Lo que ve y corrige el equipo
-- ---------------------------------------------------------------------------

create function public.google_review_shop_internal()
returns uuid
language plpgsql
stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if not coalesce(v_tenant = any (public.rls_member_tenant_ids()), false) then
    raise insufficient_privilege using message = 'google_reviews_denied';
  end if;
  return v_tenant;
end;
$$;

create function public.google_review_json_internal(p_review public.google_reviews)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $$
  select jsonb_build_object(
    'id', p_review.id, 'source', p_review.source, 'author_name', p_review.author_name, 'author_url', p_review.author_url,
    'stars', p_review.stars, 'comment', p_review.comment, 'reviewed_at', p_review.reviewed_at,
    'reviewed_precision', p_review.reviewed_precision, 'basis', p_review.match_basis);
$$;

create function public.customer_google_review_v1(p_customer_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.google_review_shop_internal();
  v_phone text;
  v_review public.google_reviews;
  v_asked record;
begin
  select public.normalize_whatsapp_phone(c.phone) into v_phone
    from public.customers c where c.tenant_id = v_tenant and c.id = p_customer_id;
  if not found then return null; end if;

  select review.* into v_review
    from public.google_reviews review
    left join public.customers reviewer on reviewer.tenant_id = review.tenant_id and reviewer.id = review.customer_id
   where review.tenant_id = v_tenant and review.customer_id is not null
     and (review.customer_id = p_customer_id or public.normalize_whatsapp_phone(reviewer.phone) = v_phone)
   order by (review.source = 'google') desc, (review.customer_id = p_customer_id) desc, review.reviewed_at desc nulls last
   limit 1;

  select request.created_at as at, coalesce(message.metadata ->> 'whatsapp_status' = 'read', false) as was_read into v_asked
    from public.whatsapp_review_requests request
    left join public.messages message on message.tenant_id = request.tenant_id and message.id = request.message_id
   where request.tenant_id = v_tenant and request.status = 'sent'
     and (request.customer_id = p_customer_id or request.phone = v_phone)
   order by request.created_at desc
   limit 1;

  return jsonb_build_object(
    'review', case when v_review.id is not null then public.google_review_json_internal(v_review) end,
    'asked_at', v_asked.at,
    'asked_read', coalesce(v_asked.was_read, false));
end;
$$;
comment on function public.customer_google_review_v1(uuid) is
  'La reseña de Google de un cliente (null si no la ha dejado) y cuándo se le pidió.';

create function public.google_reviews_without_customer_v1(p_customer_id uuid default null)
returns jsonb
language plpgsql
stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.google_review_shop_internal();
  v_words text[];
  v_read_at timestamptz;
  v_result jsonb;
begin
  -- Primero las que más se le parecen: por el nombre, o porque llegó al rato de que leyó el pedido.
  select public.google_review_name_words_internal(c.name) into v_words
    from public.customers c where c.tenant_id = v_tenant and c.id = p_customer_id;
  select (message.metadata ->> 'whatsapp_status_updated_at')::timestamptz into v_read_at
    from public.whatsapp_review_requests request
    join public.messages message on message.tenant_id = request.tenant_id and message.id = request.message_id
   where request.tenant_id = v_tenant and request.status = 'sent' and request.customer_id = p_customer_id
     and message.metadata ->> 'whatsapp_status' = 'read'
     and pg_input_is_valid(message.metadata ->> 'whatsapp_status_updated_at', 'timestamptz')
   order by request.created_at desc
   limit 1;

  select coalesce(jsonb_agg(public.google_review_json_internal(review)
           || jsonb_build_object('minutes_after_read', hint.minutes)
           order by coalesce(hint.fit, 0) desc, hint.minutes nulls last, review.reviewed_at desc nulls last), '[]'::jsonb)
    into v_result
    from public.google_reviews review
    cross join lateral (
      select public.google_review_name_fit_internal(public.google_review_name_words_internal(review.author_name), v_words) as fit,
             case when review.reviewed_precision = 'time' and review.reviewed_at between v_read_at and v_read_at + interval '1 day'
               then ceil(extract(epoch from review.reviewed_at - v_read_at) / 60)::integer end as minutes) hint
   where review.tenant_id = v_tenant and review.source = 'google' and review.customer_id is null and review.gone_at is null
     and not coalesce(p_customer_id = any (review.not_customer_ids), false);
  return v_result;
end;
$$;
comment on function public.google_reviews_without_customer_v1(uuid) is
  'Las reseñas de Google que no se sabe de qué cliente son. Con un cliente, primero las que más se le parecen.';

create function public.set_google_review_customer_v1(p_review_id uuid, p_customer_id uuid default null)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.google_review_shop_internal();
  v_before uuid;
begin
  -- Sin cliente, la reseña no era de quien decía: no se le vuelve a poner sola.
  select review.customer_id into v_before
    from public.google_reviews review
   where review.id = p_review_id and review.tenant_id = v_tenant and review.source = 'google'
     for update;
  if not found then raise exception 'google_review_missing' using errcode = 'P0002'; end if;
  if p_customer_id is not null then
    perform 1 from public.customers c where c.tenant_id = v_tenant and c.id = p_customer_id;
    if not found then raise exception 'customer_missing' using errcode = 'P0002'; end if;
    delete from public.google_reviews told
     where told.tenant_id = v_tenant and told.source = 'person' and told.customer_id = p_customer_id;
  end if;
  update public.google_reviews review
     set customer_id = p_customer_id,
         match_basis = case when p_customer_id is not null then 'person' end,
         matched_by = auth.uid(),
         matched_at = now(),
         updated_at = now(),
         not_customer_ids = case
           when p_customer_id is not null then array_remove(review.not_customer_ids, p_customer_id)
           when v_before is not null and not v_before = any (review.not_customer_ids) then review.not_customer_ids || v_before
           else review.not_customer_ids end
   where review.id = p_review_id;
end;
$$;

create function public.mark_google_review_left_v1(p_customer_id uuid, p_left boolean)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.google_review_shop_internal();
begin
  -- El cliente ya la dejó y no se sabe cuál es, o Google no la muestra.
  if p_left then
    perform 1 from public.customers c where c.tenant_id = v_tenant and c.id = p_customer_id;
    if not found then raise exception 'customer_missing' using errcode = 'P0002'; end if;
    insert into public.google_reviews (tenant_id, source, customer_id, match_basis, matched_by, matched_at)
    values (v_tenant, 'person', p_customer_id, 'person', auth.uid(), now())
    on conflict (tenant_id, customer_id) where source = 'person' do nothing;
  else
    delete from public.google_reviews told
     where told.tenant_id = v_tenant and told.source = 'person' and told.customer_id = p_customer_id;
  end if;
end;
$$;

-- La lista de clientes: la vista «Con reseña» y las estrellas de cada uno.
do $patch$
declare
  c record;
  v_body text;
begin
  select pg_get_functiondef(p.oid) into v_body from pg_proc p
   where p.oid = 'public.customer_directory_page_v1(jsonb)'::regprocedure and md5(p.prosrc) = '5c31bb3df2d817b570e0111e2b585e6c';
  if v_body is null then raise exception 'Revisar la versión instalada de customer_directory_page_v1'; end if;
  for c in select * from (values
    ($a$if selected not in ('active','workshop','owed','all') then$a$,
     $b$if selected not in ('active','workshop','owed','reviewed','all') then$b$),
    ($a$  ), directory as materialized ($a$,
     $b$  ), reviews as (
    select distinct on (customer_id) customer_id, stars as review_stars, comment as review_comment,
      reviewed_at as review_at, reviewed_precision as review_precision
    from public.google_reviews where tenant_id=shop and customer_id is not null
    order by customer_id, source, reviewed_at desc nulls last
  ), directory as materialized ($b$),
    ($a$      j.customer_id is not null or b.customer_id is not null or s.customer_id is not null as active,$a$,
     $b$      j.customer_id is not null or b.customer_id is not null or s.customer_id is not null as active,
      g.customer_id is not null as reviewed, g.review_stars, g.review_comment, g.review_at, g.review_precision,$b$),
    ($a$    left join debt d on d.customer_id=p.id
$a$,
     $b$    left join debt d on d.customer_id=p.id
    left join reviews g on g.customer_id=p.id
$b$),
    ($a$      case when selected='owed' then owed end desc,$a$,
     $b$      case when selected='owed' then owed end desc,
      case when selected='reviewed' then review_at end desc nulls last,$b$),
    ($a$ when 'owed' then owed is not null else true end$a$,
     $b$ when 'owed' then owed is not null
      when 'reviewed' then reviewed else true end$b$),
    ($a$      count(*) filter(where owed is not null) as owed_count,$a$,
     $b$      count(*) filter(where owed is not null) as owed_count,
      count(*) filter(where reviewed) as reviewed_count,$b$),
    ($a$'paid',w.paid,'owed_invoices',$a$,
     $b$'paid',w.paid,'review',case when w.reviewed then jsonb_build_object('stars',w.review_stars,
        'comment',w.review_comment,'reviewed_at',w.review_at,'reviewed_precision',w.review_precision) end,
      'owed_invoices',$b$),
    ($a$    'owed_count',t.owed_count,$a$,
     $b$    'reviewed_count',t.reviewed_count,
    'google_reviews',(select jsonb_build_object('total',count(*),'without_customer',count(*) filter(where customer_id is null),
        'average',round(avg(stars),1))
      from public.google_reviews where tenant_id=shop and source='google' and gone_at is null),
    'owed_count',t.owed_count,$b$)
  ) v(antes, despues) loop
    if cardinality(string_to_array(v_body, c.antes)) <> 2 then
      raise exception 'customer_directory_page_v1: no calza %', left(c.antes, 60);
    end if;
    v_body := replace(v_body, c.antes, c.despues);
  end loop;
  execute v_body;
end
$patch$;

-- ---------------------------------------------------------------------------
-- 6. Quién llama a qué
-- ---------------------------------------------------------------------------

revoke all on function
  public.google_review_name_words_internal(text), public.google_review_name_fit_internal(text[], text[]),
  public.google_review_customer_internal(public.google_reviews), public.match_google_reviews_internal(uuid),
  public.google_reviews_due_v1(uuid), public.note_google_reviews_v1(uuid, jsonb, boolean, text),
  public.customer_left_google_review_internal(uuid, uuid, text), public.google_review_shop_internal(),
  public.google_review_json_internal(public.google_reviews), public.customer_google_review_v1(uuid),
  public.google_reviews_without_customer_v1(uuid), public.set_google_review_customer_v1(uuid, uuid),
  public.mark_google_review_left_v1(uuid, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.google_reviews_due_v1(uuid), public.note_google_reviews_v1(uuid, jsonb, boolean, text)
  to service_role;
grant execute on function
  public.customer_google_review_v1(uuid), public.google_reviews_without_customer_v1(uuid),
  public.set_google_review_customer_v1(uuid, uuid), public.mark_google_review_left_v1(uuid, boolean)
  to authenticated;

commit;
