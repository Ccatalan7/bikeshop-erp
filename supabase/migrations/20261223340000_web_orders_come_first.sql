-- Un pedido web es un cliente esperando para pagar, o que ya pagó: va antes que
-- todo lo demás de «Hoy» (dueño, 2026-12-23: «es algo importantísimo»). Y dice
-- qué producto hay que ir a buscar al estante.
begin;
set local lock_timeout = '5s';

create function public.online_order_what_internal(p_order_id uuid) returns text
language sql stable security definer set search_path = pg_catalog, public as $$
  select string_agg(line.said, ' + ' order by line.n) filter (where line.n <= 2)
         || case when count(*) > 2 then ' y ' || (count(*) - 2) || ' más' else '' end
    from (select row_number() over (order by i.created_at, i.id) as n,
                 case when i.quantity > 1 then trim(to_char(i.quantity, 'FM999990')) || ' × ' else '' end || btrim(i.product_name) as said
            from public.online_order_items i where i.order_id = p_order_id) line
$$;
revoke all on function public.online_order_what_internal(uuid) from public, anon, authenticated, service_role;

do $patch$
declare spec record; src text;
begin
  for spec in select * from (values
    ('public.agent_today_transfers_internal(uuid,uuid,timestamptz)',
     $old$'first'::text, 'shop'::text, 10::numeric,$old$,
     $new$'first'::text, 'shop'::text, case action.kind when 'web_transfer' then 10 else 1 end::numeric,$new$),
    ('public.agent_today_transfers_internal(uuid,uuid,timestamptz)',
     $old$'number', o.order_number, 'total', o.total,$old$,
     $new$'number', o.order_number, 'total', o.total, 'what', public.online_order_what_internal(o.id),$new$),
    ('public.agent_today_orders_internal(uuid,uuid,timestamptz)',
     $old$case web.word when 'pickup' then 'pickup' else 'first' end, 'shop', 12::numeric,$old$,
     $new$case web.word when 'pickup' then 'pickup' else 'first' end, 'shop', case web.word when 'pickup' then 12 else 1 end::numeric,$new$),
    ('public.agent_today_orders_internal(uuid,uuid,timestamptz)',
     $old$'city', web.shipping_city, 'total', web.total,$old$,
     $new$'city', web.shipping_city, 'total', web.total, 'what', public.online_order_what_internal(web.id),$new$),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)',
     $old$'Confirmar stock · ' || (p_data#>>'{web,number}')$old$,
     $new$'Confirmar el stock del pedido web ' || (p_data#>>'{web,number}') || coalesce(': ' || (p_data#>>'{web,what}'), '')$new$),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)',
     $old$'Transferencia sin llegar · ' || (p_data#>>'{web,number}')$old$,
     $new$'No llega la transferencia del pedido web ' || (p_data#>>'{web,number}')$new$),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)',
     $old$'Revisar comprobante · ' || (p_data#>>'{web,number}')$old$,
     $new$'Revisar el comprobante del pedido web ' || (p_data#>>'{web,number}')$new$)
  ) as x(fn, anchor, replacement)
  loop
    src := pg_get_functiondef(spec.fn::regprocedure);
    if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
      raise exception 'Revisar % antes de subir los pedidos web', spec.fn;
    end if;
    execute replace(src, spec.anchor, spec.replacement);
  end loop;
end
$patch$;

commit;
