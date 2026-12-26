-- Vuelta atrás de 20261227000000_who_already_left_a_review.sql. Se pierde de qué cliente es cada reseña.
begin;
set local lock_timeout = '5s';

do $cron$
declare
  v_command text;
begin
  select replace(command, E'\nwhere public.google_reviews_due_v1();', ';') into v_command
    from cron.job where jobname = 'google-public-data-refresh-daily';
  if v_command is not null then
    perform cron.schedule('google-public-data-refresh-daily', '17 8 * * *', v_command);
  end if;
end
$cron$;

do $patch$
declare
  c record;
  v_body text := pg_get_functiondef('public.customer_directory_page_v1(jsonb)'::regprocedure);
begin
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
    if cardinality(string_to_array(v_body, c.despues)) <> 2 then raise exception 'customer_directory_page_v1: no calza'; end if;
    v_body := replace(v_body, c.despues, c.antes);
  end loop;
  execute v_body;

  v_body := pg_get_functiondef('public.process_whatsapp_review_requests_v1(timestamptz)'::regprocedure);
  execute replace(v_body, $old$    elsif public.customer_left_google_review_internal(v_row.tenant_id, v_row.customer_id, v_phone) then
      v_reason := 'already_reviewed';
$old$, '');

  v_body := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  execute replace(v_body, E'\n    (''De qué cliente es cada reseña de Google. Sigue vigente: restaurar un trabajo no la toca.'',\n'
    || '      array[''google_reviews'']),', '');
end
$patch$;

drop function public.mark_google_review_left_v1(uuid, boolean);
drop function public.set_google_review_customer_v1(uuid, uuid);
drop function public.google_reviews_without_customer_v1(uuid);
drop function public.customer_google_review_v1(uuid);
drop function public.google_review_json_internal(public.google_reviews);
drop function public.google_review_shop_internal();
drop function public.customer_left_google_review_internal(uuid, uuid, text);
drop function public.note_google_reviews_v1(uuid, jsonb, boolean, text);
drop function public.google_reviews_due_v1(uuid);
drop function public.match_google_reviews_internal(uuid);
drop function public.google_review_customer_internal(public.google_reviews);
drop function public.google_review_name_fit_internal(text[], text[]);
drop function public.google_review_name_words_internal(text);
drop table public.google_reviews;
alter table public.google_business_connections drop column reviews_read_at, drop column reviews_error;
commit;
