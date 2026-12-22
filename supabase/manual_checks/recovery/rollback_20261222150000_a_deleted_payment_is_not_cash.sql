-- Vuelta atrás de 20261222150000: los pagos borrados vuelven a contar en efectivo.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  v_fn text;
begin
  foreach v_fn in array array[
    'public.get_income_expense_timeseries_internal(integer,boolean)',
    'public.get_income_expense_daily_timeseries_internal(timestamptz,timestamptz,boolean)',
    'public.get_income_statement_data_internal(timestamptz,timestamptz,boolean)',
    'public.get_expense_period_details(timestamptz,timestamptz,boolean)']
  loop
    -- El cobro borrado del gráfico (`sp.`) se descartaba desde antes: sólo se quita en el informe.
    execute regexp_replace(pg_get_functiondef(v_fn::regprocedure),
      case when v_fn like '%statement%' then '\n\s+and (sp|pp)\.deleted_at is null'
           else '\n\s+and (pp|payment)\.deleted_at is null' end, '', 'g');
  end loop;
end
$patch$;
grant execute on function public.normalize_journal_entry_to_clp(uuid) to authenticated;
commit;
