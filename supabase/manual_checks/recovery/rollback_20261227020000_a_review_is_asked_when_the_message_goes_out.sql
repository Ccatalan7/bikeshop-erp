-- Vuelta atrás de 20261227020000_a_review_is_asked_when_the_message_goes_out.sql. La app publicada con ella no
-- anota los pedidos a mano: vuelven a contar sólo los automáticos.
begin;
set local lock_timeout = '5s';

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

do $patch$
declare
  v_body text;
  v_before text := $old$    elsif exists (
      select 1 from public.google_review_asks_internal(v_row.tenant_id, v_row.customer_id, v_phone) ask
       where ask.asked_at > p_now - interval '365 days') then$old$;
begin
  select pg_get_functiondef(p.oid) into v_body from pg_proc p
   where p.oid = 'public.process_whatsapp_review_requests_v1(timestamptz)'::regprocedure;
  if cardinality(string_to_array(v_body, v_before)) <> 2 then
    raise exception 'Revisar la versión instalada de process_whatsapp_review_requests_v1';
  end if;
  execute replace(v_body, v_before, $new$    elsif exists (
      select 1 from public.whatsapp_review_requests r
       where r.tenant_id = v_row.tenant_id
         and r.status = 'sent'
         and r.created_at > p_now - interval '365 days'
         and (r.customer_id = v_row.customer_id or r.phone = v_phone)) then$new$);
end
$patch$;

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

drop function public.google_review_asks_internal(uuid, uuid, text);
commit;
