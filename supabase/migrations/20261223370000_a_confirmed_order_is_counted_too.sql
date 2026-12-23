-- Un pedido confirmado también se cuenta: se venció lo apartado, la unidad se
-- vendió en el mesón, y sin corregir el ERP el pago no se puede registrar
-- (R-161). Con el conteo alcanzando, lo del pedido vuelve a quedar apartado.
begin;
set local lock_timeout = '5s';

do $patch$
declare src text := pg_get_functiondef('public.count_online_order_shelf_v1(uuid,uuid,integer,integer)'::regprocedure);
  spec record;
begin
  for spec in select * from (values
    ($a$  if state->>'active' <> 'true' or state->>'confirmed_at' is not null
     or not exists (select from jsonb_array_elements(state->'shelf') item where (item->>'product_id')::uuid = p_product_id) then$a$,
     $n$  if state->>'active' <> 'true'
     or not exists (select from jsonb_array_elements(public.online_transfer_shelf_internal(o)) item
                     where (item->>'product_id')::uuid = p_product_id) then$n$),
    ($a$    if released > 0 and public.online_transfer_missing_internal(o) = '[]'::jsonb then$a$,
     $n$    if (released > 0 or state->>'confirmed_at' is not null)
       and public.online_transfer_missing_internal(o) = '[]'::jsonb then$n$)
  ) as x(anchor, replacement)
  loop
    if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
      raise exception 'Revisar count_online_order_shelf_v1';
    end if;
    src := replace(src, spec.anchor, spec.replacement);
  end loop;
  execute src;
end
$patch$;

commit;
