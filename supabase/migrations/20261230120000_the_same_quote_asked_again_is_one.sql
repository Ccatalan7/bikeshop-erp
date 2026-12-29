-- La misma cotización pedida otra vez es una sola.
--
-- El 28-12-2026 un cliente pidió un producto y a los 92 segundos lo pidió de nuevo,
-- para agregar un comentario más largo. Quedaron dos: salía dos veces en «Hoy», había
-- que contestar las dos y una podía quedar sin respuesta. La llave de repetición no lo
-- ve, porque es una por envío.
--
-- Mientras nadie le haya contestado, pedir exactamente lo mismo agrega el comentario a
-- la que ya está. Con otro producto u otra cantidad sigue siendo otra cotización.

begin;

set local lock_timeout = '3s';

do $guard$
begin
  if (select md5(prosrc) from pg_proc
       where pronamespace = 'public'::regnamespace and proname = 'request_public_customer_quote_v1')
     is distinct from '89c55c57f71868c5be69c50936e7eb12' then
    raise exception 'Revisar request_public_customer_quote_v1: cambió desde que se escribió esta migración';
  end if;
end;
$guard$;

create or replace function public.customer_quote_waiting_same_internal(
  p_tenant_id uuid, p_customer_id uuid, p_items jsonb
)
 returns uuid
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with asked as (
    -- Como las guarda customer_quote_insert_lines_internal: una fila por producto.
    select (item ->> 'product_id')::uuid as product_id,
           least(99, sum(greatest(1, least(99, coalesce((item ->> 'quantity')::integer, 1)))))::integer as quantity
      from jsonb_array_elements(case when jsonb_typeof(p_items) = 'array' then p_items else '[]'::jsonb end) as item
     group by 1
  )
  select quote.id
    from public.customer_quotes quote
   where quote.tenant_id = p_tenant_id
     and quote.customer_id = p_customer_id
     and quote.source = 'web'
     and quote.status = 'confirming'
     -- Con una oferta mandada ya se le contestó: lo de ahora es otra pregunta.
     and quote.offered_at is null
     and quote.requested_at > clock_timestamp() - interval '7 days'
     and exists (select 1 from asked)
     and not exists (
       select 1
         from asked
         full join (select line.product_id, line.quantity from public.customer_quote_lines line
                     where line.quote_id = quote.id) as kept
           on kept.product_id = asked.product_id and kept.quantity = asked.quantity
        where kept.product_id is null or asked.product_id is null
     )
   order by quote.requested_at desc
   limit 1
$function$;
comment on function public.customer_quote_waiting_same_internal(uuid, uuid, jsonb) is
  'La cotización de la web de ese cliente que pide exactamente lo mismo y nadie ha contestado, de los últimos siete días.';
revoke all on function public.customer_quote_waiting_same_internal(uuid, uuid, jsonb) from public, anon, authenticated;

do $patch$
declare
  v_def text := pg_get_functiondef('public.request_public_customer_quote_v1(uuid, jsonb)'::regprocedure);
  v_declare constant text := E'  v_access jsonb;\nbegin\n';
  v_before constant text := E'  -- Freno a una cuenta que manda de más:';
  v_join constant text := $body$  -- Lo mismo otra vez, para agregar algo que no dijo: sigue siendo la misma
  -- (20261230120000). De a una por cliente, por si llegan juntas.
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text || ':quote-customer:' || v_customer.id::text, 0));
  v_same := public.customer_quote_waiting_same_internal(p_tenant_id, v_customer.id, p_request -> 'items');
  if v_same is not null then
    select * into v_existing from public.customer_quotes q
     where q.id = v_same and q.status = 'confirming' and q.offered_at is null
     for update;
    -- Un comentario que no cabe junto al anterior abre otra: no se pierde nada.
    if found and length(concat_ws(E'\n\n', v_existing.customer_notes, v_notes)) <= 2000 then
      v_said := v_notes is not null and position(v_notes in coalesce(v_existing.customer_notes, '')) = 0;
      update public.customer_quotes q
         set customer_notes = case when v_said then concat_ws(E'\n\n', q.customer_notes, v_notes) else q.customer_notes end,
             notify_email = (v_notify ->> 'notify_email')::boolean,
             notify_whatsapp = (v_notify ->> 'notify_whatsapp')::boolean,
             version = q.version + 1,
             updated_at = clock_timestamp()
       where q.id = v_existing.id;
      if v_said then
        perform public.customer_quote_log_internal(
          v_existing.id, 'note', 'customer', auth.uid(), 'web', null, null, jsonb_build_object('added', 'customer_notes'));
        perform public.customer_quote_notify_internal(
          v_existing.id, 'customer_quote_requested', 'Cotización: agregó un comentario', 'customer_quote_comment', v_existing.id, 'info');
      end if;
      v_access := public.customer_quote_issue_token_internal(
        v_existing.id, array['view_quote', 'respond_quote'], clock_timestamp() + interval '60 days'
      );
      return jsonb_build_object(
        'quote_id', v_existing.id, 'quote_number', v_existing.quote_number,
        'access_token', v_access ->> 'token', 'expires_at', v_access ->> 'expires_at',
        'replay', true, 'joined', case when v_said then 'comment' else 'same' end
      );
    end if;
  end if;

$body$;
begin
  if (length(v_def) - length(replace(v_def, v_declare, ''))) / length(v_declare) <> 1
     or (length(v_def) - length(replace(v_def, v_before, ''))) / length(v_before) <> 1 then
    raise exception 'request_public_customer_quote_v1 ya no dice lo que esta migración busca';
  end if;
  v_def := replace(v_def, v_declare, E'  v_access jsonb;\n  v_same uuid;\n  v_said boolean;\nbegin\n');
  v_def := replace(v_def, v_before, v_join || v_before);
  execute v_def;
end;
$patch$;

commit;
