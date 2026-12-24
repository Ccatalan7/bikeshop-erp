-- Read-back de 20261224100000: la regla está puesta, no queda ningún aviso de
-- prueba y los demás siguen ahí.
select 1 / (count(*) = 2)::integer as la_regla_esta_puesta
  from pg_trigger
 where tgenabled = 'O'
   and ((tgrelid = 'public.erp_notifications'::regclass and tgname = 'trg_erp_notifications_skip_tests')
     or (tgrelid = 'public.online_orders'::regclass and tgname = 'trg_online_order_test_withdraws_notices'));

select 1 / (count(*) = 0)::integer as no_queda_ningun_aviso_de_prueba
  from public.erp_notifications notice
 where public.erp_notice_is_test_internal(notice);

select 1 / (count(*) > 1000)::integer as los_demas_avisos_siguen
  from public.erp_notifications
 where tenant_id = '5443b130-cc28-45af-a420-cd500b288890';

select 1 / (count(*) = 4)::integer as reconoce_los_nombres
  from (values ('Test', true), (' prueba interna', true), ('Testarossa', false), (null, false)) ejemplo(nombre, es_prueba)
 where public.is_test_name_internal(ejemplo.nombre) = ejemplo.es_prueba;

select 1 / (count(*) = 0)::integer as nadie_de_afuera_la_llama
  from (values ('public.is_test_name_internal(text)'),
               ('public.erp_notice_is_test_internal(public.erp_notifications)'),
               ('public.erp_notifications_skip_tests()'),
               ('public.online_order_test_withdraws_its_notices()'),
               ('public.mechanic_job_is_test_fixture_internal(text,text,text,text,text,text,text,text,integer,text)')) f(firma)
 cross join (values ('anon'), ('authenticated')) quien(rol)
 where has_function_privilege(quien.rol, f.firma, 'execute');
