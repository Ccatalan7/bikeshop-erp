-- The product form hides a product by saving the form (its save writes a
-- fixed list of columns), so the reason picked in its row of «Publicado en
-- la tienda online» is noted right after the save. Anyone of the workshop
-- who can save the product can note why it is off the web: it changes no
-- visibility, only the reason of a product that is already hidden.
create or replace function public.catalog_note_hidden_reason_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_reason text
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);
  if v_reason is null or v_reason not in ('stock_wrong', 'not_for_web') then
    raise exception 'catalog_web_hidden_reason_invalid' using errcode = '22023';
  end if;

  update public.products p
     set web_hidden_reason = v_reason
   where p.tenant_id = p_tenant_id
     and p.id = p_product_id
     and not (coalesce(p.is_active, true)
              and coalesce(p.is_published, false)
              and coalesce(p.show_on_website, false))
     and p.web_hidden_reason is distinct from v_reason;
  return found;
end;
$$;

comment on function public.catalog_note_hidden_reason_v1(uuid, uuid, text) is
  'Notes why a product already off the web was hidden (stock_wrong | not_for_web), after the product form saved it hidden (20261211234500).';

revoke all on function public.catalog_note_hidden_reason_v1(uuid, uuid, text) from public, anon;
grant execute on function public.catalog_note_hidden_reason_v1(uuid, uuid, text) to authenticated;
