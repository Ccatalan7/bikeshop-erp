-- Recupera el filtrado Dart y conserva los avisos preexistentes.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Se puede repetir la entrega. Otra versión necesita revisión.
do $guard$
declare changed text;
begin
  select string_agg(expected.signature,', ') into changed from (values
      ('public.invoice_list_status_v1(text)','a276d0908bcb894070167d5a5e4fd2a5',false,'i','pg_catalog'),
      ('public.sales_invoice_page_v1(jsonb)','47f339e01000ba10d4f801a8aa556305',false,'s','pg_catalog, public'),
      ('public.customer_directory_typo_v1(text,text)','c9ab5cfe9dd51474acb3a26256802bf7',false,'i','pg_catalog'),
      ('public.customer_directory_score_v1(text,text[],integer[],text[])','bfa93ac30b162378d028722fc92a9f93',false,'i','pg_catalog, public'),
      ('public.customer_directory_fixture_v1(text,text,text,text,text,text,text,text,integer,text)','37e49c52c8c7455ef73184dd27f8f685',true,'i','pg_catalog, public'),
      ('public.customer_directory_page_v1(jsonb)','c20bbc048392a3718af2fc5d8ae63035',false,'s','pg_catalog, public')
    ) expected(signature, checksum, definer, volatility, path)
    left join pg_proc p on p.oid=to_regprocedure(expected.signature)
   where p.oid is not null and (md5(p.prosrc) <> expected.checksum or p.prosecdef <> expected.definer
     or p.provolatile::text <> expected.volatility
     or p.proconfig is distinct from array['search_path='||expected.path]);
  if changed is not null then
    raise exception 'Revisar las funciones de listas que cambiaron: %', changed;
  end if;
  if exists (
    select from pg_trigger where tgrelid = 'public.bikes'::regclass
      and tgname in ('table_changes_broadcast_insert','table_changes_broadcast_update','table_changes_broadcast_delete')
      and (tgfoid <> 'public.broadcast_table_changes()'::regprocedure or tgnargs<>0 or tgisinternal)
  ) then
    raise exception 'Hay un aviso de bicicletas con otra configuración.';
  end if;
end
$guard$;

drop trigger if exists table_changes_broadcast_insert on public.bikes;
drop trigger if exists table_changes_broadcast_update on public.bikes;
drop trigger if exists table_changes_broadcast_delete on public.bikes;
drop function if exists public.customer_directory_page_v1(jsonb);
drop function if exists public.customer_directory_fixture_v1(text,text,text,text,text,text,text,text,integer,text);
drop function if exists public.customer_directory_score_v1(text,text[],integer[],text[]);
drop function if exists public.customer_directory_typo_v1(text,text);
drop function if exists public.sales_invoice_page_v1(jsonb);
drop function if exists public.invoice_list_status_v1(text);
commit;
