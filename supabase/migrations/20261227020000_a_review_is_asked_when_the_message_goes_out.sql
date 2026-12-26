-- Una reseña está pedida cuando el mensaje salió (20261227010000). Pedirla a mano la anotaba la pantalla al
-- apretar el botón, y ahí el mensaje todavía puede no salir: sin conversación en las últimas 24 horas se
-- abren las plantillas y no se manda nada, y WhatsApp rechaza algunos (2 de los 94 automáticos). Quien quedaba
-- anotado sin haberlo recibido no volvía a recibirlo en un año.
--
-- Ahora no se anota: se lee de los mensajes. Cuenta el de una entrega y el que manda una persona desde el
-- chat, con el enlace o con la plantilla, mientras WhatsApp no lo haya rechazado.
--
-- Prueba: supabase/tests/who_already_left_a_review.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261227020000_a_review_is_asked_when_the_message_goes_out.sql

begin;
set local lock_timeout = '5s';

create function public.google_review_asks_internal(p_tenant_id uuid, p_customer_id uuid, p_phone text default null)
returns table (asked_at timestamptz, read_at timestamptz)
language sql
stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with asks as (
    -- Después de una entrega.
    select request.created_at as at, request.message_id
      from public.whatsapp_review_requests request
     where request.tenant_id = p_tenant_id and request.status = 'sent'
       and (request.customer_id = p_customer_id or request.phone = p_phone)
    union all
    -- Desde su chat.
    select message.created_at, message.id
      from public.whatsapp_conversation_bindings chat
      join public.messages message on message.tenant_id = chat.tenant_id and message.conversation_id = chat.conversation_id
     where chat.tenant_id = p_tenant_id and (chat.customer_id = p_customer_id or chat.external_wa_id = p_phone)
       and message.message_direction = 'outbound' and message.external_provider = 'whatsapp'
       and (message.metadata ->> 'template_name' like 'resena\_google\_%'
            or message.content ~ 'g\.page/r/\S+/review|search\.google\.com/local/writereview')
  )
  select asks.at,
         case when message.metadata ->> 'whatsapp_status' = 'read'
                and pg_input_is_valid(message.metadata ->> 'whatsapp_status_updated_at', 'timestamptz')
           then (message.metadata ->> 'whatsapp_status_updated_at')::timestamptz end
    from asks
    left join public.messages message on message.tenant_id = p_tenant_id and message.id = asks.message_id
   where message.external_status is distinct from 'failed';
$$;
comment on function public.google_review_asks_internal(uuid, uuid, text) is
  'Las veces que se le pidió la reseña de Google a un cliente y el mensaje salió, sola o a mano, y cuándo lo leyó.';
revoke all on function public.google_review_asks_internal(uuid, uuid, text) from public, anon, authenticated, service_role;

create or replace function public.google_review_customer_internal(p_review public.google_reviews)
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
           (select max(ask.asked_at) from public.google_review_asks_internal(p_review.tenant_id, people.id) ask
             where ask.asked_at between people.since - interval '30 days' and people.until) as asked_at,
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

create or replace function public.customer_google_review_v1(p_customer_id uuid)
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

  select ask.asked_at, ask.read_at into v_asked
    from public.google_review_asks_internal(v_tenant, p_customer_id, v_phone) ask
   order by ask.asked_at desc
   limit 1;

  return jsonb_build_object(
    'review', case when v_review.id is not null then public.google_review_json_internal(v_review) end,
    'asked_at', v_asked.asked_at,
    'asked_read', v_asked.read_at is not null);
end;
$$;

create or replace function public.google_reviews_without_customer_v1(p_customer_id uuid default null)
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
  select ask.read_at into v_read_at
    from public.google_review_asks_internal(v_tenant, p_customer_id) ask
   where ask.read_at is not null
   order by ask.asked_at desc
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

do $patch$
declare
  v_body text;
  v_before text := $old$    elsif exists (
      select 1 from public.whatsapp_review_requests r
       where r.tenant_id = v_row.tenant_id
         and r.status = 'sent'
         and r.created_at > p_now - interval '365 days'
         and (r.customer_id = v_row.customer_id or r.phone = v_phone)) then$old$;
begin
  select pg_get_functiondef(p.oid) into v_body from pg_proc p
   where p.oid = 'public.process_whatsapp_review_requests_v1(timestamptz)'::regprocedure
     and md5(p.prosrc) = '5f950a35cf3f45f05178b841ca7d6fab';
  if v_body is null or cardinality(string_to_array(v_body, v_before)) <> 2 then
    raise exception 'Revisar la versión instalada de process_whatsapp_review_requests_v1';
  end if;
  execute replace(v_body, v_before, $new$    elsif exists (
      select 1 from public.google_review_asks_internal(v_row.tenant_id, v_row.customer_id, v_phone) ask
       where ask.asked_at > p_now - interval '365 days') then$new$);
end
$patch$;

-- Lo que anotaba la pantalla.
drop function public.note_google_review_asked_v1(uuid);
alter table public.whatsapp_review_requests
  drop constraint whatsapp_review_requests_origin,
  alter column job_id set not null,
  alter column delivery_event_id set not null;
comment on column public.whatsapp_review_requests.job_id is null;

commit;
