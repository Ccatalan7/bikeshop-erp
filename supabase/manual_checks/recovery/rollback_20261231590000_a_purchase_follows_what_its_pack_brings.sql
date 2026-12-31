-- Vuelta atrás de 20261231590000: el origen de una compra vuelve a ser inamovible y la corrección se va. No toca
-- datos: una compra ya corregida queda corregida.
begin;

set local lock_timeout = '3s';

drop function if exists private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text);

create or replace function public.guard_supplier_resolution_evidence_mutation()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_guard text := coalesce(
    current_setting('app.supplier_resolution_write_guard', true),
    ''
  );
  v_expected text := txid_current()::text;
begin
  if tg_table_name = 'supplier_variant_resolution_revisions' then
    if tg_op = 'UPDATE'
       and v_guard = v_expected
       and old.state = 'active'
       and new.state = 'superseded'
       and (to_jsonb(new) - 'state') = (to_jsonb(old) - 'state') then
      return new;
    end if;
  end if;

  if tg_table_name = 'purchase_invoice_source_resolutions' then
    if tg_op = 'UPDATE'
       and v_guard = v_expected
       and old.purchase_invoice_id is null
       and old.bound_at is null
       and new.purchase_invoice_id is not null
       and new.bound_at is not null
       and (to_jsonb(new) - array['purchase_invoice_id', 'bound_at'])
         = (to_jsonb(old) - array['purchase_invoice_id', 'bound_at']) then
      return new;
    end if;
  end if;

  raise exception '% rows are append-only evidence', tg_table_name
    using errcode = '55000';
end;
$$;

revoke all on function public.guard_supplier_resolution_evidence_mutation()
  from public, anon, authenticated, service_role;

commit;
