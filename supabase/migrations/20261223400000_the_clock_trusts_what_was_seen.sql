-- El reloj confirma solo lo que alguien vio hace poco. Medido el 2026-12-23: de
-- 218 productos de la web con dos o más unidades, 73 se contaron, compraron o
-- vendieron en 90 días; y en medio año, de 28 conteos que corrigieron una ficha
-- que decía dos o más, en 11 no había ninguna. Escribirle «tenemos en stock» a
-- un cliente con eso es prometer lo que nadie sabe: lo demás avisa a una
-- persona, igual que la última unidad.
begin;
set local lock_timeout = '5s';

create function public.stock_seen_lately_internal(p_tenant_id uuid, p_product_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, public as $$
  select exists (select from public.stock_movements m
                  where m.tenant_id = p_tenant_id and m.product_id = p_product_id and m.created_at > now() - interval '90 days'
                    and (m.movement_type in ('purchase_receipt', 'purchase_invoice', 'sale', 'sales_invoice')
                         or m.movement_type like 'count%'))
      -- Un conteo sin diferencia no deja movimiento.
      or exists (select from public.stock_counts c
                  where c.tenant_id = p_tenant_id and c.product_id = p_product_id and c.counted_at > now() - interval '90 days')
$$;
revoke all on function public.stock_seen_lately_internal(uuid, uuid) from public, anon, authenticated, service_role;

do $patch$
declare src text := pg_get_functiondef('public.online_transfer_clock_may_internal(public.online_orders)'::regprocedure);
  anchor constant text := $a$select public.online_transfer_short_internal(o, 1) = '[]'::jsonb$a$;
begin
  if (length(src) - length(replace(src, anchor, ''))) / length(anchor) <> 1 then
    raise exception 'Revisar online_transfer_clock_may_internal';
  end if;
  execute replace(src, anchor, anchor || $n$
     and not exists (
       select from jsonb_array_elements(public.online_transfer_shelf_internal(o)) item
        where not public.stock_seen_lately_internal(o.tenant_id, (item->>'product_id')::uuid))$n$);
end
$patch$;

commit;
