-- El mayor de una cuenta y el buscador del Libro responden con todo (2026-12-22, inspección nocturna).
--
-- La página de una cuenta sumaba sus últimas 100 líneas y a eso le llamaba «Saldo»: falso en las 15
-- cuentas con más movimiento, de otro signo en Caja y Bancos. El filtro de fecha no filtraba, y la
-- fecha y el número del asiento salían vacíos. `account_ledger_v1` trae la página pedida y los
-- totales de todas las líneas.
--
-- El buscador de Asientos miraba sólo los 100 asientos ya cargados, de más de cuatro mil.
-- `search_text(journal_entries)` lo contesta la base, como en productos y clientes (20261219110000).
--
-- Las dos corren con los permisos de quien pregunta. Sólo agrega: la app publicada no las usa.
--
-- Prueba: supabase/tests/the_ledger_shows_every_line.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261222151000_the_ledger_shows_every_line.sql

begin;
set local lock_timeout = '5s';

create or replace function public.search_text(p_row public.journal_entries)
returns text
language sql
stable
parallel safe
as $$
  select public.search_text_fold(pg_catalog.concat_ws(E'\n',
    p_row.entry_number, p_row.description, p_row.notes, p_row.source_module, p_row.source_reference))
$$;

create or replace function public.account_ledger_v1(
  p_account_id uuid,
  p_from date default null,
  p_to date default null,
  p_limit integer default 100,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
set search_path to 'pg_catalog', 'public'
as $$
declare
  shop uuid := public.user_tenant_id();
  nature text;
  answer jsonb;
begin
  if shop is null or auth.uid() is null then
    raise insufficient_privilege using message = 'Se requiere un taller activo';
  end if;
  select account.type into nature from public.accounts account
   where account.id = p_account_id and account.tenant_id = shop;
  if nature is null then
    raise no_data_found using message = 'La cuenta no existe';
  end if;

  with posted as materialized (
    select line.id, line.entry_id, line.description, line.debit_amount as debit, line.credit_amount as credit,
           entry.entry_number, entry.entry_date::date as day, entry.description as entry_description
      from public.journal_lines line
      join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = shop
     where line.tenant_id = shop and line.account_id = p_account_id and entry.status = 'posted'
       and (p_to is null or entry.entry_date::date <= p_to)
  ), period as materialized (
    select * from posted where p_from is null or day >= p_from
  ), page as (
    select * from period order by day desc, entry_number desc, id
     limit greatest(1, least(coalesce(p_limit, 100), 200)) offset greatest(coalesce(p_offset, 0), 0)
  )
  select jsonb_build_object(
      'tenant_id', shop,
      'total', (select count(*) from period),
      'debit', (select coalesce(sum(debit), 0) from period),
      'credit', (select coalesce(sum(credit), 0) from period),
      -- El saldo es el de la cuenta al último día pedido, con todo lo anterior, y con el signo del
      -- balance: activos y gastos por el debe, lo demás por el haber.
      'balance', (select coalesce(sum(debit - credit), 0) from posted)
                 * case when nature in ('asset', 'expense') then 1 else -1 end,
      'rows', coalesce((select jsonb_agg(jsonb_build_object(
          'id', page.id, 'entry_id', page.entry_id, 'entry_number', page.entry_number, 'entry_date', page.day,
          'description', coalesce(nullif(btrim(page.description), ''), page.entry_description),
          'debit', page.debit, 'credit', page.credit)
        order by page.day desc, page.entry_number desc, page.id) from page), '[]'::jsonb))
    into answer;
  return answer;
end;
$$;

revoke all on function public.search_text(public.journal_entries) from public, anon;
revoke all on function public.account_ledger_v1(uuid, date, date, integer, integer) from public, anon;
grant execute on function public.search_text(public.journal_entries) to authenticated, service_role;
grant execute on function public.account_ledger_v1(uuid, date, date, integer, integer) to authenticated, service_role;

comment on function public.search_text(public.journal_entries) is
  'Texto buscable de un asiento: número, descripción, motivo y de qué documento viene. Ver search_text(products).';
comment on function public.account_ledger_v1(uuid, date, date, integer, integer) is
  'El mayor de una cuenta: una página de sus líneas contabilizadas, lo más nuevo primero, con el debe y el haber de todo el período pedido y el saldo de la cuenta al último día, con el signo del balance.';

commit;

notify pgrst, 'reload schema';
