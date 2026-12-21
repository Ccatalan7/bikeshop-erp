-- Verificación de 20261221070000_job_move. Sólo metadatos y recuentos.
-- Ejecutable antes o después de activar un taller. Ningún cambio de modo.
select p.proname, md5(p.prosrc) as cuerpo, p.prosecdef, p.proconfig,
       has_function_privilege('anon',p.oid,'EXECUTE') as anon,
       has_function_privilege('authenticated',p.oid,'EXECUTE') as app,
       has_function_privilege('service_role',p.oid,'EXECUTE') as servicio
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace
   and (p.proname ~ '^job_move_' or p.proname in (
     'workshop_restore_trigger_review_internal','mechanic_job_line_approvals_v1','agent_today_work_internal',
     'day_close_agenda_internal','workshop_backup_policy_internal',
     'mechanic_job_step_plans_internal','mechanic_job_step_plans_legacy_internal_v1',
     'mechanic_job_next_steps_v1','mechanic_job_next_steps_legacy_internal_v1',
     'workshop_step_label_internal','workshop_board_v1','mechanic_job_accounting_gate_action',
     'apply_job_installed_bike_facts_internal','job_parts_settle_internal',
     'transition_mechanic_job_status_v2','transition_mechanic_job_status_v3'))
 order by p.proname;

-- Huellas de los cuerpos definitivos, incluidas la v2 sin cambios y las
-- lecturas ajustadas sobre la versión instalada.
with expected(signature,digest,definer,volatility,path,access_mode) as (values
  ('public.day_close_agenda_internal(uuid,date,timestamptz,jsonb,timestamptz)',
   'b27a73acbd79309b1232ddc0551fee35',true,'s','pg_catalog, public','internal'),
  ('public.workshop_backup_policy_internal()',
   '6961db395b80dfff0331d39b7db77927',false,'i','pg_catalog, public, pg_temp','internal'),
  ('public.workshop_restore_trigger_review_internal()',
   'bafc641cfd9e9cc8b17d09cf12c5ea14',false,'i','pg_catalog, public, pg_temp','existing'),
  ('public.job_move_enabled_internal_v1(uuid)',
   'e33beacdf98c816dc9d6d92073d19dfb',false,'s','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_snapshots_internal_v1(uuid,uuid[])',
   '2d2f39867b2188f57d9c17d8a4dfa8a1',false,'s','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_snapshot_internal_v1(uuid,uuid)',
   '50bac716d99b03fd754937c1959bf1a7',false,'s','pg_catalog, public, pg_temp','internal'),
  ('public.mechanic_job_line_approvals_v1(uuid)',
   '177ccac21ce2f347753f3ac2a80e9fb3',false,'s','public, pg_temp','app'),
  ('public.job_move_pending_step_internal_v1(jsonb)',
   '7fc180587d44f41dc87b587c87ed5c5f',false,'i','pg_catalog','internal'),
  ('public.agent_today_work_internal(uuid,uuid,timestamptz)',
   '3ab823378eceedde7b7e751a2e076f27',true,'s','pg_catalog, public','internal'),
  ('public.job_move_changed_internal_v1(jsonb,jsonb,boolean)',
   '66e0efc8d66ff95c550e080350d0cdcb',false,'i','pg_catalog, pg_temp','internal'),
  ('public.job_move_paper_changed_internal_v1(jsonb,jsonb)',
   'ed14887806491807b9a2c4fdd2b1abd8',false,'i','pg_catalog, pg_temp','internal'),
  ('public.job_move_plans_internal_v1(uuid,uuid[])',
   'a04edabe172b7990d0781f884502386c',false,'s','pg_catalog, public, pg_temp','internal'),
  ('public.mechanic_job_step_plans_legacy_internal_v1(uuid,uuid[])',
   '83d082b86f3c1b163d3ebd271d68a2a8',true,'s','public, pg_temp','internal'),
  ('public.mechanic_job_next_steps_legacy_internal_v1(uuid[])',
   '26b5b10e859097406a0217bf85c27e07',true,'s','public, pg_temp','internal'),
  ('public.mechanic_job_step_plans_internal(uuid,uuid[])',
   'd8a5c02ec9346e8c0de0d822295b53a7',true,'s','pg_catalog, public, pg_temp','internal'),
  ('public.mechanic_job_next_steps_v1(uuid[])',
   'b76d72753ff70d89de04c58fb2e0e009',true,'s','pg_catalog, public, pg_temp','app'),
  ('public.workshop_step_label_internal(text)',
   '7751271d923342fecf1a63ec3bf729ca',false,'i','pg_catalog','internal'),
  ('public.workshop_board_v1()',
   'ee4c320c76b73fe24774418135ddfa2c',true,'s','pg_catalog, public, pg_temp','app'),
  ('public.job_move_guard_internal_v1()',
   '2214712e2f322bf83f71fca9c2285ba5',false,'v','pg_catalog, pg_temp','internal'),
  ('public.job_move_part_internal_v1(uuid,uuid,uuid,text)',
   '23acd4fc445c77e8f544e26dc393461a',false,'v','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_decisions_internal_v1(uuid,uuid,text,text,jsonb)',
   'b70da44c14bf55e8e28d048edf4b38b5',false,'v','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_undo_decisions_internal_v1(uuid,uuid,text,jsonb)',
   'f904dfbbbd49250c5877e60d5a55d53e',false,'v','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_review_before_invoice_internal_v1(uuid,uuid)',
   '9988298f2e32564d0bdd2f959570c5bb',false,'s','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_stamp_internal_v1(uuid,uuid)',
   'f29a7a17f6616a6366970135a937ae97',false,'s','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_rank_internal_v1(text)',
   '922e7ec07c5998c09e1c44138c460c57',false,'i','pg_catalog, pg_temp','internal'),
  ('public.job_move_group_internal_v1(jsonb,text,text)',
   '94ca20d1b4a1e7c5b02bf9c9fbda5694',false,'i','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_bikes_internal_v1(uuid,uuid,uuid,uuid,uuid)',
   '5b72c521fde2b77b97d81ca2ea804d78',false,'v','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_destination_internal_v1(jsonb,text,text,jsonb)',
   '7611cb7ec4483ddc621dae477acde1b7',false,'i','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_check_internal_v1(jsonb,text,text,text,jsonb)',
   '2a3487f5cade7f8827b7f1b8f94e5f1f',false,'i','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_notes_internal_v1(jsonb,jsonb,text,jsonb,jsonb,jsonb)',
   'cfc3696bf2a856a9726aff80ed126119',false,'v','pg_catalog, public, pg_temp','internal'),
  ('public.job_move_revert_internal_v1(uuid,uuid,uuid,uuid,uuid,text,text)',
   'c2cf3e7c1af7c88dbd69c3468d69d903',false,'v','pg_catalog, public, pg_temp','internal'),
  ('public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)',
   '2a84365907acd9c070b11fbd96684f96',true,'v','pg_catalog, public, pg_temp','v2'),
  ('public.mechanic_job_accounting_gate_action(uuid,uuid,text)',
   'e00d108021a4b84ab0d1576b42879324',true,'s','public, pg_temp','existing'),
  ('public.job_parts_settle_internal(uuid)',
   '96de6e3f8bc97d049b1afc3c336d3d2d',true,'v','pg_catalog, public','existing'),
  ('public.apply_job_installed_bike_facts_internal(uuid,uuid,boolean)',
   '734fc3d70918e1ce38cacbd36beac69a',false,'v','public','existing'),
  ('public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)',
   '428b70d8011a6b37aecd05a369786f64',true,'v','public, pg_temp','v2')
)
select 1 / (case when count(*) = 36 and bool_and(coalesce(
  p.oid is not null and md5(p.prosrc) = e.digest
  and p.prosecdef = e.definer and p.provolatile::text = e.volatility
  and ('search_path=' || e.path) = any(p.proconfig)
  and not has_function_privilege('anon',p.oid,'EXECUTE')
  and case e.access_mode
    when 'internal' then not has_function_privilege('authenticated',p.oid,'EXECUTE')
                     and not has_function_privilege('service_role',p.oid,'EXECUTE')
    when 'v2' then has_function_privilege('authenticated',p.oid,'EXECUTE')
               and has_function_privilege('service_role',p.oid,'EXECUTE')
    when 'app' then has_function_privilege('authenticated',p.oid,'EXECUTE')
    else not has_function_privilege('authenticated',p.oid,'EXECUTE')
  end, false)) then 1 else 0 end) as cuerpos_y_permisos
from expected e left join pg_proc p on p.oid = to_regprocedure(e.signature);

select 1 / (case when (select disposition from public.workshop_backup_policy_internal()
      where table_name = 'job_move_undo_internal') = 'exclude'
    and not exists (select from public.workshop_backup_policy_issues_internal())
    then 1 else 0 end) as respaldo_sin_deshacer;

select 1 / (case when count(*) = 1 and bool_and(
    p.prorettype = 'jsonb'::regtype and p.pronargdefaults = 8
    and p.proargnames = array['p_job_id','p_status_id','p_operation_key','p_reason_code',
      'p_reason_note','p_undoes_transition_id','p_step','p_approval_channel',
      'p_seen_status_id','p_answers','p_seen_total'])
    then 1 else 0 end) as una_sola_firma_para_la_bandeja
from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname = 'transition_mechanic_job_status_v3';

select a.attrelid::regclass as tabla, a.attname, a.atttypid::regtype as tipo, a.attnotnull, a.atthasdef
  from pg_attribute a
 where a.attrelid in ('public.mechanic_jobs'::regclass,'public.supply_needs'::regclass)
   and a.attname in ('job_move_facts','job_move_left_open') and not a.attisdropped;

select 1 / (case when count(*) = 2 and bool_and(not a.attnotnull and not a.atthasdef
  and not a.atthasmissing and not a.attisdropped) then 1 else 0 end) as columnas_sin_rellenar
from pg_attribute a
where (a.attrelid = 'public.mechanic_jobs'::regclass and a.attname = 'job_move_facts'
       and a.atttypid = 'jsonb'::regtype)
   or (a.attrelid = 'public.supply_needs'::regclass and a.attname = 'job_move_left_open'
       and a.atttypid = 'boolean'::regtype);

select c.relrowsecurity, c.relname, pg_get_triggerdef(t.oid) as proteccion
from pg_class c left join pg_trigger t on t.tgrelid = 'public.mechanic_jobs'::regclass
  and t.tgname = 'trg_job_move_guard'
where c.oid = 'public.job_move_undo_internal'::regclass;

select 1 / (case when exists (
  select from pg_trigger t where t.tgrelid = 'public.mechanic_jobs'::regclass
    and t.tgname = 'trg_job_move_guard' and t.tgenabled in ('O','A')
    and t.tgfoid = 'public.job_move_guard_internal_v1()'::regprocedure
    and t.tgtype = 23 and t.tgqual is null
    and exists (
      select from public.workshop_restore_trigger_review_internal() r
       where r.table_name = 'mechanic_jobs' and r.trigger_name = t.tgname
         and r.review = 'keep' and r.function_md5 = md5(replace(pg_get_functiondef(t.tgfoid), E'\r\n', E'\n'))))
  and exists (select from pg_class where oid = 'public.job_move_undo_internal'::regclass and relrowsecurity)
  and not exists (
    select from unnest(array['anon','authenticated','service_role']) as roles(r)
    where has_table_privilege(r::name,'public.job_move_undo_internal','select,insert,update,delete')
       or (r <> 'service_role' and has_column_privilege(r::name,'public.supply_needs',
                                                        'job_move_left_open','insert,update')))
  then 1 else 0 end) as decisiones_y_deshacer_protegidos;

select count(*) filter (where value = 'on') as talleres_encendidos,
       count(*) filter (where value is distinct from 'on') as ajustes_inactivos
from public.company_settings where key = 'job_move_mode';

select 1 / (case when not public.job_move_enabled_internal_v1(null::uuid)
  and not exists (select from public.company_settings s
    where s.key = 'job_move_mode'
      and public.job_move_enabled_internal_v1(s.tenant_id) is distinct from (s.value is not distinct from 'on'))
  then 1 else 0 end) as solo_se_activa_con_on;
