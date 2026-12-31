-- Un movimiento deshecho no pasó (20261222040000). Deshacer deja el trabajo y
-- su plan como estaban, también con sus fechas, con el modo apagado y con
-- «Sigue» encendido. Datos sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(25);

create function pg_temp.id(n int) returns uuid language sql immutable strict as $$
  select ('de5ec000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.estado(codigo text) returns uuid language sql stable strict as $$
  select id from public.job_statuses where tenant_id = pg_temp.id(1) and upper(code) = codigo and is_active
$$;

insert into public.tenants (id, shop_name, owner_email, timezone)
values (pg_temp.id(1), 'Taller sin rastro', 'sin-rastro@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(11), 'authenticated', 'authenticated', 'sin-rastro-11@example.invalid', '', now(), '{}', '{}', now(), now());
-- Crear el taller deja una identidad puesta en la sesión.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = pg_temp.id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(31), pg_temp.id(1), 'Cliente de prueba', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model)
values (pg_temp.id(41), pg_temp.id(1), pg_temp.id(31), 'Serie', 'Uno');
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select pg_temp.id(1), v.nombre, v.codigo, 'in_progress', 100, false, true
  from (values ('Comenzar', 'COMENZAR'), ('En pausa', 'EN_PAUSA')) v(nombre, codigo)
 where pg_temp.estado(v.codigo) is null;

insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  status, status_id, priority, client_request, created_by, arrival_date)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(31), pg_temp.id(41), 'SR-' || n, 'service',
       estado, pg_temp.estado(estado), 'NORMAL', 'Ajuste', pg_temp.id(11), now() - interval '6 days'
  from (values (201, 'PENDIENTE'), (202, 'COMENZAR'), (203, 'EN_CURSO'), (204, 'EN_CURSO'), (205, 'FINALIZADO'),
               (206, 'COMENZAR')) v(n, estado);

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);

create function pg_temp.mover(n int, destino text, respuestas jsonb default '{}', deshace uuid default null)
returns uuid language plpgsql as $$
begin
  if exists (select from public.company_settings where tenant_id = pg_temp.id(1) and key = 'job_move_mode' and value = 'on') then
    return public.transition_mechanic_job_status_v3(
      p_job_id => pg_temp.id(n), p_status_id => pg_temp.estado(destino), p_operation_key => gen_random_uuid()::text,
      p_reason_code => respuestas->>'reason', p_undoes_transition_id => deshace,
      p_seen_status_id => (select status_id from public.mechanic_jobs where id = pg_temp.id(n)),
      p_answers => respuestas) ->> 'transition_id';
  end if;
  return public.transition_mechanic_job_status_v2(
    pg_temp.id(n), pg_temp.estado(destino), gen_random_uuid()::text,
    p_reason_code => respuestas->>'reason', p_undoes_transition_id => deshace) ->> 'transition_id';
end
$$;
create function pg_temp.foto(n int) returns jsonb language sql stable as $$
  select (to_jsonb(j) - 'updated_at') || jsonb_build_object('plan',
           (select p.plan from public.mechanic_job_step_plans_internal(j.tenant_id, array[j.id]) p))
    from public.mechanic_jobs j where j.id = pg_temp.id(n)
$$;
-- Va, vuelve y dice qué quedó distinto. Vacío: nada.
create function pg_temp.ida_y_vuelta(n int, destino text, respuestas jsonb default '{}') returns text language plpgsql as $$
declare
  antes jsonb := pg_temp.foto(n);
  despues jsonb;
begin
  perform pg_temp.mover(n, antes ->> 'status', '{}', pg_temp.mover(n, destino, respuestas));
  despues := pg_temp.foto(n);
  return coalesce((select string_agg(k, ', ' order by k) from jsonb_object_keys(antes || despues) k
                    where antes -> k is distinct from despues -> k), '');
end
$$;

-- Dos trabajos con historia: uno en pausa desde «En curso» y otro entregado.
do $$
begin
  perform pg_temp.mover(204, 'EN_PAUSA');
  perform pg_temp.mover(205, 'ENTREGADO');
end
$$;
update public.mechanic_job_status_transitions set occurred_at = occurred_at - interval '5 days', created_at = created_at - interval '5 days'
 where tenant_id = pg_temp.id(1);
update public.mechanic_jobs set status_updated_at = status_updated_at - interval '5 days', started_at = started_at - interval '5 days',
       completed_at = completed_at - interval '5 days', delivered_at = delivered_at - interval '5 days'
 where tenant_id = pg_temp.id(1);
create temp table historia on commit drop as select id, delivered_at, status_updated_at from public.mechanic_jobs where tenant_id = pg_temp.id(1);

-- ── Modo apagado: el Deshacer de siempre ─────────────────────────────────────
select is(pg_temp.ida_y_vuelta(201, 'DIAGNOSTICO'), '', 'apagado: deshacer «Diagnosticar» no deja rastro');
select is(pg_temp.foto(201) #>> '{plan,steps,0,code}', 'diagnose', 'y lo que sigue vuelve a ser diagnosticar');
select is(pg_temp.ida_y_vuelta(202, 'EN_CURSO'), '', 'apagado: deshacer «Comenzar» no deja un inicio');
select is((select public.chat_review_job_started_internal(j) from public.mechanic_jobs j where j.id = pg_temp.id(202)), false,
  'la revisión del chat tampoco lo da por empezado');
select is(pg_temp.ida_y_vuelta(203, 'FINALIZADO'), '', 'apagado: deshacer «Terminar» no deja un término');
select is(pg_temp.ida_y_vuelta(204, 'FINALIZADO'), '', 'apagado: la espera conserva de dónde viene y desde cuándo');
select is(pg_temp.foto(204) #>> '{plan,wait,from_code}', 'EN_CURSO', 'y al reanudar vuelve a donde estaba');
select is(pg_temp.ida_y_vuelta(205, 'EN_CURSO', '{"reason":"reclamo"}'), '', 'apagado: deshacer una reapertura conserva la entrega');
select ok((select j.delivered_at = h.delivered_at from public.mechanic_jobs j join historia h using (id) where j.id = pg_temp.id(205)),
  'con su fecha, no la de hoy');

-- Lo que pasa después de deshacer sí cuenta, con su propia hora.
create temp table termino on commit drop as select pg_temp.mover(203, 'FINALIZADO') as deshecho;
do $$ begin perform pg_temp.mover(203, 'EN_CURSO', '{}', (select deshecho from termino)); perform pg_temp.mover(203, 'FINALIZADO'); end $$;
select ok((select j.completed_at > t.occurred_at from public.mechanic_jobs j, public.mechanic_job_status_transitions t
            where j.id = pg_temp.id(203) and t.id = (select deshecho from termino)),
  'terminar de verdad guarda la hora de verdad, no la del término deshecho');
select is((select count(*)::int from public.mechanic_job_standing_moves where job_id = pg_temp.id(203) and to_status = 'FINALIZADO'), 1,
  'en pie queda un solo término; el registro conserva los dos');

-- Un cambio de antes de guardar las fechas se deshace igual que siempre.
create temp table viejo on commit drop as select pg_temp.mover(206, 'EN_CURSO') as cambio;
update public.mechanic_job_status_transitions set job_dates_before = null where id = (select cambio from viejo);
select lives_ok($$select pg_temp.mover(206, 'COMENZAR', '{}', (select cambio from viejo))$$, 'un cambio sin fechas guardadas también se deshace');
select is((select status from public.mechanic_jobs where id = pg_temp.id(206)), 'COMENZAR', 'y vuelve a su estado');

-- ── «Sigue» encendido: la misma regla ────────────────────────────────────────
insert into public.company_settings (tenant_id, key, value)
select pg_temp.id(1), k, 'on' from unnest(array['job_next_step_mode', 'job_accounting_gates_mode', 'job_move_mode']) k
on conflict (tenant_id, key) do update set value = excluded.value;
select is(pg_temp.ida_y_vuelta(201, 'DIAGNOSTICO'), '', 'encendido: deshacer «Diagnosticar» no deja rastro');
select is(pg_temp.foto(201) #>> '{plan,steps,0,code}', 'diagnose', 'encendido: no pide un presupuesto que nadie diagnosticó');
select is(pg_temp.ida_y_vuelta(202, 'EN_CURSO'), '', 'encendido: deshacer «Comenzar» no deja un inicio');
select is(pg_temp.ida_y_vuelta(206, 'FINALIZADO', '{"amount":"no_charge"}'), '', 'encendido: deshacer «Terminar» no deja un término ni un «sin cargo»');
select is(pg_temp.ida_y_vuelta(204, 'EN_CURSO'), '', 'encendido: la pausa sigue contando desde el primer día');

-- ── La regla vive en un solo lugar ───────────────────────────────────────────
-- Quien lee el registro completo lo hace a propósito. Para saber qué le pasó a
-- un trabajo se lee mechanic_job_standing_moves.
select is(
  (select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prosrc ~ 'mechanic_job_status_transitions\M' and p.prosrc !~ 'undoes_transition_id'
      and p.proname !~ '(backup|restore)'), -- el respaldo nombra todas las tablas
  array[
    'capture_mechanic_job_status_transition',     -- lo escribe
    'chat_reply_jobs_internal',                   -- en qué estado estaba en un momento pasado: ahí deshacer es otra fila
    'chat_review_job_card_internal',              -- muestra la historia tal cual
    'job_move_undo_offers_internal_v1',           -- mira sólo la fila de su recibo
    'mechanic_job_unfollow_step_internal',        -- mira sólo la última fila
    'normalize_mechanic_job_lifecycle_timestamps',-- lee la fila que se deshace
    'workshop_operation_metrics_internal_v1'      -- sólo la fecha del primer registro
  ],
  'nadie más cuenta un movimiento deshecho');
select ok(not has_table_privilege('anon', 'public.mechanic_job_standing_moves', 'SELECT')
  and not has_table_privilege('authenticated', 'public.mechanic_job_standing_moves', 'INSERT, UPDATE, DELETE'), 'nadie escribe por la vista');
select ok((select bool_and(tgenabled = 'O') from pg_trigger where tgrelid = 'public.mechanic_jobs'::regclass
            and tgname in ('trg_job_status_timestamp', 'trg_mechanic_jobs_lifecycle_timestamp_guard', 'trg_mechanic_jobs_status_transition_ledger')),
  'los disparadores que se apagaron para completar el dato quedaron encendidos');

-- ── Un trabajo nace con el id de su estado ───────────────────────────────────
-- La app manda sólo el texto cuando no alcanzó a cargar los estados.
create temp table altas on commit drop as
select n, public.create_mechanic_job_v1('sin-rastro:' || n, jsonb_build_object('id', pg_temp.id(n), 'customer_id', pg_temp.id(31),
         'job_number', 'SR-' || n, 'client_request', 'Ajuste') || extra) as r
  from (values (207, '{"status":"EN_CURSO"}'::jsonb), (208, '{}'), (209, '{"status":"DE OTRA ÉPOCA","status_id":null}')) v(n, extra);
select is((select status_id from public.mechanic_jobs where id = pg_temp.id(207)), pg_temp.estado('EN_CURSO'),
  'el alta con sólo el texto recibe el id que corresponde');
select is((select status_id from public.mechanic_jobs where id = pg_temp.id(208)), pg_temp.estado('PENDIENTE'),
  'sin estado, el de un trabajo recién recibido');
select ok(exists (select from public.mechanic_jobs where id = pg_temp.id(209) and status_id is null),
  'un texto que no es de ningún estado no frena el ingreso');
select is(public.create_mechanic_job_v1('sin-rastro:207', jsonb_build_object('id', pg_temp.id(207), 'customer_id', pg_temp.id(31),
    'job_number', 'SR-207', 'client_request', 'Ajuste', 'status', 'EN_CURSO')) ->> 'replayed', 'true',
  'y repetir el mismo envío devuelve el mismo recibo');
select * from finish();
rollback;
