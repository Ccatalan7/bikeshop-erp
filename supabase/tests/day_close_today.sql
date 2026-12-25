-- La misma bandeja antes, durante y después del cierre. Datos sintéticos.
begin;
select no_plan();
set local timezone = 'America/Santiago';
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
create function pg_temp.k(n integer) returns uuid immutable language sql as $$
  select ('dca70000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;

insert into public.tenants(id,shop_name,owner_email,timezone,is_active)
values (pg_temp.k(1),'Taller cierre','cierre-hoy@example.invalid','America/Santiago',true),
       (pg_temp.k(2),'Taller vecino','vecino-cierre@example.invalid','America/Santiago',true);
-- El reloj es el de hoy y hoy puede ser feriado: el 25 de diciembre dejó esta prueba en rojo.
delete from public.workshop_calendar_days where tenant_id in (pg_temp.k(1), pg_temp.k(2));
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values (pg_temp.k(3),'authenticated','authenticated','operador-cierre@example.invalid','',now(),'{}','{}',now(),now());
delete from public.user_profiles where user_id = pg_temp.k(3);
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
values (pg_temp.k(3),pg_temp.k(1),'admin','{}',true);

-- La RPC pública lee el reloj de la base. El cierre de este taller siempre
-- es dentro de los próximos diez minutos (o al terminar el día local).
delete from public.website_settings where tenant_id = pg_temp.k(1) and key = 'business_hours_json';
insert into public.website_settings(tenant_id,key,value)
select pg_temp.k(1),'business_hours_json',jsonb_build_object('periods',jsonb_agg(jsonb_build_object(
  'open', jsonb_build_object('day',d,'time','0000'),
  'close',jsonb_build_object('day',d,'time',
      to_char(least(now()+interval '10 minutes',(current_date+time '23:59')::timestamptz),'HH24MI')))))::text
from generate_series(0,6) d;
insert into public.company_settings(tenant_id,key,value) values (pg_temp.k(1),'day_close_mode','off');

set local session_replication_role = replica;
insert into public.customers(id,tenant_id,name,phone,is_active)
select pg_temp.k(200+n),pg_temp.k(1),'Persona '||n,'+5691000'||lpad(n::text,4,'0'),true
  from generate_series(1,14) n;
insert into public.bikes(id,tenant_id,customer_id,brand,model)
select pg_temp.k(700+n),pg_temp.k(1),pg_temp.k(200+n),'Marca','Modelo '||n from generate_series(4,8) n;
insert into public.mechanic_jobs(id,tenant_id,job_number,customer_id,bike_id,job_type,quotation_status,
  quotation_valid_until,status,status_id,priority,client_request,total_cost,created_by,created_at,deadline)
select pg_temp.k(300+n),pg_temp.k(1),'PG-C-'||n,pg_temp.k(200+n),pg_temp.k(700+n),v.kind,
       case when v.kind = 'quotation' then 'pending' end,case when v.kind = 'quotation' then now()+interval '10 days' end,
       v.code,(select id from public.job_statuses s where s.tenant_id=pg_temp.k(1) and upper(s.code)=v.code limit 1),
       'NORMAL','Mantención',1000,pg_temp.k(3),now()-interval '2 days',
       case when n=7 then now()-interval '3 hours' when n=8 then now()+interval '1 day' end
from (values (4,'service','FINALIZADO'),(5,'service','ENTREGADO'),(6,'quotation','DIAGNOSTICO'),
             (7,'service','EN_CURSO'),(8,'service','EN_CURSO')) v(n,kind,code);
insert into public.conversations(id,tenant_id,type,channel,title,status,created_by,counterparty_type,last_message_at)
select pg_temp.k(100+n),pg_temp.k(1),'support','whatsapp','Chat '||n,'active',pg_temp.k(3),'customer',now()
  from generate_series(1,14) n;
insert into public.whatsapp_conversation_bindings(tenant_id,conversation_id,channel_id,customer_id,
  external_wa_id,external_phone_number,contact_name,last_inbound_at)
select pg_temp.k(1),pg_temp.k(100+n),pg_temp.k(4),pg_temp.k(200+n),
       '5691000'||lpad(n::text,4,'0'),'5691000'||lpad(n::text,4,'0'),'Persona '||n,now()
  from generate_series(1,14) n;

-- El 1 conserva una pregunta pendiente aunque una revisión haya visto
-- el envío antes de que se conociera el rechazo de WhatsApp.
insert into public.messages(id,conversation_id,sender_id,tenant_id,content,type,message_direction,external_status,metadata,created_at)
select pg_temp.k(500+n),pg_temp.k(100+n),null,pg_temp.k(1),'¿Hay otro color?','text','inbound',null,'{}',now()-interval '4 hours'
  from unnest(array[1,10]) n;
insert into public.messages(id,conversation_id,sender_id,tenant_id,content,type,message_direction,external_status,metadata,created_at)
select pg_temp.k(400+n),pg_temp.k(100+n),pg_temp.k(3),pg_temp.k(1),'Texto de prueba','text','outbound','failed',
       case when n between 4 and 8 then '{"source":"workshop_notice"}'::jsonb else
         '{"client_message_id":"temp-cierre","whatsapp_status_payload":{"errors":[{"code":131026}]}}'::jsonb end,
       now()-case when n=9 then interval '11 days' else interval '2 hours' end
  from generate_series(1,9) n;
insert into public.messages(id,conversation_id,sender_id,tenant_id,content,type,message_direction,external_status,metadata,created_at)
values (pg_temp.k(602),pg_temp.k(102),pg_temp.k(3),pg_temp.k(1),'Nuevo envío','text','outbound','delivered',
        '{"client_message_id":"temp-otra"}',now()-interval '1 hour'),
       (pg_temp.k(603),pg_temp.k(103),null,pg_temp.k(1),'Gracias','text','inbound',null,'{}',now()-interval '1 hour');
insert into public.chat_reviews(id,tenant_id,conversation_id,state,to_sequence,finished_at)
select pg_temp.k(601),pg_temp.k(1),pg_temp.k(101),'done',max(message_sequence),now()
  from public.messages where conversation_id=pg_temp.k(101);
insert into public.workshop_customer_notices(tenant_id,job_id,kind,channel,source_id,source_at,state,sent_at,message_id,available_at,expires_at)
select pg_temp.k(1),pg_temp.k(300+n),kind,'whatsapp',gen_random_uuid(),now(),'sent',now(),pg_temp.k(400+n),now(),now()+interval '1 day'
  from (values (4,'ready'),(5,'ready'),(6,'quote_ready'),(7,'received'),(8,'delivered')) v(n,kind);
insert into public.smart_tasks(id,tenant_id,title,status,priority,due_date,created_by,visibility,created_at)
select pg_temp.k(800+n),pg_temp.k(1),'Tarea '||n,'pending','normal',now()+days*interval '1 day',pg_temp.k(3),visibility,now()
  from (values (1,0,'team'),(2,0,'private'),(3,1,'team'),(4,1,'private'),(5,-1,'team')) v(n,days,visibility);
insert into public.customer_visits(id,tenant_id,conversation_id,customer_id,purpose,expected_from,expected_to,said,said_at)
select pg_temp.k(900+n),pg_temp.k(1),pg_temp.k(100+n),pg_temp.k(200+n),'dropoff',
       (current_date+days)::timestamptz,(current_date+days)::timestamptz,'Voy al taller',now()-interval '3 days'
  from (values (11,0),(12,1),(7,0)) v(n,days);
set local session_replication_role = origin;

select is((select string_agg(data#>>'{delivery,what}',',' order by item_key)
             from public.agent_today_undelivered_internal(pg_temp.k(1),null,now())), 'chat,ready,quote',
  'Sólo un escrito, una bici lista y un presupuesto. Salen los resueltos, retirados, viejos y avisos sin acción');
select is((select count(*)::int from public.agent_today_undelivered_internal(pg_temp.k(2),null,now())),0,
  'No se mezclan talleres');
select ok(public.agent_today_message_failed_internal('sent','{"whatsapp_status":"failed"}')
          and not public.agent_today_message_failed_internal('read','{"whatsapp_status":"failed"}'),
   'Reconoce el estado de WhatsApp y respeta la lectura confirmada');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.k(3),'role','authenticated')::text,true);
select set_config('request.jwt.claim.sub',pg_temp.k(3)::text,true);
create temp table seen(mode text primary key, result jsonb);
insert into seen values ('off',public.agent_today_v1());
update public.company_settings set value = 'shadow' where tenant_id=pg_temp.k(1) and key='day_close_mode';
insert into seen values ('shadow',public.agent_today_v1());
update public.company_settings set value = 'on' where tenant_id=pg_temp.k(1) and key='day_close_mode';
insert into seen values ('on',public.agent_today_v1());
select is((select string_agg(mode,',') from seen where result ? 'closing'),'on','Sólo on cambia la presentación');
select is((select count(distinct result->'items')::int from seen),1,'Antes de cerrar deja intactos los items de Hoy');
create temp view screen as select result->'closing' as closing,result->'items' as items from seen where mode='on';
select ok((select items @> jsonb_build_array(jsonb_build_object(
  'kind','not_delivered','group','first','conversation_id',pg_temp.k(101),
  'delivery',jsonb_build_object('what','chat','code',131026,'phone','56910000001'))) from screen),
  'El rechazo conserva código y número para llamar desde Lo primero');
select ok((select closing->'waiting_keys' ? ('chat:'||pg_temp.k(101)||':0') and
                  closing->'other_keys' ? ('not_delivered:'||pg_temp.k(401)) from screen),
   'Una respuesta fallida sigue pendiente y no se pierde la acción para resolver el rechazo');
select ok((select closing->'other_keys' ? ('task:'||pg_temp.k(801)) and
                  not (closing->'other_keys' ? ('task:'||pg_temp.k(805))) from screen),
  'Se destaca la tarea de hoy, no la vencida ayer');
select ok((select closing->'other_keys' ? ('visit:'||pg_temp.k(911)) from screen),
  'Quien quedó de venir y no vino sigue en la lista hasta el cierre');
select ok((select not (public.agent_today_closing_internal(pg_temp.k(1),current_date,closes_at-interval '31 minutes','[]') ? 'closing')
              and public.agent_today_closing_internal(pg_temp.k(1),current_date,closes_at-interval '30 minutes','[]') ? 'closing'
             from public.day_close_schedule_internal(pg_temp.k(1),current_date)), 'La franja empieza justo media hora antes');

-- La prioridad de la respuesta en Hoy no le quita el plazo a la misma
-- bici. Y si ya entró, no hay que recordarle a nadie que venga a dejarla.
create temp table overlap as
select * from public.day_close_agenda_internal(pg_temp.k(1),current_date,now(),
  jsonb_build_array(
    jsonb_build_object('item_key','chat-sobre-la-bici','kind','job_reply','sort_at',now(),'audience','shop',
      'data',jsonb_build_object('conversation_id',pg_temp.k(107),'job',
          jsonb_build_object('id',pg_temp.k(307),'stage','taller','deadline',now()-interval '3 hours'))),
    jsonb_build_object('item_key','visita-cumplida','kind','visit','sort_at',now(),'audience','shop',
      'data',jsonb_build_object('visit',jsonb_build_object('id',pg_temp.k(907),'from',now())))),null);
select is((select string_agg(bucket,',' order by bucket) from overlap where data#>>'{job,id}'=pg_temp.k(307)::text),
    'other,waiting','La respuesta y el plazo son dos pendientes distintos aunque Hoy agrupe por bici');
select ok(not exists(select from overlap where data#>>'{visit,id}'=pg_temp.k(907)::text),
    'El ingreso ya resolvió la visita de esa persona');

select is((select string_agg(a.item_key || '/' || a.bucket,',' order by a.item_key)
             from public.day_close_agenda_internal(pg_temp.k(1),current_date,now(),jsonb_build_array(
               jsonb_build_object('item_key','plazo1','kind','ask','audience','shop',
                 'data',jsonb_build_object('ask',jsonb_build_object('due',current_date-1))),
               jsonb_build_object('item_key','plazo2','kind','job_quote','audience','shop',
                 'data',jsonb_build_object('ask',jsonb_build_object('due',current_date+1))),
               jsonb_build_object('item_key','plazo3','kind','ask','audience','shop',
                 'data',jsonb_build_object('ask',jsonb_build_object('due','sin fecha')))),
               (current_date+1)::timestamptz) a
            where a.item_key like 'plazo%'),'plazo1/other,plazo2/upcoming',
   'Lo prometido por chat tiene plazo propio. Una fecha inválida no interrumpe Hoy');

select is(public.agent_today_mark_v1('chat:'||pg_temp.k(110)||':0','chat_reply','later',
    (current_date+1)::timestamptz)->>'decision','later','Se usa Dejar para después de Hoy');
create temp table photo as select public.day_close_pending_internal(
  pg_temp.k(1),current_date,clock_timestamp(),(current_date+1)::timestamptz) result;
select is((select result->>'incomplete' from photo),'false','Las fuentes respondieron');
select is((select jsonb_array_length(result->'waiting') from photo),1,'Se cuenta una vez al cliente sin respuesta');
select is((select result#>>'{waiting,0,conversation_id}' from photo),pg_temp.k(101)::text,'Es la conversación que rebotó');
select is((select result#>>'{waiting,0,since_day}' from photo), (now()-interval '4 hours')::date::text,
   'La etiqueta de día sigue el reloj del taller');
select is((select result#>>'{later,0,conversation_id}' from photo),pg_temp.k(110)::text,'La postergada se cuenta aparte');
select ok((select not (result::text like '%otro color%' or result::text like '%5691000%' or result::text like '%Texto de prueba%')
           from photo),'La foto no conserva textos del chat ni números');
select ok((select result->'other' @> jsonb_build_array(jsonb_build_object('task_id',pg_temp.k(801)),
                jsonb_build_object('job_id',pg_temp.k(307)),jsonb_build_object('conversation_id',pg_temp.k(111),'is_visit',true))
           from photo),'Se conservan el plazo, la tarea y la visita de hoy con destino');
select ok((select result->'upcoming' @> jsonb_build_array(jsonb_build_object('task_id',pg_temp.k(803)),
                jsonb_build_object('job_id',pg_temp.k(308)),jsonb_build_object('conversation_id',pg_temp.k(112),'is_visit',true))
           from photo),'Al abrir siguen los compromisos de la próxima jornada');
select ok((select position(pg_temp.k(802)::text in result::text)=0 and position(pg_temp.k(804)::text in result::text)=0
           from photo),'La foto compartida no incluye tareas privadas ni de hoy ni de mañana');

set local session_replication_role = replica;
insert into public.messages(id,conversation_id,sender_id,tenant_id,content,type,message_direction,metadata,created_at)
values (pg_temp.k(610),pg_temp.k(110),null,pg_temp.k(1),'¿Hay otra medida?','text','inbound','{}',clock_timestamp());
set local session_replication_role = origin;
select ok(public.agent_today_v1()#>'{closing,waiting_keys}' ? ('chat:'||pg_temp.k(110)||':0'),
   'Si vuelve a preguntar, reaparece aunque no haya llegado la próxima apertura');

-- Dos alternativas de la misma conversación pueden quedar vigentes incluso
-- después de reemplazar las citas anteriores. La fecha es la del taller.
set local session_replication_role = replica;
insert into public.customer_visits(id,tenant_id,conversation_id,customer_id,job_id,purpose,expected_from,expected_to,said_at)
select pg_temp.k(950+n),pg_temp.k(1),pg_temp.k(104),pg_temp.k(204),pg_temp.k(304),'pickup',
       current_date+days+at_time, current_date+days+at_time,now()-interval '1 day'
  from (values (1,0,time '14:00'),(2,0,time '22:00'),(3,1,time '14:00'),(4,1,time '22:00')) v(n,days,at_time);
set local session_replication_role = origin;
create temp table alternatives as
select * from public.day_close_agenda_internal(pg_temp.k(1),current_date,now(),jsonb_build_array(
  jsonb_build_object('item_key','fila-visible','kind','job_pickup','audience','shop',
    'data',jsonb_build_object('job',jsonb_build_object('id',pg_temp.k(304),'stage','para_retirar'),
      'visit',jsonb_build_object('id',pg_temp.k(952),'from',current_date+time '22:00')))),
  (current_date+1)::timestamptz);
select is((select string_agg(item_key,',') from alternatives
  where data#>>'{job,id}'=pg_temp.k(304)::text and bucket='other'),'fila-visible',
  'Hoy conserva su propia fila aunque haya otra cita anterior del mismo trabajo');
select is((select string_agg(item_key,',') from alternatives
  where data#>>'{job,id}'=pg_temp.k(304)::text and bucket='upcoming'),'visit:'||pg_temp.k(953),
  'Dos horarios el próximo día dan una sola visita y no se pierden por la de hoy');
select is((select string_agg(item_key,',') from public.day_close_agenda_internal(
  pg_temp.k(1),current_date,now(),'[]',null)
  where data#>>'{job,id}'=pg_temp.k(304)::text and bucket='other'),'visit:'||pg_temp.k(951),
  'Sin tarjeta de Hoy queda la primera hora de ese trabajo y día');
select is((select count(*)::int from alternatives where item_key in
  ('visit:'||pg_temp.k(911),'visit:'||pg_temp.k(912))),2,'Las visitas sin trabajo conservan cada destino');
create temp table saved_visits as select public.day_close_pending_internal(
  pg_temp.k(1),current_date,clock_timestamp(),(current_date+1)::timestamptz) as summary;
select is((select count(*)::int from saved_visits, jsonb_array_elements(summary->'other') r
  where r->>'job_id'=pg_temp.k(304)::text and r->>'kind'<>'not_delivered'),1,
  'Una sola fila de la bici en lo que quedó abierto, aparte del mensaje rechazado');
select is((select count(*)::int from saved_visits, jsonb_array_elements(summary->'upcoming') r
  where r->>'job_id'=pg_temp.k(304)::text),1,'La foto cuenta sólo una vez la bici del próximo día');

insert into public.day_closes(tenant_id,day,scheduled_at,closed_at,reason,summary)
values (pg_temp.k(1),current_date,now(),now(),'last_out','{}');
select ok(not (public.agent_today_v1() ? 'closing'),'En cuanto se guarda la foto desaparece la franja');
select * from finish();
rollback;
