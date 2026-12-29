-- Lo que toda migración deja cumplido. deploy_migration.sh lo lee en
-- producción después de las lecturas propias de cada migración y antes de
-- sellarla: si algo no se cumple, la migración no queda sellada y el
-- despliegue avisa. Sólo selects simples (el camino remoto de sólo lectura
-- no acepta bloques DO); cada 1/(case …) divide por cero cuando falla, y la
-- consulta anterior nombra qué lo rompió.
--
-- R-33 (2026-12-09): Postgres le da EXECUTE a PUBLIC (y por ahí a `anon`) a
-- toda función nueva, y `alter default privileges in schema … revoke … from
-- public` no lo quita: un default por esquema no resta lo que da el global.
-- Una función con privilegios (SECURITY DEFINER) cuya migración no lo quita
-- queda para cualquiera; así nacieron once entre agosto y diciembre. Cerrar
-- el default global rompe las funciones de ayuda de 18 suites que corren
-- como usuario, por eso la guardia está aquí. El arreglo va en la misma
-- migración, al lado de la función:
--   revoke all on function public.f(<tipos>) from public, anon, authenticated;
--   grant execute on function public.f(<tipos>) to <quien la llama>;
-- Una de disparador no se concede a nadie: Postgres no revisa EXECUTE al
-- dispararla.

select routine.oid::regprocedure as con_privilegios_y_para_public
from pg_proc routine
join pg_namespace namespace on namespace.oid = routine.pronamespace
where routine.prosecdef
  and namespace.nspname not in ('pg_catalog', 'information_schema')
  and pg_get_userbyid(routine.proowner) = 'postgres'
  and not exists (
    select 1 from pg_depend dependency
    where dependency.classid = 'pg_proc'::regclass
      and dependency.objid = routine.oid
      and dependency.deptype = 'e')
  and exists (
    select 1
    from aclexplode(coalesce(routine.proacl, acldefault('f', routine.proowner))) grant_row
    where grant_row.grantee = 0 and grant_row.privilege_type = 'EXECUTE')
order by 1;

select 1/(case when not exists (
  select 1
  from pg_proc routine
  join pg_namespace namespace on namespace.oid = routine.pronamespace
  where routine.prosecdef
    and namespace.nspname not in ('pg_catalog', 'information_schema')
    and pg_get_userbyid(routine.proowner) = 'postgres'
    and not exists (
      select 1 from pg_depend dependency
      where dependency.classid = 'pg_proc'::regclass
        and dependency.objid = routine.oid
        and dependency.deptype = 'e')
    and exists (
      select 1
      from aclexplode(coalesce(routine.proacl, acldefault('f', routine.proowner))) grant_row
      where grant_row.grantee = 0 and grant_row.privilege_type = 'EXECUTE')
) then 1 else 0 end) as ninguna_funcion_con_privilegios_para_public;

select routine.oid::regprocedure as disparador_con_privilegios_para_usuarios
from pg_proc routine
join pg_namespace namespace on namespace.oid = routine.pronamespace
where routine.prosecdef
  and routine.prorettype = 'trigger'::regtype
  and namespace.nspname = 'public'
  and (has_function_privilege('anon', routine.oid, 'EXECUTE')
       or has_function_privilege('authenticated', routine.oid, 'EXECUTE'))
order by 1;

select 1/(case when not exists (
  select 1
  from pg_proc routine
  join pg_namespace namespace on namespace.oid = routine.pronamespace
  where routine.prosecdef
    and routine.prorettype = 'trigger'::regtype
    and namespace.nspname = 'public'
    and (has_function_privilege('anon', routine.oid, 'EXECUTE')
         or has_function_privilege('authenticated', routine.oid, 'EXECUTE'))
) then 1 else 0 end) as ningun_disparador_con_privilegios_para_usuarios;

-- Una sola regla por concepto (dueño, 2026-12-17: «arréglalo de raíz»). Inicio
-- contaba 18 trabajos con 15 en la tabla porque cada lectura había escrito su
-- propia cuenta, y trece decidían por su lado qué factura es una venta.
-- - Si una factura cuenta como venta: `sales_invoice_is_sale_internal`.
-- - Cuándo partió, se aprobó y se entregó un trabajo, para medir tiempos:
--   `mechanic_job_milestones_internal_v1`.
-- Si tu migración cae aquí, llama a esa función en vez de comparar estados.

select routine.oid::regprocedure as decide_por_su_cuenta_que_es_venta
from pg_proc routine
where routine.pronamespace = 'public'::regnamespace
  and (routine.provolatile in ('s', 'i') or routine.proname like 'refresh%')
  and routine.prosrc ~ 'sales_invoices'
  and regexp_replace(routine.prosrc, 'purchase\.status[^\n]*', '', 'g')
    ~* 'status[^\n]{0,20}\s(not\s+)?in\s*\([^)]*''draft''[^)]*''(cancel|void|anulad)|status[^\n]{0,20}\s(not\s+)?in\s*\([^)]*''(cancel|void|anulad)[^)]*''draft'''
  and routine.proname not in (
    -- Sin nadie que las llame; se borran con R-97.
    'assistant_analyze_cash_and_receivables_v1',
    'assistant_analyze_cash_and_receivables_v2',
    'assistant_rank_sales_customers_v1')
order by 1;

select 1/(case when not exists (
  select routine.oid::regprocedure as decide_por_su_cuenta_que_es_venta
  from pg_proc routine
  where routine.pronamespace = 'public'::regnamespace
    and (routine.provolatile in ('s', 'i') or routine.proname like 'refresh%')
    and routine.prosrc ~ 'sales_invoices'
    and regexp_replace(routine.prosrc, 'purchase\.status[^\n]*', '', 'g')
      ~* 'status[^\n]{0,20}\s(not\s+)?in\s*\([^)]*''draft''[^)]*''(cancel|void|anulad)|status[^\n]{0,20}\s(not\s+)?in\s*\([^)]*''(cancel|void|anulad)[^)]*''draft'''
    and routine.proname not in (
      -- Sin nadie que las llame; se borran con R-97.
      'assistant_analyze_cash_and_receivables_v1',
      'assistant_analyze_cash_and_receivables_v2',
      'assistant_rank_sales_customers_v1')
) then 1 else 0 end) as una_sola_regla_de_venta;

-- Una lectura que corre con los permisos de quien pregunta no puede llamar a
-- la regla y lleva su lista de estados. Esa lista no junta «enviada» con lo
-- asentado: una enviada no tiene asiento (20261218040000). Las listas de
-- Facturas y de Clientes la juntaron al pasar al servidor el 2026-12-20, y
-- mostraban 16 facturas por cobrar con 12 en el libro (20261221031000).

select routine.oid::regprocedure as cuenta_una_enviada_como_asentada
from pg_proc routine
where routine.pronamespace = 'public'::regnamespace
  and (routine.provolatile in ('s', 'i') or routine.proname like 'refresh%')
  and routine.prosrc ~ 'sales_invoices'
  and routine.prosrc ~* 'in\s*\((?![^)]*''(draft|borrador)'')[^)]*''(sent|enviad[oa])''[^)]*''(confirmed|paid|overdue)''|in\s*\((?![^)]*''(draft|borrador)'')[^)]*''(confirmed|paid|overdue)''[^)]*''(sent|enviad[oa])'''
order by 1;

select 1/(case when not exists (
  select routine.oid::regprocedure as cuenta_una_enviada_como_asentada
  from pg_proc routine
  where routine.pronamespace = 'public'::regnamespace
    and (routine.provolatile in ('s', 'i') or routine.proname like 'refresh%')
    and routine.prosrc ~ 'sales_invoices'
    and routine.prosrc ~* 'in\s*\((?![^)]*''(draft|borrador)'')[^)]*''(sent|enviad[oa])''[^)]*''(confirmed|paid|overdue)''|in\s*\((?![^)]*''(draft|borrador)'')[^)]*''(confirmed|paid|overdue)''[^)]*''(sent|enviad[oa])'''
) then 1 else 0 end) as una_enviada_no_es_deuda;

-- La fecha de anulación sola no dice si una factura cuenta: 36 anuladas la dicen
-- sólo en su estado. El repaso de chats la miraba sola y le decía a Claude que
-- debían 28 clientes, con 11 de verdad (20261229180000).

select routine.oid::regprocedure as cree_que_sin_fecha_no_esta_anulada
from pg_proc routine
where routine.pronamespace = 'public'::regnamespace
  and routine.prosrc ~ 'sales_invoices'
  and routine.prosrc ~* '\m(sales_invoices|invoice|sale|inv|si|i)\.voided_at\s+is\s+(not\s+)?null'
  and routine.prosrc !~ 'sales_invoice_(is_sale|state)_internal'
order by 1;

select 1/(case when not exists (
  select routine.oid::regprocedure as cree_que_sin_fecha_no_esta_anulada
  from pg_proc routine
  where routine.pronamespace = 'public'::regnamespace
    and routine.prosrc ~ 'sales_invoices'
    and routine.prosrc ~* '\m(sales_invoices|invoice|sale|inv|si|i)\.voided_at\s+is\s+(not\s+)?null'
    and routine.prosrc !~ 'sales_invoice_(is_sale|state)_internal'
) then 1 else 0 end) as la_fecha_de_anulacion_no_basta;

select routine.oid::regprocedure as mide_el_ciclo_por_su_cuenta
from pg_proc routine
where routine.pronamespace = 'public'::regnamespace
  and routine.provolatile in ('s', 'i')
  and routine.prosrc ~ 'mechanic_jobs'
  and routine.prosrc ~ 'percentile_cont'
  and (routine.prosrc ~ 'started_at|approved_at|completed_at'
       or routine.prosrc ~ 'mechanic_job_delivery_events')
  and routine.prosrc !~ 'mechanic_job_milestones_internal_v1'
order by 1;

select 1/(case when not exists (
  select routine.oid::regprocedure as mide_el_ciclo_por_su_cuenta
  from pg_proc routine
  where routine.pronamespace = 'public'::regnamespace
    and routine.provolatile in ('s', 'i')
    and routine.prosrc ~ 'mechanic_jobs'
    and routine.prosrc ~ 'percentile_cont'
    and (routine.prosrc ~ 'started_at|approved_at|completed_at'
         or routine.prosrc ~ 'mechanic_job_delivery_events')
    and routine.prosrc !~ 'mechanic_job_milestones_internal_v1'
) then 1 else 0 end) as un_solo_ciclo_del_trabajo;

-- R-121 (2026-12-18): una política que pregunta por el taller del usuario lo calcula
-- una vez por consulta. `is_active_tenant_member(tenant_id)` y sus hermanas reciben la
-- columna de la fila y Postgres las llama en cada fila: la lista de clientes tardaba
-- 43 ms en la base, y 3 con la lista. Se escribe con la lista de su permiso:
--   COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false)
-- (rls_accounting_tenant_ids, rls_settings_tenant_ids; en RR. HH. y sueldos,
-- `= (SELECT public.rls_hr_tenant_id())` o `rls_payroll_tenant_id`).

select policy.tablename || '.' || policy.policyname as politica_que_pregunta_por_fila
from pg_policies policy
where policy.schemaname = 'public'
  and coalesce(policy.qual, '') || ' ' || coalesce(policy.with_check, '') ~
      '(is_active_tenant_member|messaging_is_staff_in_tenant|can_manage_tenant_accounting|can_edit_tenant_settings|can_manage_tenant_hr|can_manage_tenant_payroll)\([a-z_.]*tenant_id\)'
order by 1;

select 1/(case when not exists (
  select 1
  from pg_policies policy
  where policy.schemaname = 'public'
    and coalesce(policy.qual, '') || ' ' || coalesce(policy.with_check, '') ~
        '(is_active_tenant_member|messaging_is_staff_in_tenant|can_manage_tenant_accounting|can_edit_tenant_settings|can_manage_tenant_hr|can_manage_tenant_payroll)\([a-z_.]*tenant_id\)'
) then 1 else 0 end) as ninguna_politica_pregunta_por_fila;
