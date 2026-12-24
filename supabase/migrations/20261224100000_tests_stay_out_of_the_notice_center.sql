-- El centro de notificaciones no cuenta las pruebas (dueño, 2026-12-24: «el
-- centro de notificaciones no debería reportar nada que sea test o prueba»).
-- Esa mañana decía «3 trabajos nuevos» y los tres eran pruebas de la recepción.
--
-- El aviso de una prueba no se guarda. Así no llega a la campana, a su número,
-- al resumen de ningún período ni al aviso que salta en pantalla, tampoco en
-- una versión anterior de la app. Lo decide una sola función: un tipo de aviso
-- nuevo queda cubierto mientras diga de qué trabajo, pago, pedido, cotización,
-- tarea o chat habla. Si la función falla, el aviso llega igual.
--
-- Qué es una prueba sigue siendo la regla de R-47. Desde hoy reconoce también
-- «Prueba», el nombre que llevaron los pedidos web y la cotización de prueba.
-- Prueba: supabase/tests/tests_stay_out_of_the_notice_center.sql
begin;
set local lock_timeout = '3s';
set local statement_timeout = '60s';

-- Una versión distinta merece una nueva comparación, no una sobrescritura.
do $guard$
declare
  changed text;
begin
  select string_agg(expected.signature, ', ') into changed
    from (values
      ('public.mechanic_job_is_test_fixture_internal(text,text,text,text,text,text,text,text,integer,text)',
       '5376d68c6ec8f2f50436b190245c7771')
    ) expected(signature, seen_hash)
    left join pg_proc p on p.oid = to_regprocedure(expected.signature)
   where p.oid is null
      or (md5(p.prosrc) <> expected.seen_hash and p.prosrc not like '%is_test_name_internal(%')
      or has_function_privilege('authenticated', p.oid, 'execute')
      or has_function_privilege('anon', p.oid, 'execute');
  if changed is not null then
    raise exception 'Revisar la regla de prueba, que cambió: %', changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. Un nombre de prueba
-- ---------------------------------------------------------------------------

create or replace function public.is_test_name_internal(p_name text)
returns boolean
language sql
immutable
parallel safe
as $$
  select lower(btrim(coalesce(p_name, ''))) ~ '^(test|prueba)( |$)'
$$;
revoke all on function public.is_test_name_internal(text) from public, anon, authenticated;
grant execute on function public.is_test_name_internal(text) to service_role;
comment on function public.is_test_name_internal(text) is
  'R-47: «Test», «Test Taller», «Prueba» o «Prueba interna». La app tiene la misma regla en isTestName (lib/shared/utils/test_records.dart).';

create or replace function public.mechanic_job_is_test_fixture_internal(
  p_job_number text,
  p_client_request text,
  p_diagnosis text,
  p_work_performed text,
  p_notes text,
  p_customer_name text,
  p_bike_brand text,
  p_bike_model text,
  p_bike_year integer,
  p_bike_serial text
)
returns boolean
language plpgsql
immutable
parallel safe
as $$
declare
  description text;
begin
  if public.is_test_name_internal(p_customer_name)
     or public.is_test_name_internal(concat_ws(' ', nullif(p_bike_brand, ''),
          nullif(p_bike_model, ''), p_bike_year::text)) then
    return true;
  end if;

  description := lower(concat_ws(' ', p_job_number, p_client_request,
    p_diagnosis, p_work_performed, p_notes, p_bike_brand, p_bike_model, p_bike_serial));
  return strpos(description, '[test') > 0
      or strpos(description, '[prueba') > 0
      or strpos(description, 'test perfil') > 0
      or strpos(description, 'test data') > 0
      or strpos(description, 'sandbox') > 0
      or strpos(description, 'dummy') > 0;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Un aviso de prueba
-- ---------------------------------------------------------------------------

create or replace function public.erp_notice_is_test_internal(p_notice public.erp_notifications)
returns boolean
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_kind text := coalesce(p_notice.entity_type, '');
  v_data jsonb := coalesce(p_notice.data, '{}'::jsonb);
  v_job_id uuid;
  v_invoice_id uuid;
  v_customer_id uuid;
begin
  -- El nombre que muestra el aviso.
  if public.is_test_name_internal(v_data ->> 'customer_name')
     or public.is_test_name_internal(v_data ->> 'supplier_name')
     or public.is_test_name_internal(v_data ->> 'product_name') then
    return true;
  end if;

  -- El trabajo del que habla: suyo, de una tarea, de su factura o de lo que el
  -- cliente tocó en su tarjeta. Si hay trabajo, él decide.
  if v_kind = 'sales_payment' then
    v_invoice_id := coalesce((v_data ->> 'invoice_id')::uuid,
      (select payment.invoice_id from public.sales_payments payment
        where payment.id = p_notice.entity_id and payment.tenant_id = p_notice.tenant_id));
    select job.id into v_job_id from public.mechanic_jobs job
     where job.invoice_id = v_invoice_id and job.tenant_id = p_notice.tenant_id;
  elsif v_kind = 'mechanic_job' then
    v_job_id := p_notice.entity_id;
  else
    v_job_id := (v_data ->> 'job_id')::uuid;
  end if;
  if v_job_id is not null then
    return coalesce((select public.job_is_test_internal(job) from public.mechanic_jobs job
                      where job.id = v_job_id and job.tenant_id = p_notice.tenant_id), false);
  end if;

  -- El pedido web marcado como prueba, y el pago de ese pedido.
  if v_kind = 'online_order' and exists (
       select 1 from public.online_orders web_order
        where web_order.id = p_notice.entity_id and web_order.tenant_id = p_notice.tenant_id
          and web_order.is_test) then
    return true;
  end if;
  if v_invoice_id is not null and exists (
       select 1 from public.online_orders web_order
        where web_order.sales_invoice_id = v_invoice_id and web_order.tenant_id = p_notice.tenant_id
          and web_order.is_test) then
    return true;
  end if;

  -- La ficha del cliente, cuando el aviso trae otro nombre o ninguno.
  v_customer_id := case
    when v_kind = 'sales_payment' then
      (select invoice.customer_id from public.sales_invoices invoice
        where invoice.id = v_invoice_id and invoice.tenant_id = p_notice.tenant_id)
    when v_kind = 'online_order' then
      (select web_order.customer_id from public.online_orders web_order
        where web_order.id = p_notice.entity_id and web_order.tenant_id = p_notice.tenant_id)
    when v_data ? 'quote_id' then
      (select quote.customer_id from public.customer_quotes quote
        where quote.id = (v_data ->> 'quote_id')::uuid and quote.tenant_id = p_notice.tenant_id)
    when v_data ? 'task_id' then
      (select task.linked_customer_id from public.smart_tasks task
        where task.id = (v_data ->> 'task_id')::uuid and task.tenant_id = p_notice.tenant_id)
    when v_kind = 'chat_review' or v_data ? 'conversation_id' then
      (select binding.customer_id from public.whatsapp_conversation_bindings binding
        where binding.tenant_id = p_notice.tenant_id
          and binding.conversation_id = coalesce((v_data ->> 'conversation_id')::uuid,
                (select review.conversation_id from public.chat_reviews review
                  where review.id = p_notice.entity_id and review.tenant_id = p_notice.tenant_id))
        order by binding.last_inbound_at desc nulls last
        limit 1)
  end;
  return exists (
    select 1 from public.customers customer
     where customer.id = v_customer_id and customer.tenant_id = p_notice.tenant_id
       and public.is_test_name_internal(customer.name));
end;
$$;
revoke all on function public.erp_notice_is_test_internal(public.erp_notifications)
  from public, anon, authenticated;
comment on function public.erp_notice_is_test_internal(public.erp_notifications) is
  'El aviso habla de una prueba: por el nombre que muestra, su trabajo, su pedido web o la ficha del cliente.';

create or replace function public.erp_notifications_skip_tests()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  if public.erp_notice_is_test_internal(new) then
    return null;
  end if;
  return new;
exception
  when others then
    -- Una falla de esta regla no deja a nadie sin su aviso.
    raise warning 'erp_notifications_skip_tests: %', sqlstate;
    return new;
end;
$$;
revoke all on function public.erp_notifications_skip_tests() from public, anon, authenticated;

drop trigger if exists trg_erp_notifications_skip_tests on public.erp_notifications;
create trigger trg_erp_notifications_skip_tests
  before insert on public.erp_notifications
  for each row execute function public.erp_notifications_skip_tests();

-- ---------------------------------------------------------------------------
-- 3. Un pedido web se marca «de prueba» después de entrar
-- ---------------------------------------------------------------------------

create or replace function public.online_order_test_withdraws_its_notices()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  delete from public.erp_notifications notification
   where notification.tenant_id = new.tenant_id
     and ((notification.entity_type = 'online_order' and notification.entity_id = new.id)
       or (notification.entity_type = 'sales_payment' and notification.entity_id in (
             select payment.id from public.sales_payments payment
              where payment.tenant_id = new.tenant_id and payment.invoice_id = new.sales_invoice_id)));
  return null;
end;
$$;
revoke all on function public.online_order_test_withdraws_its_notices() from public, anon, authenticated;

drop trigger if exists trg_online_order_test_withdraws_notices on public.online_orders;
create trigger trg_online_order_test_withdraws_notices
  after update of is_test on public.online_orders
  for each row when (new.is_test and not old.is_test)
  execute function public.online_order_test_withdraws_its_notices();

-- ---------------------------------------------------------------------------
-- 4. Los avisos de prueba que ya estaban
-- ---------------------------------------------------------------------------

delete from public.erp_notifications notification
 where public.erp_notice_is_test_internal(notification);

commit;
