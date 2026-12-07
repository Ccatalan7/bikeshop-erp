-- B0.1 del plan del ciclo del trabajo: la etapa de cada estado.
begin;
select plan(20);

select has_column('public', 'job_statuses', 'stage', 'cada estado tiene su etapa');
select has_view('public', 'mechanic_job_stage_moves', 'la vista clasifica los cambios del registro');

select is(public.job_status_default_stage('PENDIENTE'), 'recepcion', 'Pendiente: recepción');
select is(public.job_status_default_stage('DESGLOSAR'), 'recepcion', 'Desglosar: recepción');
select is(public.job_status_default_stage('ESPERANDO_APROBACION'), 'con_cliente', 'Esperando Aprobación: con el cliente');
select is(public.job_status_default_stage('PROBADO'), 'taller', 'Probado es control de calidad: en el taller');
select is(public.job_status_default_stage('ESPERANDO_REPUESTOS'), 'taller', 'REPUESTOS: en el taller');
select is(public.job_status_default_stage('FINALIZADO'), 'para_retirar', 'Terminado: para retirar');
select is(public.job_status_default_stage('RETIRO_SIN_SERVICIO'), 'para_retirar', 'Retiro sin servicio: para retirar');
select is(public.job_status_default_stage('CANCELADO'), 'cerrado', 'Cancelado: cerrado');
select is(public.job_status_default_stage('LAVADO'), null, 'un código desconocido queda sin etapa');

select is(public.job_stage_move_kind('taller', 'taller', 'PROBADO'), 'libre', 'dentro de la etapa: libre');
select is(public.job_stage_move_kind('con_cliente', 'taller', 'COMENZAR'), 'adelante', 'pasar al taller: adelante');
select is(public.job_stage_move_kind('para_retirar', 'taller', 'ESPERANDO_REPUESTOS'), 'atras', 'volver al taller: atrás');
select is(public.job_stage_move_kind('cerrado', 'taller', 'EN_CURSO'), 'reapertura', 'salir de cerrado: reapertura');
select is(public.job_stage_move_kind('taller', 'cerrado', 'CANCELADO'), 'cancelacion', 'cancelar: cancelación');
select is(public.job_stage_move_kind(null, 'taller', 'EN_CURSO'), 'sin_etapa', 'sin etapa nunca frena');

insert into public.tenants (id, shop_name, owner_email, timezone)
values ('c1c10000-0000-4000-8000-000000000001', 'Etapas', 'etapas@example.invalid', 'America/Santiago');

insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active)
values ('c1c10000-0000-4000-8000-000000000101', 'c1c10000-0000-4000-8000-000000000001',
        'Probado prueba', 'PROBADO', 'in_progress', 95, false, true);
select is((select stage from public.job_statuses where id = 'c1c10000-0000-4000-8000-000000000101'),
          'taller', 'un estado nuevo con código conocido recibe su etapa');

update public.job_statuses set stage = 'para_retirar'
where id = 'c1c10000-0000-4000-8000-000000000101';
update public.job_statuses set name = 'Probado dos', code = 'PROBADO'
where id = 'c1c10000-0000-4000-8000-000000000101';
select is((select stage from public.job_statuses where id = 'c1c10000-0000-4000-8000-000000000101'),
          'para_retirar', 'la etapa elegida a mano se respeta al editar el estado');

select throws_ok(
  $$update public.job_statuses set stage = 'otra' where id = 'c1c10000-0000-4000-8000-000000000101'$$,
  '23514', null, 'sólo las cinco etapas');

select * from finish();
rollback;
