-- Conciliación muestra quién deshizo un cierre y cuándo, y cuántos movimientos
-- cerró solo el banco en cada conciliación guardada. La pantalla lo contaba
-- bajando todas las filas de todas las cartolas; ahora viene en la misma lectura.
-- Sólo cambian dos lecturas. Vuelta atrás: sus cuerpos en 20261220130000
-- (get_bank_autopilot_v1) y 20260919130000 (list_bank_reconciliation_sessions_v1).
begin;
set local lock_timeout = '5s';
do $patch$
declare
  f regprocedure;
  b text;
begin
  f := 'public.get_bank_autopilot_v1(uuid[])'::regprocedure;
  select prosrc into strict b from pg_proc where oid=f;
  if strpos(b,'undone_by_name')=0 then
    if (length(b)-length(replace(b,$a$'undone',public.bank_undone_internal(t,i.erp_account_id,r),$a$,'')))
         <> length($a$'undone',public.bank_undone_internal(t,i.erp_account_id,r),$a$)
       or (length(b)-length(replace(b,$a$      left join qs q on q.x->>'row_id'=r.id::text
$a$,''))) <> length($a$      left join qs q on q.x->>'row_id'=r.id::text
$a$)
       or strpos(b,$a$jsonb_build_object('mode',m,'rows',$a$)=0 then
      raise exception 'Revisar get_bank_autopilot_v1';
    end if;
    execute replace(replace(replace(pg_get_functiondef(f),
      $a$jsonb_build_object('mode',m,'rows',$a$,
      $a$jsonb_build_object('mode',m,'automatic_imports',coalesce((
      select jsonb_agg(i.id order by i.id) from public.bank_statement_imports i
       where i.tenant_id=t and i.id=any(p_import_ids) and i.automatic),'[]'),'rows',$a$),
      $a$'undone',public.bank_undone_internal(t,i.erp_account_id,r),$a$,
      $a$'undone',w.created_at is not null,'undone_at',w.created_at,
        'undone_by_name',case when w.created_at is not null then public.erp_actor_display_name(w.created_by,t) end,$a$),
      $a$      left join qs q on q.x->>'row_id'=r.id::text
$a$,
      $a$      left join qs q on q.x->>'row_id'=r.id::text
      -- El mismo alcance que bank_undone_internal: la fila o su repetición en
      -- otra cartola de la cuenta. Cuenta el último reverso.
      left join lateral (select u.created_by,u.created_at from public.bank_reconciliation_undos u
         where u.tenant_id=t and u.account_id=i.erp_account_id
           and (u.row_id=r.id or u.fingerprint=r.fingerprint)
         order by u.created_at desc,u.id limit 1) w on true
$a$);
  end if;

  f := 'public.list_bank_reconciliation_sessions_v1(uuid)'::regprocedure;
  select prosrc into strict b from pg_proc where oid=f;
  if strpos(b,'automatic_count')=0 then
    if (length(b)-length(replace(b,$a$          'first_date', min(statement_row.booking_date),
$a$,''))) <> length($a$          'first_date', min(statement_row.booking_date),
$a$) then
      raise exception 'Revisar list_bank_reconciliation_sessions_v1';
    end if;
    execute replace(pg_get_functiondef(f),
      $a$          'first_date', min(statement_row.booking_date),
$a$,
      $a$          'automatic_count', count(statement_row.id) filter (
            where decision.automatic and decision.disposition = 'reconciled'
          ),
          'automatic', coalesce(bool_and(statement_import.automatic), false),
          'first_date', min(statement_row.booking_date),
$a$);
  end if;
end $patch$;
commit;
