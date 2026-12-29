-- Una compra chica se revisa sola al anotarla (20261230001000): el texto o el
-- proveedor dicen si es un repuesto, y un gasto que ya está se avisa. Todo es
-- sintético y se deshace al final.
begin;
select no_plan();
set local client_min_messages = error;

create temp table ids as select
  gen_random_uuid() as tenant, gen_random_uuid() as otro, gen_random_uuid() as jefa, gen_random_uuid() as mecanico,
  gen_random_uuid() as repuestos, gen_random_uuid() as oficina, gen_random_uuid() as caja, gen_random_uuid() as medio,
  gen_random_uuid() as varios, gen_random_uuid() as taller, gen_random_uuid() as ferreteria, gen_random_uuid() as flete;

insert into auth.users (id, email)
select jefa, 'jefa-gastos@example.test' from ids union all select mecanico, 'mecanico-gastos@example.test' from ids;
insert into public.tenants (id, shop_name, owner_email)
select tenant, 'Taller de prueba', 'jefa-gastos@example.test' from ids
union all select otro, 'Otro taller de prueba', 'otro-gastos@example.test' from ids;
delete from public.user_profiles where user_id in (select jefa from ids union all select mecanico from ids);
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions)
select jefa, tenant, 'manager', true, '{}'::jsonb from ids
union all select mecanico, tenant, 'mechanic', true, '{}'::jsonb from ids;
delete from public.expense_categories where tenant_id in (select tenant from ids);
delete from public.accounts where tenant_id in (select tenant from ids) and code in ('5102', '6205', '6801');
insert into public.accounts (id, tenant_id, code, name, type, category, is_active)
select repuestos, tenant, '5102', 'Repuestos de talleres locales', 'expense', 'operatingExpense', true from ids
union all select oficina, tenant, '6205', 'Suministros de Oficina', 'expense', 'operatingExpense', true from ids
union all select varios, tenant, '6801', 'Gastos Varios', 'expense', 'operatingExpense', true from ids
union all select caja, tenant, '9911', 'Caja de prueba', 'asset', 'currentAsset', true from ids;
insert into public.payment_methods (id, tenant_id, code, name, account_id)
select medio, tenant, 'prueba', 'Efectivo de prueba', caja from ids;
insert into public.suppliers (id, tenant_id, name)
select taller, tenant, 'Bicis del Barrio Prueba' from ids
union all select ferreteria, tenant, 'Ferretería Prueba' from ids
union all select flete, tenant, 'Fletes Prueba' from ids;

create function pg_temp.gasto(p_supplier uuid, p_nombre text, p_cuenta uuid, p_total numeric, p_dia date,
                              p_documento text default null, p_texto text default null) returns uuid
language plpgsql as $$
declare
  v_id uuid := gen_random_uuid();
begin
  insert into public.expenses (id, tenant_id, expense_number, supplier_id, supplier_name, document_type, document_number,
                               issue_date, posting_status, payment_status, payment_method_id, payment_account_id,
                               subtotal, total_amount, amount_paid, balance, notes)
  select v_id, tenant, 'GTO-' || substr(v_id::text, 1, 5), p_supplier, p_nombre, 'receipt', p_documento,
         (p_dia + time '12:00') at time zone 'America/Santiago', 'draft', 'paid', medio, caja,
         p_total, p_total, p_total, 0, p_texto from ids;
  insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, description,
                                    quantity, unit_price, total)
  select tenant, v_id, 0, p_cuenta, account.code, account.name, p_texto, 1, p_total, p_total
    from ids join public.accounts account on account.id = p_cuenta;
  update public.expenses set posting_status = 'posted' where id = v_id;
  return v_id;
end;
$$;
create function pg_temp.mira(p_texto text, p_supplier uuid, p_nombre text, p_total numeric, p_dia date,
                             p_documento text default null, p_propio uuid default null) returns jsonb
language sql as $$
  select public.expense_entry_check_v1(p_texto, p_supplier, p_nombre, p_total, p_dia, p_documento, p_propio)
$$;

-- ---------------------------------------------------------------------------
-- 1. Qué texto nombra un repuesto
-- ---------------------------------------------------------------------------
select is(public.expense_names_a_part_internal(caso.texto), caso.repuesto, format('«%s»', caso.texto))
  from (values
    ('x1 Cadena 10V', true),
    ('X2 CÁMARAS 27.5' || chr(10) || 'X1 PAR DE PUÑOS A PRESIÓN', true),
    ('PIOLAS Y TOPES DE FUNDA DE CAMBIOS', true),
    ('1X JUEGO DIRECCION 44/55 GENERICO', true),
    ('36 rayos 290mm con nipples', true),
    ('par de maneta de freno para niño', true),
    ('CABLES FR', true),
    ('shifter 7v', true),
    ('limpia cadena', false),
    ('LLAVE ALLEN 14MM', false),
    ('EXTRACTOR DE PERNOS', false),
    ('3 DISCOS DE CORTE 2MM', false),
    ('cable de red cat6 20m', false),
    ('COMPRA DE WD40', false),
    ('1x papel confort', false),
    ('Luz, cuenta de noviembre', false),
    ('almuerzo', false),
    ('', false),
    (null, false)) caso(texto, repuesto);

-- Una herramienta en la misma compra no tapa el repuesto.
select ok(public.expense_names_a_part_internal('cadena 9v + limpia cadena'), 'una compra mixta tiene un repuesto');

-- ---------------------------------------------------------------------------
-- 2. Lo que se le contesta al formulario
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', json_build_object('sub', (select jefa from ids), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', (select jefa::text from ids), true);

select is(pg_temp.mira('x1 cadena 10v', null, null, 35000, '2026-12-19')->>'account_id', (select repuestos::text from ids),
  'un repuesto va a su cuenta');
select is(pg_temp.mira('alcohol isopropílico', null, 'Ferretería Prueba', 4950, '2026-12-28')->>'account_id', null,
  'lo demás no propone cuenta');
select is(pg_temp.mira('compra del martes', (select taller from ids), 'Bicis del Barrio Prueba', 9000, '2026-12-05')->>'account_id', null,
  'un proveedor sin historia no dice nada');

create temp table hechos as select
  pg_temp.gasto((select taller from ids), 'Bicis del Barrio Prueba', (select repuestos from ids), 12500, '2026-12-01', null, 'cámaras') as repuesto,
  pg_temp.gasto((select flete from ids), 'Fletes Prueba', (select oficina from ids), 13150, '2026-12-16', '13812553', 'flete de un proveedor' || chr(10) || 'segunda línea') as flete;

select is(pg_temp.mira('compra del martes', (select taller from ids), 'Bicis del Barrio Prueba', 9000, '2026-12-05')->>'account_id',
  (select repuestos::text from ids), 'al taller donde ya se compraron repuestos, su cuenta');
select is(pg_temp.mira('compra del martes', null, '  bicis DEL barrio  prueba ', 9000, '2026-12-05')->>'account_id',
  (select repuestos::text from ids), 'aunque el nombre venga escrito a mano');

-- A quien siempre se le anota en la misma cuenta, la suya (20261230002000).
select is(pg_temp.mira('Flete', (select flete from ids), 'Fletes Prueba', 9000, '2026-12-20')->>'account_id', null,
  'una sola vez no es costumbre');
do $$ begin
  perform pg_temp.gasto((select flete from ids), 'Fletes Prueba', (select oficina from ids), 8910, '2026-12-10');
end $$;
select is(pg_temp.mira('Flete', null, 'FLETES prueba', 9000, '2026-12-20')->>'account_id', (select oficina::text from ids),
  'dos veces en la misma cuenta, sí');
select is(pg_temp.mira('x1 cadena', null, 'Fletes Prueba', 9000, '2026-12-20')->>'account_id', (select repuestos::text from ids),
  'pero manda lo que se compró');
do $$ begin
  perform pg_temp.gasto((select ferreteria from ids), 'Ferretería Prueba', (select oficina from ids), 3000, '2026-12-11');
  perform pg_temp.gasto((select ferreteria from ids), 'Ferretería Prueba', (select varios from ids), 6500, '2026-12-15');
end $$;
select is(pg_temp.mira('alcohol', (select ferreteria from ids), 'Ferretería Prueba', 4950, '2026-12-28')->>'account_id', null,
  'a veces en una y a veces en otra no dice nada');
do $$ begin
  insert into public.employees (tenant_id, first_name, last_name) select tenant, 'Pedro', 'Prueba' from ids;
  perform pg_temp.gasto(null, 'Pedro Prueba', (select salary_account_id from public.employees where tenant_id = (select tenant from ids) and first_name = 'Pedro'), 50000, '2026-12-06');
  perform pg_temp.gasto(null, 'Pedro Prueba', (select salary_account_id from public.employees where tenant_id = (select tenant from ids) and first_name = 'Pedro'), 50000, '2026-12-13');
end $$;
select is(pg_temp.mira('almuerzo', null, 'Pedro Prueba', 5000, '2026-12-20')->>'account_id', null,
  'un reembolso a un trabajador nunca se propone como sueldo');

-- El flete que se anotó dos veces: mismo proveedor, mismo monto, mismo día.
select is(pg_temp.mira('Flete', (select flete from ids), 'Fletes Prueba', 13150, '2026-12-16')->'noted'->>'id',
  (select flete::text from hechos), 'el gasto que ya está se avisa');
select is(pg_temp.mira('Flete', null, 'fletes prueba', 13150, '2026-12-18')->'noted', jsonb_build_object(
    'id', (select flete from hechos), 'opens', true, 'number', (select expense_number from public.expenses where id = (select flete from hechos)),
    'total', 13150, 'issued_on', '2026-12-16', 'supplier', 'Fletes Prueba', 'text', 'flete de un proveedor'),
  'con el nombre a mano y dos días después, y dice cuál es');
select is(pg_temp.mira('Flete', (select flete from ids), 'Fletes Prueba', 13150, '2026-12-19')->'noted', 'null'::jsonb,
  'a tres días es otro');
select is(pg_temp.mira('Flete', (select flete from ids), 'Fletes Prueba', 13160, '2026-12-16')->'noted', 'null'::jsonb,
  'con otro monto es otro');
select is(pg_temp.mira('Flete', (select flete from ids), 'Fletes Prueba', 13150, '2026-12-16', '13812600')->'noted', 'null'::jsonb,
  'con otro número de documento es otro');
select is(pg_temp.mira('Otra cosa', null, null, 13150, '2026-11-02', '013.812.553')->'noted'->>'id',
  (select flete::text from hechos), 'con el mismo documento es el mismo, sin proveedor y otro día');
select is(pg_temp.mira('Flete', null, null, 13150, '2026-12-16')->'noted', 'null'::jsonb,
  'sin proveedor ni documento no se adivina');
select is(pg_temp.mira('Flete', (select flete from ids), 'Fletes Prueba', 13150, '2026-12-16', null, (select flete from hechos))->'noted',
  'null'::jsonb, 'un gasto no se avisa a sí mismo');

-- ---------------------------------------------------------------------------
-- 3. Quién puede preguntar, y la categoría
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', json_build_object('sub', (select mecanico from ids), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', (select mecanico::text from ids), true);
select throws_ok($$select pg_temp.mira('x1 cadena', null, null, 35000, '2026-12-19')$$, '42501', 'expense_entry_forbidden',
  'quien no lleva la contabilidad no pregunta');
select ok(not has_function_privilege('anon', 'public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)', 'execute'),
  'sólo con la sesión iniciada');
select ok(not has_function_privilege('authenticated', 'public.expense_already_noted_internal(uuid, uuid, text, numeric, date, text, uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.expense_names_a_part_internal(text)', 'execute'),
  'las de adentro no se llaman desde afuera');

select * from finish();
rollback;
