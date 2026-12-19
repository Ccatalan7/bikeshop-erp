-- 20261219071000. Sólo datos sintéticos, con dos talleres en una misma conexión.
begin;
select plan(12);
set local timezone = 'UTC';
select ok((select bool_and(l.lanname='plpgsql'
       and p.proconfig is not null
       and not has_function_privilege('anon',p.oid,'execute')
       and not has_function_privilege('authenticated',p.oid,'execute')
       and not has_function_privilege('service_role',p.oid,'execute'))
    from (values
    ('public.chat_review_action_json_internal(public.chat_review_actions)'),
    ('public.chat_review_quoted_message_internal(uuid,uuid[],text)')
    ) e(fn)
    join pg_proc p on p.oid=e.fn::regprocedure
    join pg_language l on l.oid=p.prolang),
    'las funciones internas conservan el plan y siguen cerradas al cliente');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local session_replication_role=replica;
create function pg_temp.fixture(n int) returns uuid language sql immutable as $$
  select ('facedead-2026-4900-a500-'||lpad(n::text,12,'0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone)
select pg_temp.fixture(n), 'Taller de ejemplo '||n, 'taller-ficticio-'||n||'@example.invalid', 'America/Santiago'
from generate_series(1,2) n;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
                       raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.fixture(n+10),'authenticated','authenticated','ejemplo-'||n||'@example.invalid',
       '',now(),'{}','{}',now(),now() from generate_series(1,2) n;
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
select pg_temp.fixture(n+10),pg_temp.fixture(n),'admin','{}',true from generate_series(1,2) n;
insert into public.customers(id,tenant_id,name,is_active)
select pg_temp.fixture(n+20),pg_temp.fixture(n),'Contacto sintético '||n,true from generate_series(1,2) n;
insert into public.bikes(id,tenant_id,customer_id,brand,model)
select pg_temp.fixture(n+30),pg_temp.fixture(n),pg_temp.fixture(n+20),'Serie','Modelo '||n
from generate_series(1,2) n;
create function pg_temp.identify(staff int) returns void language plpgsql as $$
declare
  account uuid := pg_temp.fixture(staff+10);
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub',account,'role','authenticated')::text,true);
  perform set_config('request.jwt.claim.sub',coalesce(account::text,''),true);
end $$;
insert into public.mechanic_jobs (id,tenant_id,job_number,customer_id,bike_id,job_type,quotation_status,
    quotation_valid_until,status,priority,client_request,created_by,discount_amount,deleted_at)
select pg_temp.fixture(1000+n),pg_temp.fixture(shop),'LAB-'||n,pg_temp.fixture(20+shop),pg_temp.fixture(30+shop),
       'quotation','pending',now()+interval '7 days','DIAGNOSTICO','NORMAL','Ajustar',pg_temp.fixture(10+shop),
       case when n%3=0 then 7 else 0 end,case when n=2 then now() end
  from generate_series(1,11) n cross join lateral (select case when n=1 then 2 else 1 end shop) s;
insert into public.mechanic_job_items(id,tenant_id,job_id,product_name,item_type,quantity,
       unit_price,total_price,location_key,created_at)
select pg_temp.fixture(2000+n*10+line),pg_temp.fixture(case when n=1 then 2 else 1 end),
       pg_temp.fixture(1000+n),case line when 1 then 'Ajuste de rueda' when 2 then 'Funda' else 'Limpieza' end,
       case line when 2 then 'product' else 'service' end, line, 10, 10*line,'none',
       now()-make_interval(mins=>5-line)
  from generate_series(1,11) n cross join generate_series(1,3) line;
insert into public.conversations(id,tenant_id,type,channel,counterparty_type)
select pg_temp.fixture(5000+n),pg_temp.fixture(case when n=1 then 2 else 1 end),
       'support','whatsapp','customer' from generate_series(1,4) n;
insert into public.messages(id,tenant_id,conversation_id,content,message_direction,created_at)
select pg_temp.fixture(6000+n*10+i),pg_temp.fixture(case when n=1 then 2 else 1 end),pg_temp.fixture(5000+n),
       case when i=1 then 'Podemos revisar la bicicleta' else 'Gracias' end,
       case when i=1 then 'inbound' else 'outbound' end,now()-make_interval(hours=>3-i)
  from generate_series(1,4) n cross join generate_series(1,2) i;
insert into public.whatsapp_conversation_bindings(id,tenant_id,conversation_id,channel_id,customer_id,
    external_wa_id,external_phone_number,contact_name)
select pg_temp.fixture(7000+n),pg_temp.fixture(shop),pg_temp.fixture(5000+n),pg_temp.fixture(7100+n),
       pg_temp.fixture(20+shop),'5690000000'||n,'5690000000'||n,'Contacto sintético '||shop
  from generate_series(1,4) n cross join lateral (select case when n=1 then 2 else 1 end shop) s;
insert into public.chat_reviews (id,tenant_id,conversation_id,state,to_sequence,finished_at)
select pg_temp.fixture(8000+n),pg_temp.fixture(case when n=1 then 2 else 1 end),pg_temp.fixture(5000+n),
       'done',2,now()-interval '10 minutes' from generate_series(1,4) n;
-- Se excluyen las propuestas pendientes de cierre para que repetir una lectura sea observable.
insert into public.chat_review_actions(id,tenant_id,review_id,conversation_id,job_id,kind,confidence,quote,
         reason,evidence_message_ids,state,created_at,payload,result,applied_auto)
select pg_temp.fixture(9000+n),pg_temp.fixture(case when chat=1 then 2 else 1 end),
       pg_temp.fixture(8000+chat),pg_temp.fixture(5000+chat),
       case when n%7<>0 then pg_temp.fixture(1000+case when n=1 then 1 else 3+(n%9) end) end,
       case when n%3=0 then 'task' else 'deadline' end,
       'alta',case when n%2=0 then 'revisar la bicicleta' else 'No aparece' end,'Prueba',
       array[pg_temp.fixture(6001+chat*10),pg_temp.fixture(6002+chat*10)],
       case when n%5=0 then 'skipped' when n%7=0 then 'failed' else 'applied' end,
       now()-make_interval(mins=>n),jsonb_build_object('n',n),'{}',true
from generate_series(1,13) n cross join lateral (select case when n=1 then 1 else 2+n%3 end chat) s;
set local session_replication_role=origin;
-- Referencias anteriores a 071000. La ficha anterior llama a su propia versión
-- de la búsqueda de mensajes. No se reemplazan funciones públicas para comparar.
CREATE OR REPLACE FUNCTION pg_temp.previous_message(p_tenant_id uuid, p_message_ids uuid[], p_quote text)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select message.id
    from public.messages message
   where message.tenant_id = p_tenant_id and message.id = any (p_message_ids)
   order by position(btrim(regexp_replace(public.unaccent(lower(coalesce(p_quote, ''))), '[^a-z0-9$]+', ' ', 'g'))
                  in btrim(regexp_replace(public.unaccent(lower(coalesce(message.content, ''))), '[^a-z0-9$]+', ' ', 'g'))) > 0 desc,
            array_position(p_message_ids, message.id) desc
   limit 1
$function$;

CREATE OR REPLACE FUNCTION pg_temp.previous_action(p_action public.chat_review_actions)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_action.id,
    'kind', p_action.kind,
    'confidence', p_action.confidence,
    'state', p_action.state,
    'quote', p_action.quote,
    'reason', p_action.reason,
    'payload', p_action.payload,
    'result', p_action.result,
    'before', p_action.before,
    'conversation_id', p_action.conversation_id,
    'created_at', p_action.created_at,
    'applied_at', p_action.applied_at,
    'applied_auto', p_action.applied_auto,
    'applied_by_name', case when p_action.applied_by is not null then
      public.erp_actor_display_name(p_action.applied_by, p_action.tenant_id)
    end,
    'undone_at', p_action.undone_at,
    'dismissed_at', p_action.dismissed_at,
    'apply_error', p_action.apply_error,
    'job', (
      select jsonb_strip_nulls(jsonb_build_object(
               'id', job.id,
               'number', job.job_number,
               'status', job.status,
               'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''),
               'deadline', job.deadline,
               'quotation_status', job.quotation_status,
               'total', public.workshop_notice_quote_total_internal(job)
             ))
        from public.mechanic_jobs job
        left join public.bikes bike
          on bike.id = job.bike_id
         and bike.tenant_id = job.tenant_id
       where job.tenant_id = p_action.tenant_id
         and job.id = p_action.job_id
    ),
    'customer', (
      select jsonb_build_object('id', customer.id, 'name', customer.name)
        from public.whatsapp_conversation_bindings binding
        join public.customers customer
          on customer.id = binding.customer_id
         and customer.tenant_id = binding.tenant_id
       where binding.tenant_id = p_action.tenant_id
         and binding.conversation_id = p_action.conversation_id
       order by binding.last_inbound_at desc nulls last
       limit 1
    ),
    'evidence', (
      select jsonb_build_object(
               'message_id', message.id,
               'at', message.created_at,
               'from', case message.message_direction
                 when 'inbound' then 'cliente' else 'taller' end
             )
        from public.messages message
       where message.tenant_id = p_action.tenant_id
         and message.id = pg_temp.previous_message(
               p_action.tenant_id, p_action.evidence_message_ids, p_action.quote)
    ),
    'task', (
      select jsonb_build_object('id', task.id, 'status', task.status)
        from public.smart_tasks task
       where task.tenant_id = p_action.tenant_id
         and p_action.kind = 'task'
         and task.id::text = p_action.result->>'task_id'
    )
  ));
$function$;

select is((select count(*) from public.chat_review_actions a
            where a.tenant_id in (pg_temp.fixture(1),pg_temp.fixture(2))
              and public.chat_review_quoted_message_internal(a.tenant_id,a.evidence_message_ids,a.quote)
                  is not distinct from pg_temp.previous_message(a.tenant_id,a.evidence_message_ids,a.quote)),
          13::bigint, 'mismo mensaje de respaldo en las acciones de ambos talleres');
select is((select count(*) from public.chat_review_actions a
            where a.tenant_id in (pg_temp.fixture(1),pg_temp.fixture(2))
              and public.chat_review_action_json_internal(a) is not distinct from pg_temp.previous_action(a)),
          13::bigint, 'cada ficha coincide con la función anterior, incluida la evidencia');

-- Valores esperados a partir de los datos de prueba. El primer mensaje contiene la cita de las
-- acciones pares. En las impares ninguna coincide y debe salir el último.
create temp table expected_actions as
select n, chat, job, jsonb_build_object(
   'id', pg_temp.fixture(9000+n),
   'kind', case when n%3=0 then 'task' else 'deadline' end,
   'confidence','alta','state',state,
   'quote',case when n%2=0 then 'revisar la bicicleta' else 'No aparece' end,
   'reason','Prueba','payload',jsonb_build_object('n',n),'result','{}'::jsonb,
   'conversation_id',pg_temp.fixture(5000+chat),
   'created_at',now()-make_interval(mins=>n),'applied_auto',true,
   'customer',jsonb_build_object('id',pg_temp.fixture(20+shop),'name','Contacto sintético '||shop),
   'evidence',jsonb_build_object(
     'message_id',pg_temp.fixture(6000+chat*10+msg),
     'at',now()-make_interval(hours=>3-msg),'from',case msg when 1 then 'cliente' else 'taller' end)
   ) || case when job is null then '{}'::jsonb else jsonb_build_object(
       'job',jsonb_build_object('id',pg_temp.fixture(1000+job),'number','LAB-'||job,
         'status','DIAGNOSTICO','bike','Serie Modelo '||shop,'quotation_status','pending',
         'total',case when job%3=0 then 53 else 60 end)) end as answer, state
from generate_series(1,13) n
cross join lateral (select case when n=1 then 1 else 2+n%3 end chat,
   case when n=1 then 2 else 1 end shop,
   case when n%7<>0 then case when n=1 then 1 else 3+n%9 end end job,
   case when n%2=0 then 1 else 2 end msg,
   case when n%5=0 then 'skipped' when n%7=0 then 'failed' else 'applied' end state) ids;
grant select on expected_actions to authenticated;
select is((select count(*) from expected_actions e join public.chat_review_actions a
            on a.id=pg_temp.fixture(9000+e.n) and public.chat_review_action_json_internal(a)=e.answer),
   13::bigint,'se conserva el JSON de cada propuesta, con y sin trabajo y con ambas firmas de mensaje');
select is(public.chat_review_quoted_message_internal(pg_temp.fixture(1),
   array[pg_temp.fixture(6011)],'revisar'), null::uuid,'un mensaje de otro taller no acredita la cita');
select is(public.chat_review_quoted_message_internal(pg_temp.fixture(1),
   '{}'::uuid[],'sin mensaje'), null::uuid,'la ausencia de evidencia sigue siendo nula');

set local role authenticated;
select pg_temp.identify(1);
select is(public.chat_review_overview_v1(pg_temp.fixture(1))->'items',
  (select jsonb_agg(answer order by n) from expected_actions where chat<>1),
  'el resumen conserva el orden descendente, incluidas las descartadas');
select is(public.chat_review_notes_v1(pg_temp.fixture(1),pg_temp.fixture(5002)),
  jsonb_build_object('items',(select jsonb_agg(answer order by n desc)
       from expected_actions where chat=2 and state<>'skipped')),
  'el chat conserva las notas visibles en orden ascendente');
select is(public.chat_review_notes_v1(pg_temp.fixture(1),null,pg_temp.fixture(1007)),
  jsonb_build_object('items',(select jsonb_agg(answer order by n desc)
      from expected_actions where job=7 and state<>'skipped')),
  'el trabajo conserva sus propias notas');
select pg_temp.identify(2);
select throws_ok($$ select public.chat_review_overview_v1(pg_temp.fixture(1)) $$,
  '42501','chat_review_not_allowed','el plan ya usado no abre el resumen de otro taller');
select throws_ok($$ select public.chat_review_notes_v1(pg_temp.fixture(1),pg_temp.fixture(5002)) $$,
  '42501','chat_review_not_allowed','el plan tampoco abre sus notas');
select is(public.chat_review_notes_v1(pg_temp.fixture(2),pg_temp.fixture(5001)),
  jsonb_build_object('items',(select jsonb_agg(answer) from expected_actions where chat=1)),
  'la segunda persona ve el contenido de su propio taller');
reset role;
select * from finish();
rollback;
