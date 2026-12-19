-- 20261219069000. Se ejecutan las dos definiciones anteriores en pg_temp.
-- La copia de los hechos llama a la copia de los trabajos. Se compara cada
-- columna y la posición de cada fila, bajo el rol de la app. Datos sintéticos.
begin;
select no_plan();
select ok((
  select bool_and(l.lanname='plpgsql' and not p.prosecdef and p.provolatile='s'
                  and p.proconfig is not distinct from array['search_path=public, pg_temp']
                  and has_function_privilege('authenticated',p.oid,'execute')
                  and not has_function_privilege('anon',p.oid,'execute'))
    from pg_proc p join pg_language l on l.oid=p.prolang
    where p.oid in ('public.conversation_jobs_v1(uuid)'::regprocedure,
                    'public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure)
), 'ambas lecturas guardan el plan, son estables y mantienen los permisos y la RLS de quien consulta');

select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
create function pg_temp.cid(n int) returns uuid language sql immutable as $$
  select ('ec690000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
insert into public.tenants(id,shop_name,owner_email,timezone)
select pg_temp.cid(n),'Prueba '||n,'lectura-'||n||'@example.invalid','America/Santiago'
from generate_series(1,2) n;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
    raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.cid(n),'authenticated','authenticated','lectura-'||n||'@example.invalid',
       '',now(),'{}','{}',now(),now()
from generate_series(11,14) n;
delete from public.user_profiles where user_id in (select pg_temp.cid(n) from generate_series(11,14) n);
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
select pg_temp.cid(n),pg_temp.cid(case when n=12 then 2 else 1 end),
       case when n=13 then 'mechanic' else 'admin' end,'{}',n<>14
from generate_series(11,14) n;

-- Cada chat reúne un trabajo vinculado y otro abierto del cliente, sin vínculo.
set local session_replication_role = replica;
create temp table sample(n int,shop uuid,customer uuid,chat uuid) on commit drop;
insert into sample
select n,pg_temp.cid(case when n=2 then 2 else 1 end),pg_temp.cid(1000+n),pg_temp.cid(2000+n)
from generate_series(1,10) n;
insert into public.customers(id,tenant_id,name,is_active)
select customer,shop,'Contacto '||n,true from sample;
insert into public.conversations(id,tenant_id,type,channel,counterparty_type,title,status,created_by)
select chat,shop,'support','whatsapp','customer','Conversación '||n,'active',null from sample;
insert into public.conversation_contexts(conversation_id,context_type,context_id,is_primary,tenant_id,added_at)
select chat,'customer',customer,true,shop,now()-interval '3 days' from sample;
insert into public.mechanic_jobs(id,tenant_id,job_number,customer_id,job_type,status,status_id,
    priority,client_request,total_cost,created_by,updated_at)
select pg_temp.cid(3000+n*10+i),shop,'T-'||n||'-'||i,customer,'service',s.code,s.id,
       'NORMAL','Revisión',250*i,pg_temp.cid(case when n=2 then 12 else 11 end),now()-i*interval '1 hour'
from sample cross join generate_series(1,3) i
join public.job_statuses s on s.code=case when i=2 then 'EN_CURSO' else 'ENTREGADO' end
where s.tenant_id=shop;
insert into public.conversation_contexts(conversation_id,context_type,context_id,is_primary,tenant_id,added_at)
select chat,'job',pg_temp.cid(3001+n*10),false,shop,now()-interval '1 day' from sample;
insert into public.mechanic_job_approvals(tenant_id,job_id,scope,channel,approved_total,
  approved_at,operation_key,evidence,undone_at,undo_reason)
select shop,pg_temp.cid(3001+n*10),case when i=3 then 'change' else 'quote' end,'phone',250*i,
       now()-(5-i)*interval '2 hours','chat-'||n||'-'||i,
       case when i=1 then '{"backfill":true}' else '{}' end::jsonb,
       case when i<3 then now()-(5-i)*interval '2 hours'+interval '15 minutes' end,
       case when i<3 then 'Corrección' end
from sample cross join generate_series(1,3) i;
insert into public.mechanic_job_timeline(id,tenant_id,job_id,event_type,new_value,created_at)
select pg_temp.cid(10000+n*1000+i),shop,pg_temp.cid(3001+n*10+(i%3)),
       'status_changed','EN_CURSO',now()-i*interval '1 minute'
from sample cross join generate_series(1,9) i;
insert into public.messages(id,conversation_id,tenant_id,content,type,metadata,message_direction)
select pg_temp.cid(40000+n*100+i),chat,shop,'mensaje','text',jsonb_build_object('amount',case when n=3 then 'inválido' else '250.50' end),'inbound'
from sample cross join generate_series(1,20) i;
insert into public.workshop_customer_notices(tenant_id,job_id,customer_id,kind,channel,source_id,
    source_at,recipient,state,available_at,expires_at,sent_at,message_id)
select shop,pg_temp.cid(3001+n*10),customer,'quote_ready','whatsapp',pg_temp.cid(3001+n*10),
       now()-interval '9 hours','+56900000000','sent',now()-interval '9 hours',
       now()+interval '1 day',now()-interval '9 hours',case when n=4 then null when n=5 then pg_temp.cid(40201) else pg_temp.cid(40001+n*100) end
from sample;
set local session_replication_role = origin;

create function pg_temp.as_operator(n int) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub',coalesce(pg_temp.cid(n)::text,''),true);
  perform set_config('request.jwt.claims',case when n is null then '{}' else
    jsonb_build_object('sub',pg_temp.cid(n),'role','authenticated')::text end,true);
end
$$;

-- Lecturas SQL de 20261207110000 y 20261207121000, sólo en la sesión.
create or replace function pg_temp.previous_jobs(p_conversation_id uuid)
returns table (
  job_id uuid,
  job_number text,
  is_primary boolean,
  linked boolean,
  linked_at timestamptz,
  is_open boolean,
  status_id uuid,
  status_code text,
  status_name text,
  status_color text,
  stage text,
  bike_label text,
  bike_count integer,
  workflow_kind text,
  quotation_status text,
  job_total numeric,
  invoice_id uuid,
  invoice_number text,
  invoice_status text,
  total numeric,
  paid numeric,
  balance numeric,
  approval_id uuid,
  approval_scope text,
  approval_channel text,
  approved_total numeric,
  approved_at timestamptz,
  arrival_date timestamptz,
  updated_at timestamptz,
  customer_id uuid,
  customer_name text,
  customer_phone text
)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with conversation as (
    select c.id, c.tenant_id
    from public.conversations c
    where c.id = p_conversation_id
      and c.tenant_id = public.user_tenant_id()
  ),
  contexts as (
    select cc.context_type, cc.context_id, cc.is_primary, cc.added_at
    from public.conversation_contexts cc
    join conversation
      on conversation.id = cc.conversation_id
     and conversation.tenant_id = cc.tenant_id
  ),
  -- El cliente del chat: su vínculo principal; si no, el de la conexión de
  -- WhatsApp; si el principal es un trabajo, el cliente de ese trabajo.
  chat_customer as (
    select coalesce(
      (select ctx.context_id from contexts ctx
        where ctx.is_primary and ctx.context_type = 'customer'
        limit 1),
      (select binding.customer_id
         from public.whatsapp_conversation_bindings binding
         join conversation
           on conversation.id = binding.conversation_id
          and conversation.tenant_id = binding.tenant_id
        where binding.customer_id is not null
        limit 1),
      (select job.customer_id
         from contexts ctx
         join conversation on true
         join public.mechanic_jobs job
           on job.id = ctx.context_id
          and job.tenant_id = conversation.tenant_id
        where ctx.is_primary and ctx.context_type = 'job'
        limit 1)
    ) as customer_id
  ),
  linked_jobs as (
    select ctx.context_id as job_id,
           bool_or(coalesce(ctx.is_primary, false)) as is_primary,
           max(ctx.added_at) as linked_at
    from contexts ctx
    where ctx.context_type = 'job'
    group by ctx.context_id
  ),
  customer_open_jobs as (
    select job.id as job_id
    from public.mechanic_jobs job
    join conversation on conversation.tenant_id = job.tenant_id
    join chat_customer on chat_customer.customer_id = job.customer_id
    left join public.job_statuses status
      on status.id = job.status_id
     and status.tenant_id = job.tenant_id
    where job.deleted_at is null
      and coalesce(status.stage, '') <> 'cerrado'
      and not exists (
        select 1 from linked_jobs linked where linked.job_id = job.id
      )
  ),
  candidates as (
    select linked.job_id, linked.is_primary, true as linked, linked.linked_at
    from linked_jobs linked
    union all
    select open_job.job_id, false, false, null::timestamptz
    from customer_open_jobs open_job
  )
  select
    job.id,
    job.job_number,
    candidates.is_primary,
    candidates.linked,
    candidates.linked_at,
    coalesce(status.stage, '') <> 'cerrado',
    job.status_id,
    coalesce(status.code, job.status),
    status.name,
    status.color,
    status.stage,
    coalesce(
      nullif(btrim(coalesce(bike.brand, '') || ' ' || coalesce(bike.model, '')), ''),
      nullif(btrim(coalesce(first_bike.brand, '') || ' ' || coalesce(first_bike.model, '')), ''),
      nullif(btrim(coalesce(subject.name, '')), ''),
      nullif(btrim(coalesce(job.subject_notes, '')), '')
    ),
    greatest(
      coalesce(bikes.bike_count, 0),
      case when job.bike_id is not null then 1 else 0 end
    )::integer,
    job.workflow_kind,
    job.quotation_status,
    coalesce(job.total_cost, 0),
    invoice.id,
    invoice.invoice_number,
    invoice.status,
    amounts.total,
    amounts.paid,
    greatest(amounts.total - amounts.paid, 0),
    approval.id,
    approval.scope,
    approval.channel,
    approval.approved_total,
    approval.approved_at,
    job.arrival_date,
    job.updated_at,
    job.customer_id,
    customer.name,
    customer.phone
  from candidates
  join conversation on true
  join public.mechanic_jobs job
    on job.id = candidates.job_id
   and job.tenant_id = conversation.tenant_id
   and job.deleted_at is null
  left join public.job_statuses status
    on status.id = job.status_id
   and status.tenant_id = job.tenant_id
  left join public.customers customer
    on customer.id = job.customer_id
   and customer.tenant_id = job.tenant_id
  left join public.bikes bike
    on bike.id = job.bike_id
   and bike.tenant_id = job.tenant_id
  left join lateral (
    select count(*)::integer as bike_count,
           (array_agg(job_bike.bike_id order by job_bike.order_index, job_bike.created_at))[1]
             as first_bike_id
    from public.mechanic_job_bikes job_bike
    where job_bike.job_id = job.id
      and job_bike.tenant_id = job.tenant_id
  ) bikes on true
  left join public.bikes first_bike
    on bike.id is null
   and first_bike.id = bikes.first_bike_id
   and first_bike.tenant_id = job.tenant_id
  left join public.job_subjects subject
    on subject.id = job.subject_id
   and subject.tenant_id = job.tenant_id
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
  cross join lateral (
    select
      coalesce(invoice.total, job.total_cost, 0) as total,
      coalesce(
        invoice.paid_amount,
        case
          when invoice.id is null and coalesce(job.is_paid, false)
            then coalesce(job.total_cost, 0)
          else 0
        end
      ) as paid
  ) amounts
  left join lateral (
    select a.id, a.scope, a.channel, a.approved_total, a.approved_at
    from public.mechanic_job_approvals a
    where a.tenant_id = job.tenant_id
      and a.job_id = job.id
      and a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ) approval on true
  order by
    candidates.is_primary desc,
    (coalesce(status.stage, '') <> 'cerrado') desc,
    job.updated_at desc nulls last
  limit 50
$$;

create or replace function pg_temp.previous_events(
  p_conversation_id uuid,
  p_since timestamptz default null
)
returns table (
  event_id text,
  job_id uuid,
  job_number text,
  kind text,
  label text,
  amount numeric,
  occurred_at timestamptz
)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with chat_jobs as (
    select jobs.job_id, jobs.job_number
    from pg_temp.previous_jobs(p_conversation_id) jobs
  ),
  tenant as (
    select public.user_tenant_id() as id
  ),
  events as (
    -- Presupuesto enviado.
    select
      'quote:' || notice.id::text as event_id,
      notice.job_id,
      'quote_sent'::text as kind,
      null::text as label,
      case
        when card.metadata->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
          then (card.metadata->>'amount')::numeric
      end as amount,
      notice.sent_at as occurred_at
    from public.workshop_customer_notices notice
    join chat_jobs on chat_jobs.job_id = notice.job_id
    join tenant on tenant.id = notice.tenant_id
    left join public.messages card
      on card.id = notice.message_id
     and card.tenant_id = notice.tenant_id
    where notice.kind = 'quote_ready'
      and notice.state = 'sent'
      and notice.sent_at is not null
    union all
    -- Aprobado, con su canal y su monto.
    select
      'approval:' || approval.id::text,
      approval.job_id,
      case when approval.scope = 'change' then 'change_approved' else 'approved' end,
      public.mechanic_job_approval_channel_label(approval.channel),
      approval.approved_total,
      approval.approved_at
    from public.mechanic_job_approvals approval
    join chat_jobs on chat_jobs.job_id = approval.job_id
    join tenant on tenant.id = approval.tenant_id
    where not (coalesce(approval.evidence->>'backfill', '') = 'true'
               and approval.undone_at is not null)
    union all
    -- La aprobación deshecha queda como su propia línea.
    select
      'approval_undone:' || approval.id::text,
      approval.job_id,
      'approval_undone',
      public.mechanic_job_approval_channel_label(approval.channel),
      approval.approved_total,
      approval.undone_at
    from public.mechanic_job_approvals approval
    join chat_jobs on chat_jobs.job_id = approval.job_id
    join tenant on tenant.id = approval.tenant_id
    where approval.undone_at is not null
      and coalesce(approval.evidence->>'backfill', '') <> 'true'
    union all
    -- Cambio de estado, con el nombre del estado del taller.
    select
      'status:' || timeline.id::text,
      timeline.job_id,
      'status',
      coalesce(status.name, nullif(btrim(timeline.new_value::text), '')),
      null::numeric,
      timeline.created_at
    from public.mechanic_job_timeline timeline
    join chat_jobs on chat_jobs.job_id = timeline.job_id
    join tenant on tenant.id = timeline.tenant_id
    left join public.job_statuses status
      on status.tenant_id = timeline.tenant_id
     and status.code = nullif(btrim(timeline.new_value::text), '')
    where timeline.event_type = 'status_changed'
  )
  -- Los 300 más nuevos, en el orden en que pasaron.
  select recent.*
  from (
    select
      events.event_id,
      events.job_id,
      chat_jobs.job_number,
      events.kind,
      events.label,
      events.amount,
      events.occurred_at
    from events
    join chat_jobs on chat_jobs.job_id = events.job_id
    where events.occurred_at is not null
      and (p_since is null or events.occurred_at >= p_since)
    order by events.occurred_at desc
    limit 300
  ) recent
  order by recent.occurred_at
$$;

-- Devolver exactamente las mismas filas y en el mismo orden, también con
-- fechas de corte y después de cambiar de persona en esta misma conexión.
create function pg_temp.same_reads(who int, chat int, since_time timestamptz, expected int, expected_jobs int default null)
returns setof text language plpgsql as $$
declare
  before_jobs jsonb;
  after_jobs jsonb;
  before_events jsonb;
  after_events jsonb;
  explanation text := format('cuenta %s · chat %s · %s',coalesce(who::text,'vacía'),chat,
    coalesce(since_time::text,'desde el inicio'));
begin
  perform pg_temp.as_operator(who);
  set local role authenticated;
  select jsonb_agg(to_jsonb(j)-'ordinality' order by ordinality) into before_jobs
    from pg_temp.previous_jobs(pg_temp.cid(chat)) with ordinality j;
  select jsonb_agg(to_jsonb(e)-'ordinality' order by ordinality) into before_events
    from pg_temp.previous_events(pg_temp.cid(chat),since_time) with ordinality e;
  select jsonb_agg(to_jsonb(j)-'ordinality' order by ordinality) into after_jobs
    from public.conversation_jobs_v1(pg_temp.cid(chat)) with ordinality j;
  select jsonb_agg(to_jsonb(e)-'ordinality' order by ordinality) into after_events
    from public.conversation_job_events_v1(pg_temp.cid(chat),since_time) with ordinality e;
  reset role;

  return next is(after_jobs,before_jobs,'trabajos · '||explanation);
  return next is(after_events,before_events,'hechos · '||explanation);
  return next is(coalesce(jsonb_array_length(after_jobs),0),
    coalesce(expected_jobs,case when expected>0 then 2 else 0 end),'visibilidad de trabajos · '||explanation);
  return next is(coalesce(jsonb_array_length(after_events),0),expected,'cantidad de hechos · '||explanation);
end
$$;

select pg_temp.same_reads(11,2001,null,10);
select pg_temp.same_reads(11,2001,now()-interval '4 minutes',3);
select pg_temp.same_reads(11,2002,null,0);
select pg_temp.same_reads(12,2002,null,10);
select pg_temp.same_reads(12,2001,null,0);
select pg_temp.same_reads(13,2001,null,10);
select pg_temp.same_reads(14,2001,null,0);
select pg_temp.same_reads(null,2001,null,0);
select pg_temp.same_reads(11,2099,null,0);
select pg_temp.same_reads(11,2001,null,10);

-- Una tarjeta inválida, ausente o de otro taller deja sólo el hecho.
select pg_temp.same_reads(11,2003,null,10);
select pg_temp.same_reads(11,2004,null,10);
select pg_temp.same_reads(11,2005,null,10);
set local role authenticated;
select is((select jsonb_agg(e.amount order by n)
             from unnest(array[1,3,4,5]) n
             cross join lateral public.conversation_job_events_v1(pg_temp.cid(2000+n)) e
            where e.kind='quote_sent'),
          '[250.50,null,null,null]'::jsonb,'sólo la tarjeta visible con monto válido aporta precio');
reset role;

-- El corte incluye exactamente el instante solicitado. Puede no quedar
-- ningún hecho y seguir habiendo trabajos.
select pg_temp.same_reads(11,2001,now(),0,2);

-- Orden de los 300 hechos recientes y de la selección de 50 trabajos.
-- Los instantes distintos evitan imponer un desempate ajeno al contrato.
set local session_replication_role = replica;
insert into public.mechanic_job_timeline(tenant_id,job_id,event_type,new_value,created_at)
select shop, pg_temp.cid(3012), 'status_changed','EN_CURSO',now()-i*interval '1 second'-interval '100 ms'
from sample cross join generate_series(1,302) i where n=1;
set local session_replication_role = origin;
select pg_temp.same_reads(11,2001,null,300);

set local session_replication_role = replica;
insert into public.mechanic_jobs(id,tenant_id,job_number,customer_id,job_type,status,status_id,
    priority,client_request,total_cost,created_by,updated_at)
select pg_temp.cid(9000+i),shop,'T-L-'||i,customer,'service',s.code,s.id,
       'NORMAL','Ajuste',100+i,pg_temp.cid(11),now()-(i+2)*interval '1 hour'
from sample cross join generate_series(1,51) i
join public.job_statuses s on s.code='EN_CURSO'
where s.tenant_id=shop and n=1;
set local session_replication_role = origin;
select pg_temp.same_reads(11,2001,null,300,50);
select pg_temp.same_reads(12,2001,null,0);

select * from finish();
rollback;
