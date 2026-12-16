-- Las compras existen para el ERP desde que se piden (2026-12-16).
--
-- El dueño: «recién existe conciencia en el ERP de esa compra al momento de que
-- esa compra llega al local con la factura… si no nos vamos a estar olvidando
-- siempre las cosas que compramos y después las podemos comprar 2 veces».
--
-- Medido ese día: una compra hecha en el portal de un proveedor tardaba
-- normalmente 13 días en existir para el ERP (el viaje, más los días que la
-- caja pasa en el local sin ingresarse), y una no había entrado nunca. El
-- rastro ya estaba guardado: el portal manda el detalle del pedido al correo
-- que el ERP lee, la factura electrónica también, y el transporte avisa cuándo
-- sale, cuánto cobra y quién recibió.
--
-- Desde esta migración:
--
-- * `supplier_orders` guarda cada pedido a un proveedor con sus líneas, y
--   `supplier_order_events` cada señal que se vio de él, con su fuente. Nadie
--   escribe nada: sale del correo (cada 10 minutos), del portal que la app lee
--   con la cuenta del taller, y de las compras que ya se mandan desde el ERP.
-- * Un formato de correo no se reconoce por el nombre del proveedor: se prueban
--   los formatos conocidos y queda el que cuadra, o sea, el que suma el neto
--   que el mismo correo declara. Si ninguno cuadra, el pedido queda igual y
--   dice que sus líneas no calzan.
-- * Es un espejo: no crea compras, no mueve stock, no escribe asientos y no
--   avisa a nadie. La compra sigue siendo `purchase_invoices`; cuando se
--   registra, el pedido queda ligado a ella y sale de la lista al recibirla.
--
-- Fuera del respaldo del taller a propósito: todo esto se vuelve a leer del
-- correo. Por eso los proveedores, productos y compras van sin llave foránea
-- (`restore_backup_uncovered_dependents`).
--
-- Apagarlo: `select cron.alter_job(jobid, active := false) from cron.job where
-- jobname = 'vinabike_supplier_orders';`

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- 1. El pedido, sus líneas y sus señales
-- ---------------------------------------------------------------------------

create table if not exists public.supplier_orders (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null,
  origin text not null,
  order_ref text not null,
  other_refs text[] not null default '{}',
  ordered_at timestamptz not null,
  net_amount numeric(14, 2),
  tax_amount numeric(14, 2),
  total_amount numeric(14, 2),
  lines_state text not null default 'none',
  purchase_invoice_id uuid,
  closed_at timestamptz,
  closed_reason text,
  closed_note text,
  closed_by uuid,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint supplier_orders_origin check (origin in ('mail', 'portal', 'erp')),
  constraint supplier_orders_ref check (btrim(order_ref) <> '' and length(order_ref) <= 60),
  constraint supplier_orders_lines_state check (lines_state in ('ok', 'mismatch', 'none')),
  constraint supplier_orders_erp check ((origin = 'erp') = (purchase_invoice_id is not null)),
  constraint supplier_orders_closed check (
    (closed_at is null and closed_reason is null)
    or (closed_at is not null and closed_reason in ('cancelled', 'not_coming', 'mistake')))
);

create unique index if not exists supplier_orders_ref_key
  on public.supplier_orders (tenant_id, supplier_id, order_ref)
  where origin <> 'erp';
create unique index if not exists supplier_orders_erp_key
  on public.supplier_orders (tenant_id, purchase_invoice_id)
  where origin = 'erp';
create index if not exists supplier_orders_open
  on public.supplier_orders (tenant_id, ordered_at desc)
  where closed_at is null;

comment on table public.supplier_orders is
  'Cada pedido a un proveedor desde que se hace, leído del correo, del portal o de la compra mandada desde el ERP (20261216104123). Espejo: no mueve stock ni contabilidad. `lines_state`: ok si las líneas suman el neto que declara el pedido, mismatch si no, none si no se pudieron leer.';

create table if not exists public.supplier_order_lines (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  order_id uuid not null references public.supplier_orders(id) on delete cascade,
  line_no integer not null,
  supplier_code text,
  description text not null,
  quantity numeric(14, 3) not null,
  unit_net numeric(14, 2),
  line_net numeric(14, 2),
  product_id uuid,
  constraint supplier_order_lines_quantity check (quantity > 0),
  constraint supplier_order_lines_key unique (order_id, line_no)
);

create index if not exists supplier_order_lines_product
  on public.supplier_order_lines (tenant_id, product_id)
  where product_id is not null;

comment on table public.supplier_order_lines is
  'Lo que trae cada pedido, como lo escribe el proveedor. `product_id` sólo cuando el código o el nombre completo son los de una sola ficha que ya se le compra a ese proveedor (20261216104123).';

create table if not exists public.supplier_order_events (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid,
  order_id uuid references public.supplier_orders(id) on delete cascade,
  kind text not null,
  occurred_at timestamptz not null,
  source_type text not null,
  source_id text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default clock_timestamp(),
  constraint supplier_order_events_kind check (kind in (
    'ordered', 'ready', 'invoiced', 'shipped', 'out_for_delivery', 'delivered',
    'registered', 'received')),
  constraint supplier_order_events_source check (source_type in (
    'mail', 'portal', 'purchase_invoice', 'purchase_receipt')),
  constraint supplier_order_events_key unique (tenant_id, source_type, source_id, kind)
);

create index if not exists supplier_order_events_order
  on public.supplier_order_events (order_id, occurred_at)
  where order_id is not null;
create index if not exists supplier_order_events_loose
  on public.supplier_order_events (tenant_id, occurred_at desc)
  where order_id is null;

comment on table public.supplier_order_events is
  'Cada señal vista de un pedido a proveedor, con su fuente; una fuente no cuenta dos veces (20261216104123). Sin `order_id`: una señal que todavía no tiene pedido (un bulto del transporte de un proveedor cuyo portal no manda correo).';

-- Hasta dónde se leyó el correo de cada taller. Con esto una pasada sin correo
-- nuevo no vuelve a leer las promociones de los últimos días, y si la agenda
-- estuvo detenida retoma donde quedó.
create table if not exists public.supplier_order_reads (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  read_until timestamptz not null,
  updated_at timestamptz not null default clock_timestamp()
);

comment on table public.supplier_order_reads is
  'Hasta qué correo guardado se leyeron los pedidos a proveedores (20261216104123). Borrar la fila hace releer los últimos 120 días.';

alter table public.supplier_order_reads enable row level security;
revoke all on public.supplier_order_reads from public, anon, authenticated;
grant all on public.supplier_order_reads to service_role;

alter table public.supplier_orders enable row level security;
alter table public.supplier_order_lines enable row level security;
alter table public.supplier_order_events enable row level security;

revoke all on public.supplier_orders from public, anon, authenticated;
revoke all on public.supplier_order_lines from public, anon, authenticated;
revoke all on public.supplier_order_events from public, anon, authenticated;
grant select on public.supplier_orders to authenticated;
grant select on public.supplier_order_lines to authenticated;
grant select on public.supplier_order_events to authenticated;
grant all on public.supplier_orders to service_role;
grant all on public.supplier_order_lines to service_role;
grant all on public.supplier_order_events to service_role;

drop policy if exists supplier_orders_read on public.supplier_orders;
create policy supplier_orders_read on public.supplier_orders
  for select to authenticated using (tenant_id = (select public.user_tenant_id()));
drop policy if exists supplier_order_lines_read on public.supplier_order_lines;
create policy supplier_order_lines_read on public.supplier_order_lines
  for select to authenticated using (tenant_id = (select public.user_tenant_id()));
drop policy if exists supplier_order_events_read on public.supplier_order_events;
create policy supplier_order_events_read on public.supplier_order_events
  for select to authenticated using (tenant_id = (select public.user_tenant_id()));

-- ---------------------------------------------------------------------------
-- 2. Leer un correo de pedido
-- ---------------------------------------------------------------------------

-- El cuerpo en líneas limpias. Algunos portales mandan UTF-8 anunciado como
-- Latin-1 («DirecciÃ³n»); se devuelve a su forma línea por línea, porque una
-- línea con un emoji no se puede pasar por Latin-1 y no debe dejar mal al resto.
create or replace function public.supplier_order_clean_text_internal(p_text text)
returns text
language plpgsql
immutable
set search_path = pg_catalog, public
as $function$
declare
  v_line text;
  v_out text := '';
  v_try text;
  v_pass integer;
begin
  foreach v_line in array string_to_array(
      replace(replace(coalesce(p_text, ''), chr(13), ''), chr(160), ' '), chr(10)) loop
    for v_pass in 1..2 loop
      exit when v_line !~ '[ÃÂ]';
      v_try := null;
      begin
        v_try := convert_from(convert_to(v_line, 'WIN1252'), 'UTF8');
      exception when others then
        begin
          v_try := convert_from(convert_to(v_line, 'LATIN1'), 'UTF8');
        exception when others then
          v_try := null;
        end;
      end;
      exit when v_try is null;
      v_line := v_try;
    end loop;
    v_line := btrim(regexp_replace(v_line, '[ \t]+', ' ', 'g'));
    if v_line <> '' then
      v_out := v_out || v_line || chr(10);
    end if;
  end loop;
  return v_out;
end;
$function$;

-- Las líneas de un pedido y sus totales. Cada formato conocido propone las
-- suyas y gana el que suma uno de los netos (o el total) que el mismo texto
-- declara: así un formato no se confunde con otro y un cambio de plantilla del
-- proveedor se nota en vez de guardar cantidades equivocadas.
create or replace function public.supplier_order_lines_read_internal(p_text text)
returns jsonb
language plpgsql
immutable
set search_path = pg_catalog, public
as $function$
declare
  v_text text := chr(10) || coalesce(p_text, '') || chr(10);
  v_fold text;
  v_nets numeric[];
  v_net numeric;
  v_tax numeric;
  v_total numeric;
  v_candidates jsonb[] := '{}';
  v_lines jsonb;
  v_line text;
  v_buffer text := '';
  v_match text[];
  v_sum numeric;
  v_count integer;
  v_best jsonb := '[]'::jsonb;
  v_state text := 'none';
  v_candidate jsonb;
begin
  v_fold := public.mail_fold_internal(v_text);

  select array_agg(public.mail_amount_internal(m[1])) into v_nets
    from regexp_matches(v_fold,
      '\n(?:total neto|neto descuento|neto|sub-?total)\s*:?\s*\$?\s*([0-9.]{2,12})(?=\n)', 'g') as m
   where public.mail_amount_internal(m[1]) > 0;
  select public.mail_amount_internal(m[1]) into v_total
    from regexp_matches(v_fold,
      '\ntotal(?: bruto)?\s*:?\s*\$?\s*([0-9.]{2,12})(?=\n)', 'g') with ordinality as r(m, ord)
   order by ord desc limit 1;
  v_match := regexp_match(v_fold,
    '\ni\.?v\.?a\.?(?: ?\(?19 ?%\)?)?\s*:?\s*\$?\s*([0-9.]{2,12})(?=\n)');
  v_tax := public.mail_amount_internal(v_match[1]);
  -- El neto que vale es el de después del descuento, el último que se declara.
  v_net := v_nets[array_upper(v_nets, 1)];

  -- Código / cantidad / producto / $ unitario / $ total, cada uno en su línea.
  select jsonb_agg(jsonb_build_object(
           'code', m[1], 'quantity', m[2]::numeric, 'description', m[3],
           'unit', public.mail_amount_internal(m[4]),
           'total', public.mail_amount_internal(m[5])) order by ord)
    into v_lines
    from regexp_matches(v_text,
      '\n(\S{2,24})\n([0-9]{1,4})\n([^\n]{3,200})\n\$ ?([0-9.]{2,12})\n\$ ?([0-9.]{2,12})(?=\n)', 'g')
      with ordinality as r(m, ord);
  if v_lines is not null then v_candidates := v_candidates || v_lines; end if;

  -- Producto / código / cantidad / precio unitario.
  select jsonb_agg(jsonb_build_object(
           'code', m[2], 'quantity', m[3]::numeric, 'description', m[1],
           'unit', public.mail_amount_internal(m[4]),
           'total', m[3]::numeric * public.mail_amount_internal(m[4])) order by ord)
    into v_lines
    from regexp_matches(v_text,
      '\n([^\n]{4,200})\n(\S{2,24})\n([0-9]{1,4})\n(?:[0-9]{1,3} ?%\n)?\$? ?([0-9.]{2,12})(?=\n)', 'g')
      with ordinality as r(m, ord);
  if v_lines is not null then v_candidates := v_candidates || v_lines; end if;

  -- Producto / cantidad / $ total de la línea, sin código (las tiendas de
  -- WooCommerce escriben así el correo del pedido).
  select jsonb_agg(jsonb_build_object(
           'quantity', m[2]::numeric, 'description', m[1],
           'unit', case when m[2]::numeric > 0
                        then round(public.mail_amount_internal(m[3]) / m[2]::numeric, 2) end,
           'total', public.mail_amount_internal(m[3])) order by ord)
    into v_lines
    from regexp_matches(v_text,
      '\n([^\n]{4,200})\n([0-9]{1,4})\n\$ ?([0-9.]{2,12})(?=\n)', 'g') with ordinality as r(m, ord);
  if v_lines is not null then v_candidates := v_candidates || v_lines; end if;

  -- Todo en una línea: código producto cantidad $ unitario $ total. Un nombre
  -- largo se parte en dos líneas: se juntan hasta que aparece el total.
  v_lines := '[]'::jsonb;
  foreach v_line in array string_to_array(v_text, chr(10)) loop
    v_buffer := btrim(v_buffer || ' ' || v_line);
    v_match := regexp_match(v_buffer,
      '^(\S{2,24}) (.{3,220}) ([0-9]{1,4}) \$ ?([0-9.]{2,12}) \$ ?([0-9.]{2,12})$');
    if v_match is not null then
      v_lines := v_lines || jsonb_build_array(jsonb_build_object(
        'code', v_match[1], 'quantity', v_match[3]::numeric, 'description', v_match[2],
        'unit', public.mail_amount_internal(v_match[4]),
        'total', public.mail_amount_internal(v_match[5])));
      v_buffer := '';
    elsif public.mail_fold_internal(v_line) ~ '(^|\W)(codigo|cantidad|precio|total|neto|iva)(\W|$)'
       or length(v_buffer) > 260 then
      v_buffer := '';
    end if;
  end loop;
  if jsonb_array_length(v_lines) > 0 then v_candidates := v_candidates || v_lines; end if;

  -- El mismo formato con la tabla pegada, como quedó el correo que se guardó
  -- antes de que el lector separara las celdas: «12345Piñón … 1$ 9.990$ 9.990».
  -- Se puede cortar porque un monto siempre termina en un grupo de tres cifras.
  if v_nets is null then
    v_buffer := regexp_replace(regexp_replace(v_text, '!\n', '', 'g'), '\s+', ' ', 'g');
    select array_agg(public.mail_amount_internal(m[1])) into v_nets
      from regexp_matches(public.mail_fold_internal(v_buffer),
        '(?:total neto|neto descuento) ?\$ ?([0-9]{1,3}(?:\.[0-9]{3})+)', 'g') as m;
    if v_nets is not null then
      v_net := v_nets[array_upper(v_nets, 1)];
      v_match := regexp_match(public.mail_fold_internal(v_buffer),
        '[0-9]iva ?\$ ?([0-9]{1,3}(?:\.[0-9]{3})+)total ?\$ ?([0-9]{1,3}(?:\.[0-9]{3})+)');
      v_tax := public.mail_amount_internal(v_match[1]);
      v_total := public.mail_amount_internal(v_match[2]);
      -- Lo de antes del encabezado trae teléfono y dirección, que parecen códigos.
      v_buffer := regexp_replace(v_buffer, '^.*Cantidad ?Precio ?Total', '', 'i');
      select jsonb_agg(jsonb_build_object(
               'code', m[1], 'quantity', m[3]::numeric, 'description', btrim(m[2]),
               'unit', public.mail_amount_internal(m[4]),
               'total', public.mail_amount_internal(m[5])) order by ord)
        into v_lines
        from regexp_matches(v_buffer,
          '([0-9]{4,6})([^$]{3,240}) ([0-9]{1,3})\$ ?([0-9]{1,3}(?:\.[0-9]{3})+)\$ ?([0-9]{1,3}(?:\.[0-9]{3})+)', 'g')
          with ordinality as r(m, ord);
      if v_lines is not null then v_candidates := v_candidates || v_lines; end if;
    end if;
  end if;

  foreach v_candidate in array v_candidates loop
    select jsonb_agg(l order by ord) into v_candidate
      from jsonb_array_elements(v_candidate) with ordinality as e(l, ord)
     where (l->>'quantity')::numeric > 0 and (l->>'total')::numeric > 0;
    continue when v_candidate is null;
    v_count := jsonb_array_length(v_candidate);
    select sum((l->>'total')::numeric) into v_sum from jsonb_array_elements(v_candidate) l;
    -- Cada línea puede venir redondeada al peso.
    if exists (
         select 1 from unnest(v_nets || v_total) declared
          where declared > 0 and abs(declared - v_sum) <= v_count + 1) then
      v_best := v_candidate;
      v_state := 'ok';
      exit;
    elsif v_state = 'none' or v_count > jsonb_array_length(v_best) then
      v_best := v_candidate;
      v_state := 'mismatch';
    end if;
  end loop;

  return jsonb_strip_nulls(jsonb_build_object(
    'lines', v_best, 'lines_state', v_state,
    'net', v_net, 'tax', v_tax, 'total', v_total));
end;
$function$;

-- Qué dice un correo de un proveedor sobre un pedido: `ordered` (lo recibieron,
-- con sus líneas), `ready` (está preparado), `invoiced` (lo facturaron). Null si
-- no habla de un pedido nuestro (una promoción, por ejemplo).
create or replace function public.supplier_order_mail_read_internal(p_subject text, p_body text)
returns jsonb
language plpgsql
immutable
set search_path = pg_catalog, public
as $function$
declare
  v_subject text := public.mail_fold_internal(
    replace(public.supplier_order_clean_text_internal(p_subject), chr(10), ' '));
  v_text text := public.supplier_order_clean_text_internal(left(coalesce(p_body, ''), 30000));
  v_fold text := chr(10) || public.mail_fold_internal(v_text);
  v_kind text;
  v_match text[];
  v_ref text;
  v_folio text;
  v_total numeric;
  v_others jsonb;
  v_read jsonb;
begin
  v_kind := case
    when v_subject ~ '(facturad|documento tributario|documento electronico|factura electronica)'
      then 'invoiced'
    when v_subject ~ '(esta listo|ya esta completo|ha sido completado|listo para (despacho|retiro)|pedido preparado)'
      then 'ready'
    when v_subject ~ '(recibido (tu|su) pedido|recibimos (tu|su) pedido|pedido web|orden de pedido|pedido ingresado|confirmacion (del|de tu|de su) pedido|gracias por (tu|su) (pedido|compra))'
      then 'ordered'
  end;
  if v_kind is null then return null; end if;

  v_match := regexp_match(v_subject, '(?:pedido|orden)[^0-9]{0,20}([0-9]{3,12})(?![0-9])');
  if v_match is null and v_kind <> 'invoiced' then
    v_match := regexp_match(v_fold,
      '(?:pedido|orden)(?: de pedido)?(?: numero| nro\.?| n°| no\.?)?\s*:?\s*#\s*([0-9]{3,12})(?![0-9])');
    if v_match is null then
      v_match := regexp_match(v_fold,
        '(?:pedido|orden de pedido) (?:numero|nro\.?|n°|no\.?)\s*:?\s*([0-9]{3,12})(?![0-9])');
    end if;
  end if;
  v_ref := v_match[1];

  select jsonb_agg(distinct m[1]) into v_others
    from regexp_matches(v_fold, 'nota de venta[^0-9\n]{0,12}([0-9]{4,12})(?![0-9])', 'g') as m;

  if v_kind = 'invoiced' then
    v_match := regexp_match(v_subject, 'documento tributario electronico n(?:ro|°|o)?\.? ?([0-9]{2,12})');
    if v_match is null then v_match := regexp_match(v_fold, '\nfolio\s*:?\s*([0-9]{2,12})(?=\n)'); end if;
    if v_match is null then v_match := regexp_match(v_fold, '\mfac(?:tura)?[ -]?(?:n°)? ?([0-9]{3,12})(?=\n)'); end if;
    v_folio := v_match[1];
    v_match := regexp_match(v_fold, '\mmonto[^0-9]{0,40}([0-9]{1,3}(?:\.[0-9]{3})+|[0-9]{4,9})');
    if v_match is null then
      v_match := regexp_match(v_fold, '\ntotal[^0-9]{0,6}([0-9]{1,3}(?:\.[0-9]{3})+|[0-9]{4,9})');
    end if;
    v_total := public.mail_amount_internal(v_match[1]);
    if v_ref is null and v_folio is null and v_total is null then return null; end if;
    return jsonb_strip_nulls(jsonb_build_object(
      'kind', v_kind, 'ref', v_ref, 'other_refs', v_others, 'folio', v_folio, 'total', v_total));
  end if;

  v_read := public.supplier_order_lines_read_internal(v_text);
  if v_ref is null then return null; end if;
  return v_read || jsonb_strip_nulls(jsonb_build_object(
    'kind', v_kind, 'ref', v_ref, 'other_refs', v_others));
end;
$function$;

-- Qué dice un aviso del transporte: el número del envío, quién lo mandó, cuánto
-- cobra al entregar y quién lo recibió.
create or replace function public.supplier_order_freight_read_internal(p_subject text, p_body text)
returns jsonb
language plpgsql
immutable
set search_path = pg_catalog, public
as $function$
declare
  v_subject text := public.mail_fold_internal(p_subject);
  v_text text := chr(10) || public.supplier_order_clean_text_internal(left(coalesce(p_body, ''), 12000));
  v_kind text;
  v_freight text;
  v_sender text;
  v_due numeric;
  v_receiver text;
  v_packages integer;
  v_match text[];
begin
  v_kind := case
    when v_subject ~ '(en camino|sera entregado|en reparto)' then 'out_for_delivery'
    when v_subject ~ '(entregado|entregamos)' then 'delivered'
    when v_subject ~ '(despacho de orden de flete|en nuestras manos|recibimos tu (envio|pedido))' then 'shipped'
  end;
  if v_kind is null then return null; end if;

  v_match := regexp_match(v_text,
    '(?:N.mero de (?:Solicitud|env.o)|N. de orden)\s*:?\s*([0-9]{6,14})', 'i');
  if v_match is null then
    v_match := regexp_match(p_subject, 'pedido\s+n\s*.\s*([0-9]{6,14})', 'i');
  end if;
  v_freight := v_match[1];
  if v_freight is null then return null; end if;

  v_match := regexp_match(v_text, '\n(?:Creador de la solicitud|Enviado por)\s*:?\s*([^\n]{2,90})\n', 'i');
  if v_match is null then
    v_match := regexp_match(v_text, '\mpedido de ([^\n,]{2,90}?)\s*,?\s*N.? ?[0-9]{6}', 'i');
  end if;
  v_sender := nullif(btrim(v_match[1], ' .:'), '');

  v_match := regexp_match(v_text, '(?:POR PAGAR|Valor del env.o\s*:?|cancelar)\s*\$?\s*([0-9][0-9.,]{2,10})', 'i');
  if v_match is not null then
    v_due := nullif(regexp_replace(v_match[1], '[^0-9]', '', 'g'), '')::numeric;
  end if;
  v_match := regexp_match(v_text, '\nCantidad de bultos\s*:?\s*([0-9]{1,3})\n', 'i');
  v_packages := v_match[1]::integer;
  v_match := regexp_match(v_text, '\nRecibido por\s*:?\s*([^\n]{2,80})\n', 'i');
  v_receiver := nullif(btrim(v_match[1], ' .'), '');

  return jsonb_strip_nulls(jsonb_build_object(
    'kind', v_kind, 'freight_order', v_freight, 'sender', v_sender,
    'due', v_due, 'packages', v_packages, 'received_by', v_receiver));
end;
$function$;

-- El proveedor que escribe su razón social en el transporte. Sólo si es uno.
create or replace function public.supplier_order_supplier_by_name_internal(p_tenant_id uuid, p_name text)
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select case when count(*) = 1 then (array_agg(s.id))[1] end
    from public.suppliers s
   where s.tenant_id = p_tenant_id
     and coalesce(s.is_active, true)
     and (public.mail_names_match_internal(p_name, s.legal_name)
          or public.mail_names_match_internal(p_name, s.trade_name)
          or public.mail_names_match_internal(p_name, s.name)
          or exists (
            select 1 from unnest(coalesce(s.aliases, '{}'::text[])) a
             where public.mail_names_match_internal(p_name, a)))
$function$;

-- ---------------------------------------------------------------------------
-- 3. Guardar un pedido y elegir a cuál pertenece una señal
-- ---------------------------------------------------------------------------

-- Crea el pedido o completa el que ya existe. Las líneas sólo se cambian por
-- unas mejores: un segundo correo del mismo pedido que no cuadra no pisa las
-- que sí cuadraban.
create or replace function public.supplier_order_save_internal(
  p_tenant_id uuid,
  p_supplier_id uuid,
  p_origin text,
  p_ordered_at timestamptz,
  p_read jsonb
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_id uuid;
  v_old_state text;
  v_state text := coalesce(p_read->>'lines_state', 'none');
  v_others text[] := coalesce(array(
    select jsonb_array_elements_text(coalesce(p_read->'other_refs', '[]'::jsonb))), '{}');
begin
  insert into public.supplier_orders as o (
    tenant_id, supplier_id, origin, order_ref, other_refs, ordered_at,
    net_amount, tax_amount, total_amount
  ) values (
    p_tenant_id, p_supplier_id, p_origin, p_read->>'ref', v_others, p_ordered_at,
    (p_read->>'net')::numeric, (p_read->>'tax')::numeric, (p_read->>'total')::numeric
  )
  on conflict (tenant_id, supplier_id, order_ref) where origin <> 'erp' do update
    set ordered_at = least(o.ordered_at, excluded.ordered_at),
        other_refs = array(select distinct r from unnest(o.other_refs || excluded.other_refs) r order by r),
        net_amount = coalesce(o.net_amount, excluded.net_amount),
        tax_amount = coalesce(o.tax_amount, excluded.tax_amount),
        total_amount = coalesce(o.total_amount, excluded.total_amount),
        updated_at = clock_timestamp()
  returning o.id, o.lines_state into v_id, v_old_state;

  if v_state <> 'none' and (v_old_state = 'none' or (v_old_state = 'mismatch' and v_state = 'ok')) then
    delete from public.supplier_order_lines where order_id = v_id;
    insert into public.supplier_order_lines (
      tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net)
    select p_tenant_id, v_id, ord::integer, nullif(btrim(l->>'code'), ''),
           left(btrim(l->>'description'), 300), (l->>'quantity')::numeric,
           (l->>'unit')::numeric, (l->>'total')::numeric
      from jsonb_array_elements(p_read->'lines') with ordinality as e(l, ord);
    update public.supplier_orders
       set lines_state = v_state, updated_at = clock_timestamp()
     where id = v_id;
  end if;
  return v_id;
end;
$function$;

-- A qué pedido pertenece una señal. Primero lo que la nombra (el número del
-- pedido, la nota de venta, el mismo envío). Si no nombra ninguno, el último
-- pedido de ese proveedor hecho antes, que todavía no se recibe; un despacho
-- además busca uno que no tenga ya su propio envío.
create or replace function public.supplier_order_pick_internal(
  p_tenant_id uuid,
  p_supplier_id uuid,
  p_at timestamptz,
  p_refs text[],
  p_freight_order text
)
returns uuid
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_id uuid;
begin
  if p_supplier_id is null then return null; end if;

  if p_freight_order is not null then
    select e.order_id into v_id
      from public.supplier_order_events e
     where e.tenant_id = p_tenant_id
       and e.order_id is not null
       and e.details->>'freight_order' = p_freight_order
     limit 1;
    if v_id is not null then return v_id; end if;
  end if;

  if cardinality(coalesce(p_refs, '{}')) > 0 then
    select o.id into v_id
      from public.supplier_orders o
     where o.tenant_id = p_tenant_id
       and o.supplier_id = p_supplier_id
       and o.origin <> 'erp'
       and (o.order_ref = any(p_refs) or o.other_refs && p_refs)
     order by o.ordered_at desc
     limit 1;
    return v_id;
  end if;

  select o.id into v_id
    from public.supplier_orders o
   where o.tenant_id = p_tenant_id
     and o.supplier_id = p_supplier_id
     and o.closed_at is null
     and o.ordered_at <= p_at + interval '1 hour'
     and o.ordered_at > p_at - interval '45 days'
     and not exists (
       select 1 from public.supplier_order_events e
        where e.order_id = o.id and e.kind = 'received' and e.occurred_at < p_at - interval '1 hour')
     and (p_freight_order is null or not exists (
       select 1 from public.supplier_order_events e
        where e.order_id = o.id and e.details ? 'freight_order'))
     and (p_freight_order is not null or o.order_ref not like 'Factura %')
   -- Con dos pedidos abiertos, sale primero el que ya estaba listo.
   order by (p_freight_order is not null and exists (
              select 1 from public.supplier_order_events e
               where e.order_id = o.id and e.kind in ('ready', 'invoiced'))) desc,
            o.ordered_at desc
   limit 1;
  return v_id;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. La pasada
-- ---------------------------------------------------------------------------

create or replace function public.supplier_orders_settle_internal(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  m record;
  e record;
  v_since timestamptz;
  v_until timestamptz;
  v_read jsonb;
  v_order uuid;
  v_supplier uuid;
  v_orders integer := 0;
  v_events integer := 0;
  v_attached integer := 0;
  v_registered integer := 0;
  v_received integer := 0;
  v_matched integer := 0;
  v_failed integer := 0;
  v_rows integer;
begin
  -- Una pasada a la vez por taller: la de la agenda y la que sigue a leer un
  -- portal no crean dos veces el mismo pedido.
  if not pg_try_advisory_xact_lock(hashtextextended('supplier_orders:' || p_tenant_id::text, 0)) then
    return jsonb_build_object('skipped', 'busy');
  end if;
  select r.read_until into v_since from public.supplier_order_reads r where r.tenant_id = p_tenant_id;

  -- 4.1 Lo que se mandó desde el ERP y sigue viajando. Una hora de margen: al
  -- ingresar una factura que ya llegó, la compra pasa por «Enviada» unos
  -- segundos y eso no es un pedido.
  insert into public.supplier_orders (
    tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount,
    purchase_invoice_id)
  select pi.tenant_id, pi.supplier_id, 'erp', coalesce(nullif(btrim(pi.invoice_number), ''), pi.id::text),
         pi.sent_date, nullif(pi.net_amount, 0), nullif(pi.iva_amount, 0), nullif(pi.total, 0), pi.id
    from public.purchase_invoices pi
   where pi.tenant_id = p_tenant_id
     and pi.supplier_id is not null
     and pi.status in ('sent', 'confirmed', 'paid')
     and pi.sent_date < now() - interval '1 hour'
     and pi.sent_date > now() - interval '60 days'
     and pi.received_date is null
     and not exists (
       select 1 from public.purchase_receipts r
        where r.purchase_invoice_id = pi.id and r.tenant_id = pi.tenant_id and r.status = 'posted')
     and not exists (
       select 1 from public.supplier_order_events ev
        where ev.tenant_id = pi.tenant_id and ev.source_type = 'purchase_invoice'
          and ev.source_id = pi.id::text and ev.kind = 'registered')
  on conflict (tenant_id, purchase_invoice_id) where origin = 'erp' do nothing;
  get diagnostics v_rows = row_count;
  v_orders := v_orders + v_rows;

  -- 4.2 El correo que se guardó desde la última pasada, en el orden en que llegó.
  for m in
    select x.id, x.subject, x.body_text, x.received_at, x.updated_at, x.sender_party_type,
           x.sender_party_id, x.sender_label
      from public.mail_messages x
     where x.tenant_id = p_tenant_id
       and x.direction = 'in'
       and x.received_at >= now() - interval '120 days'
       -- `updated_at`: el correo de un proveedor que se registra después cambia
       -- de dueño sin volver a llegar.
       and (v_since is null or x.updated_at > v_since)
       and x.kind in ('supplier_order', 'supplier_invoice', 'shipment')
       and x.sender_party_type in ('supplier', 'courier')
       and not exists (
         select 1 from public.supplier_order_events ev
          where ev.tenant_id = p_tenant_id and ev.source_type = 'mail' and ev.source_id = x.id::text)
     order by x.received_at, x.id
  loop
    begin
      v_until := greatest(v_until, m.updated_at);
      if m.sender_party_type = 'courier' then
        v_read := public.supplier_order_freight_read_internal(m.subject, m.body_text);
        continue when v_read is null;
        v_supplier := public.supplier_order_supplier_by_name_internal(p_tenant_id, v_read->>'sender');
        v_order := public.supplier_order_pick_internal(
          p_tenant_id, v_supplier, m.received_at, null, v_read->>'freight_order');
        v_read := v_read || jsonb_strip_nulls(jsonb_build_object('carrier', m.sender_label));
      else
        v_read := public.supplier_order_mail_read_internal(m.subject, m.body_text);
        continue when v_read is null;
        v_supplier := m.sender_party_id;
        if v_read->>'kind' = 'ordered'
           or (v_read->>'kind' = 'ready' and jsonb_array_length(coalesce(v_read->'lines', '[]'::jsonb)) > 0) then
          v_order := public.supplier_order_pick_internal(
            p_tenant_id, v_supplier, m.received_at, array[v_read->>'ref'], null);
          if v_order is null then v_orders := v_orders + 1; end if;
          v_order := public.supplier_order_save_internal(
            p_tenant_id, v_supplier, 'mail', m.received_at, v_read);
        else
          v_order := public.supplier_order_pick_internal(
            p_tenant_id, v_supplier, m.received_at,
            case when v_read ? 'ref' then array[v_read->>'ref'] end, null);
          -- Nombra un pedido que no conocemos: o es el mismo con otro número
          -- (la nota de venta, si el total es igual), o se hizo por teléfono o
          -- por chat y éste es su primer correo.
          if v_order is null and v_read ? 'ref' then
            select so.id into v_order
              from public.supplier_orders so
             where so.tenant_id = p_tenant_id and so.supplier_id = v_supplier
               and so.origin <> 'erp' and so.closed_at is null
               and so.ordered_at <= m.received_at
               and so.ordered_at > m.received_at - interval '30 days'
               and abs(so.total_amount - (v_read->>'total')::numeric) <= 5
             order by so.ordered_at desc
             limit 1;
            if v_order is null then
              v_order := public.supplier_order_save_internal(
                p_tenant_id, v_supplier, 'mail', m.received_at, v_read);
              v_orders := v_orders + 1;
            end if;
          end if;
          -- La factura electrónica de un pedido que nadie vio: sólo si a ese
          -- proveedor se le compran productos (el dominio y la luz también
          -- mandan factura y no son mercadería).
          if v_order is null and v_read->>'kind' = 'invoiced' and v_read ? 'folio' and not (v_read ? 'ref')
             and exists (
               select 1 from public.purchase_invoice_lines pil
                 join public.purchase_invoices pi on pi.id = pil.purchase_invoice_id
                where pi.tenant_id = p_tenant_id and pi.supplier_id = v_supplier and pil.product_id is not null) then
            v_order := public.supplier_order_save_internal(
              p_tenant_id, v_supplier, 'mail', m.received_at,
              v_read || jsonb_build_object('ref', 'Factura ' || (v_read->>'folio')));
            v_orders := v_orders + 1;
          end if;
          if v_order is not null and (v_read ? 'other_refs' or v_read ? 'ref') then
            update public.supplier_orders ord
               set other_refs = array(
                     select distinct r
                       from unnest(ord.other_refs || array(
                         select jsonb_array_elements_text(coalesce(v_read->'other_refs', '[]'::jsonb)))
                         || (v_read->>'ref')) r
                      where r is not null and r <> ord.order_ref
                      order by r),
                   updated_at = clock_timestamp()
             where ord.id = v_order;
          end if;
        end if;
      end if;

      insert into public.supplier_order_events (
        tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
      values (
        p_tenant_id, v_supplier, v_order, v_read->>'kind', m.received_at, 'mail', m.id::text,
        v_read - 'lines' - 'kind')
      on conflict (tenant_id, source_type, source_id, kind) do nothing;
      get diagnostics v_rows = row_count;
      v_events := v_events + v_rows;
    exception when others then
      -- Un correo que no se deja leer no detiene a los demás. Se cuenta y sale
      -- en el resultado de la pasada.
      v_failed := v_failed + 1;
    end;
  end loop;

  -- Diez minutos de traslape: dos correos guardados a la vez pueden confirmarse
  -- en otro orden. Lo ya leído no se repite.
  insert into public.supplier_order_reads as r (tenant_id, read_until)
  values (p_tenant_id, coalesce(v_until, v_since, now() - interval '1 day') - interval '10 minutes')
  on conflict (tenant_id) do update
    set read_until = greatest(r.read_until, excluded.read_until), updated_at = clock_timestamp();

  -- 4.3 Señales que llegaron antes que su pedido: el transporte avisa y el
  -- portal se lee después. Sólo las de un proveedor que ahora sí tiene uno.
  for e in
    select ev.* from public.supplier_order_events ev
     where ev.tenant_id = p_tenant_id and ev.order_id is null and ev.supplier_id is not null
       and ev.occurred_at > now() - interval '45 days'
       and exists (
         select 1 from public.supplier_orders so
          where so.tenant_id = p_tenant_id and so.supplier_id = ev.supplier_id and so.closed_at is null
            and so.ordered_at <= ev.occurred_at + interval '1 hour'
            and so.ordered_at > ev.occurred_at - interval '45 days')
     order by ev.occurred_at, ev.id
  loop
    v_order := public.supplier_order_pick_internal(
      p_tenant_id, e.supplier_id, e.occurred_at,
      case when e.details ? 'ref' then array[e.details->>'ref'] end, e.details->>'freight_order');
    if v_order is not null then
      update public.supplier_order_events set order_id = v_order where id = e.id;
      v_attached := v_attached + 1;
    end if;
  end loop;

  -- 4.4 La compra ya registrada. Se suelta la que se borró, se anuló o volvió a
  -- borrador.
  delete from public.supplier_order_events ev
   where ev.tenant_id = p_tenant_id
     and ev.source_type = 'purchase_invoice'
     and not exists (
       select 1 from public.purchase_invoices pi
        where pi.id::text = ev.source_id and pi.tenant_id = p_tenant_id
          and pi.status not in ('draft', 'cancelled'));
  delete from public.supplier_orders so
   where so.tenant_id = p_tenant_id and so.origin = 'erp'
     and not exists (
       select 1 from public.purchase_invoices pi
        where pi.id = so.purchase_invoice_id and pi.tenant_id = p_tenant_id
          and pi.status not in ('draft', 'cancelled'));

  -- Cada compra va con el pedido que mejor le calza: el de su folio; si no, el
  -- del mismo total; si no, el que tiene al menos la mitad de sus códigos. Un
  -- pedido se puede facturar en dos, así que sigue abierto tres semanas más.
  with orders as (
    select so.id, so.supplier_id, so.ordered_at, so.total_amount
      from public.supplier_orders so
     where so.tenant_id = p_tenant_id and so.origin <> 'erp' and so.closed_at is null
       and so.ordered_at > now() - interval '180 days'
       and not exists (
         select 1 from public.supplier_order_events ev
          where ev.order_id = so.id and ev.kind = 'received'
            and ev.occurred_at < now() - interval '21 days')
  ), bills as (
    select ev.order_id, regexp_replace(ev.details->>'folio', '[^0-9]', '', 'g') as folio,
           (ev.details->>'total')::numeric as total
      from public.supplier_order_events ev
      join orders o on o.id = ev.order_id
     where ev.kind = 'invoiced'
  ), purchases as (
    select pi.id, pi.supplier_id, pi.created_at, pi.total,
           regexp_replace(coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number, ''),
                          '[^0-9]', '', 'g') as folio
      from public.purchase_invoices pi
     where pi.tenant_id = p_tenant_id
       and pi.status not in ('draft', 'cancelled')
       and pi.created_at > now() - interval '180 days'
       and pi.supplier_id in (select o.supplier_id from orders o)
       and not exists (
         select 1 from public.supplier_order_events ev
          where ev.tenant_id = p_tenant_id and ev.source_type = 'purchase_invoice'
            and ev.source_id = pi.id::text and ev.kind = 'registered')
  ), shares as (
    select o.id as order_id, p.id as purchase_id,
           avg(case when exists (
             select 1 from public.supplier_order_lines l
              where l.order_id = o.id
                and (l.supplier_code = pil.product_sku_snapshot or l.product_id = pil.product_id)) then 1 else 0 end) as share
      from orders o
      join purchases p on p.supplier_id = o.supplier_id
      join public.purchase_invoice_lines pil
        on pil.tenant_id = p_tenant_id and pil.purchase_invoice_id = p.id and pil.product_id is not null
     group by o.id, p.id
  ), pairs as (
    select o.id as order_id, o.supplier_id, o.ordered_at, p.id as purchase_id, p.created_at, p.folio, p.total,
           exists (select 1 from bills b where b.order_id = o.id and b.folio <> '' and b.folio = p.folio) as by_folio,
           (coalesce(abs(p.total - o.total_amount) <= 5, false)
            or exists (select 1 from bills b where b.order_id = o.id and abs(b.total - p.total) <= 5)) as by_total,
           coalesce(s.share, 0) as share
      from orders o
      join purchases p on p.supplier_id = o.supplier_id and p.created_at < o.ordered_at + interval '90 days'
      left join shares s on s.order_id = o.id and s.purchase_id = p.id
  ), chosen as (
    select distinct on (purchase_id) *
      from pairs
     where by_folio
        or (created_at >= ordered_at - interval '1 day' and (by_total or share >= 0.5))
     order by purchase_id, by_folio desc, by_total desc, share desc, ordered_at desc
  )
  insert into public.supplier_order_events (
    tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
  select p_tenant_id, c.supplier_id, c.order_id, 'registered', c.created_at, 'purchase_invoice',
         c.purchase_id::text,
         jsonb_strip_nulls(jsonb_build_object('folio', nullif(c.folio, ''), 'total', c.total))
    from chosen c
  on conflict (tenant_id, source_type, source_id, kind) do nothing;
  get diagnostics v_registered = row_count;

  -- La misma compra mandada desde el ERP y confirmada por el correo del
  -- proveedor es un solo pedido: queda el del proveedor, con sus señales.
  update public.supplier_order_events ev
     set order_id = reg.order_id
    from public.supplier_orders own
    join public.supplier_order_events reg
      on reg.tenant_id = own.tenant_id and reg.source_type = 'purchase_invoice'
     and reg.source_id = own.purchase_invoice_id::text and reg.kind = 'registered'
   where own.tenant_id = p_tenant_id and own.origin = 'erp' and ev.order_id = own.id;
  delete from public.supplier_orders own
   where own.tenant_id = p_tenant_id and own.origin = 'erp'
     and exists (
       select 1 from public.supplier_order_events reg
        where reg.tenant_id = p_tenant_id and reg.source_type = 'purchase_invoice'
          and reg.source_id = own.purchase_invoice_id::text and reg.kind = 'registered');

  -- 4.5 La mercadería contada en el local.
  delete from public.supplier_order_events ev
   where ev.tenant_id = p_tenant_id
     and ev.source_type = 'purchase_receipt'
     and not exists (
       select 1 from public.purchase_receipts r
        where r.id::text = ev.source_id and r.tenant_id = p_tenant_id and r.status = 'posted');
  insert into public.supplier_order_events (
    tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
  select p_tenant_id, bought.supplier_id, bought.order_id, 'received', r.created_at, 'purchase_receipt',
         r.id::text, jsonb_build_object('receipt', r.receipt_number, 'received_at', r.received_at)
    from (
      select reg.supplier_id, reg.order_id, reg.source_id as purchase_id
        from public.supplier_order_events reg
       where reg.tenant_id = p_tenant_id and reg.source_type = 'purchase_invoice'
         and reg.kind = 'registered' and reg.order_id is not null
      union all
      select own.supplier_id, own.id, own.purchase_invoice_id::text
        from public.supplier_orders own
       where own.tenant_id = p_tenant_id and own.origin = 'erp') bought
    join public.purchase_receipts r
      on r.purchase_invoice_id::text = bought.purchase_id and r.tenant_id = p_tenant_id and r.status = 'posted'
  on conflict (tenant_id, source_type, source_id, kind) do nothing;
  get diagnostics v_received = row_count;

  -- 4.6 El producto de cada línea: por el código de la ficha o el que le da ese
  -- proveedor; si no hay código, o lo comparten dos fichas, por el mismo nombre
  -- completo. Sólo entre lo que ya se le compra a ese proveedor, porque dos
  -- proveedores usan el mismo número para cosas distintas, y sólo si es una.
  with pending as (
    select l.id, so.supplier_id, l.supplier_code,
           btrim(regexp_replace(public.mail_fold_internal(l.description), '\s+', ' ', 'g')) as name
      from public.supplier_order_lines l
      join public.supplier_orders so on so.id = l.order_id
     where so.tenant_id = p_tenant_id and l.product_id is null
  ), bought as (
    select p.id as product_id, p.supplier_id
      from public.products p
     where p.tenant_id = p_tenant_id and p.supplier_id in (select pending.supplier_id from pending)
    union
    select pil.product_id, pi.supplier_id
      from public.purchase_invoices pi
      join public.purchase_invoice_lines pil
        on pil.tenant_id = p_tenant_id and pil.purchase_invoice_id = pi.id and pil.product_id is not null
     where pi.tenant_id = p_tenant_id and pi.supplier_id in (select pending.supplier_id from pending)
  ), sheets as (
    select bought.supplier_id, coalesce(p.merged_into_product_id, p.id) as product_id, p.sku,
           case when p.supplier_id = bought.supplier_id then nullif(btrim(p.supplier_code), '') end as supplier_code,
           btrim(regexp_replace(public.mail_fold_internal(p.name), '\s+', ' ', 'g')) as name
      from bought
      join public.products p on p.id = bought.product_id and p.tenant_id = p_tenant_id
  ), matches as (
    select pending.id as line_id, sheets.product_id, 1 as step
      from pending
      join sheets on sheets.supplier_id = pending.supplier_id
       and pending.supplier_code in (sheets.sku, sheets.supplier_code)
    union
    select pending.id, sheets.product_id, 2
      from pending
      join sheets on sheets.supplier_id = pending.supplier_id and sheets.name = pending.name
     where length(pending.name) >= 10
  ), single as (
    select line_id, step, min(product_id::text)::uuid as product_id
      from matches
     group by line_id, step
    having count(distinct product_id) = 1
  ), chosen as (
    select distinct on (line_id) line_id, product_id from single order by line_id, step
  )
  update public.supplier_order_lines l
     set product_id = chosen.product_id
    from chosen
   where l.id = chosen.line_id;
  get diagnostics v_matched = row_count;

  -- Lo que una persona decidió al registrar la compra: la línea de la factura
  -- con la misma cantidad y el mismo precio, si es una sola por los dos lados.
  with pairs as (
    select l.id as line_id, pil.product_id,
           count(*) over (partition by l.id) as for_line,
           count(*) over (partition by pil.id) as for_purchase
      from public.supplier_order_lines l
      join public.supplier_order_events reg
        on reg.order_id = l.order_id and reg.kind = 'registered' and reg.source_type = 'purchase_invoice'
      join public.purchase_invoice_lines pil
        on pil.tenant_id = p_tenant_id and pil.purchase_invoice_id = reg.source_id::uuid
       and pil.product_id is not null and pil.quantity = l.quantity
       and abs(pil.unit_cost - l.unit_net) <= 1
     where l.tenant_id = p_tenant_id and l.product_id is null
       and not exists (
         select 1 from public.supplier_order_lines other
          where other.order_id = l.order_id and other.product_id = pil.product_id)
  )
  update public.supplier_order_lines l
     set product_id = pairs.product_id
    from pairs
   where l.id = pairs.line_id and pairs.for_line = 1 and pairs.for_purchase = 1;
  get diagnostics v_rows = row_count;
  v_matched := v_matched + v_rows;

  -- Lo que ya se aprendió de ese proveedor: el mismo código o, si no escribe
  -- códigos, el mismo nombre.
  with known as (
    select distinct on (l.id) l.id as line_id, prev.product_id
      from public.supplier_order_lines l
      join public.supplier_orders so on so.id = l.order_id
      join public.supplier_orders po on po.tenant_id = so.tenant_id and po.supplier_id = so.supplier_id
      join public.supplier_order_lines prev on prev.order_id = po.id and prev.product_id is not null
       and case when l.supplier_code is not null then prev.supplier_code = l.supplier_code
                else prev.supplier_code is null
                     and public.mail_fold_internal(prev.description) = public.mail_fold_internal(l.description) end
     where so.tenant_id = p_tenant_id and l.product_id is null
     order by l.id, po.ordered_at desc
  )
  update public.supplier_order_lines l
     set product_id = known.product_id
    from known
   where l.id = known.line_id;
  get diagnostics v_rows = row_count;
  v_matched := v_matched + v_rows;

  -- Una ficha que se unió a otra.
  update public.supplier_order_lines l
     set product_id = p.merged_into_product_id
    from public.products p
   where l.tenant_id = p_tenant_id and p.id = l.product_id and p.tenant_id = p_tenant_id
     and p.merged_into_product_id is not null;

  return jsonb_build_object(
    'orders', v_orders, 'events', v_events, 'attached', v_attached, 'products', v_matched,
    'registered', v_registered, 'received', v_received, 'failed', v_failed);
end;
$function$;

-- La agenda: cada taller con correo conectado.
create or replace function public.supplier_orders_settle_all_v1()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid;
  v_done integer := 0;
begin
  for v_tenant in
    select distinct b.tenant_id from public.mail_mailboxes b where b.is_active
  loop
    perform public.supplier_orders_settle_internal(v_tenant);
    v_done := v_done + 1;
  end loop;
  return v_done;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 5. El portal del proveedor que no manda correo
-- ---------------------------------------------------------------------------

-- La app entra al portal con la cuenta del taller y manda los pedidos que ve.
-- Un carrito a medio armar no es un pedido.
create or replace function public.record_supplier_portal_orders_v1(p_supplier_id uuid, p_orders jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid;
  v_item jsonb;
  v_status text;
  v_order uuid;
  v_ref text;
  v_at timestamptz;
  v_sum numeric;
  v_state text;
  v_saved integer := 0;
  v_ignored integer := 0;
begin
  v_tenant := public.user_tenant_id();
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.suppliers s where s.id = p_supplier_id and s.tenant_id = v_tenant) then
    raise exception 'supplier_not_found' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_orders) is distinct from 'array' or jsonb_array_length(p_orders) > 60 then
    raise exception 'supplier_orders_bad_payload' using errcode = '22023';
  end if;

  for v_item in select value from jsonb_array_elements(p_orders) loop
    v_ref := nullif(btrim(v_item->>'ref'), '');
    v_at := (v_item->>'ordered_at')::timestamptz;
    v_status := public.mail_fold_internal(v_item->>'status');
    if v_ref is null or v_at is null or v_status ~ '(confeccion|borrador|carro|carrito)' then
      v_ignored := v_ignored + 1;
      continue;
    end if;
    if v_status ~ '(rechaz|anulad|cancel)' then
      update public.supplier_orders
         set closed_at = clock_timestamp(), closed_reason = 'cancelled', updated_at = clock_timestamp()
       where tenant_id = v_tenant and supplier_id = p_supplier_id and origin <> 'erp'
         and order_ref = v_ref and closed_at is null;
      v_ignored := v_ignored + 1;
      continue;
    end if;

    select sum((l->>'total')::numeric) into v_sum
      from jsonb_array_elements(coalesce(v_item->'lines', '[]'::jsonb)) l;
    v_state := case
      when v_sum is null then 'none'
      when exists (
        select 1 from (values ((v_item->>'subtotal')::numeric), ((v_item->>'net')::numeric),
                              ((v_item->>'total')::numeric)) d(amount)
         where d.amount > 0
           and abs(d.amount - v_sum) <= jsonb_array_length(v_item->'lines') + 1) then 'ok'
      else 'mismatch' end;
    v_order := public.supplier_order_save_internal(
      v_tenant, p_supplier_id, 'portal', v_at,
      jsonb_build_object('ref', v_ref, 'net', v_item->'net', 'tax', v_item->'tax',
        'total', v_item->'total', 'lines', coalesce(v_item->'lines', '[]'::jsonb), 'lines_state', v_state));
    insert into public.supplier_order_events (
      tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
    values (v_tenant, p_supplier_id, v_order, 'ordered', v_at, 'portal',
            p_supplier_id::text || ':' || v_ref, jsonb_build_object('status', v_item->>'status'))
    on conflict (tenant_id, source_type, source_id, kind) do update
      set details = excluded.details;
    -- El portal dice en qué va, no desde cuándo: en un pedido viejo, hoy no es
    -- la hora en que quedó listo.
    if v_status ~ '(despach|factur|prepar|lista)' and v_at > now() - interval '20 days' then
      insert into public.supplier_order_events (
        tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
      values (v_tenant, p_supplier_id, v_order, 'ready', greatest(v_at, now()), 'portal',
              p_supplier_id::text || ':' || v_ref, jsonb_build_object('status', v_item->>'status'))
      on conflict (tenant_id, source_type, source_id, kind) do nothing;
    end if;
    v_saved := v_saved + 1;
  end loop;

  perform public.supplier_orders_settle_internal(v_tenant);
  return jsonb_build_object('saved', v_saved, 'ignored', v_ignored);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. Lo que viene en camino
-- ---------------------------------------------------------------------------

-- Un pedido como se muestra: en qué va, cuándo llegó cada señal, qué trae y
-- qué le falta. `arrived` es la caja que ya está en el local y nadie ingresó.
create or replace function public.supplier_order_json_internal(p_order public.supplier_orders)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with ev as (
    select e.* from public.supplier_order_events e where e.order_id = (p_order).id
  ), moments as (
    select min(occurred_at) filter (where kind = 'ready') as ready_at,
           min(occurred_at) filter (where kind = 'invoiced') as invoiced_at,
           min(occurred_at) filter (where kind = 'shipped') as shipped_at,
           min(occurred_at) filter (where kind = 'out_for_delivery') as out_at,
           min(occurred_at) filter (where kind = 'delivered') as delivered_at,
           min(occurred_at) filter (where kind = 'registered') as registered_at,
           min(occurred_at) filter (where kind = 'received') as received_at
      from ev
  ), freight as (
    select jsonb_strip_nulls(jsonb_build_object(
             'carrier', max(details->>'carrier'),
             'freight_order', max(details->>'freight_order'),
             'due', max((details->>'due')::numeric),
             'packages', max((details->>'packages')::integer),
             'received_by', max(details->>'received_by'))) as data,
           count(*) as n
      from ev where details ? 'freight_order'
  ), lines as (
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'code', l.supplier_code, 'description', l.description, 'quantity', l.quantity,
             'unit_net', l.unit_net, 'line_net', l.line_net,
             'product_id', l.product_id, 'product_name', p.name, 'sku', p.sku)) order by l.line_no) as data
      from public.supplier_order_lines l
      left join public.products p on p.id = l.product_id and p.tenant_id = l.tenant_id
     where l.order_id = (p_order).id
  ), erp_lines as (
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'code', pil.product_sku_snapshot, 'description', pil.description, 'quantity', pil.quantity,
             'unit_net', pil.unit_cost, 'line_net', pil.net_amount,
             'product_id', pil.product_id, 'product_name', p.name, 'sku', p.sku)) order by pil.line_number) as data
      from public.purchase_invoice_lines pil
      left join public.products p on p.id = pil.product_id and p.tenant_id = pil.tenant_id
     where (p_order).origin = 'erp' and pil.purchase_invoice_id = (p_order).purchase_invoice_id
       and pil.tenant_id = (p_order).tenant_id and coalesce(pil.quantity, 0) > 0
  ), purchases as (
    select jsonb_agg(jsonb_build_object(
             'id', pi.id, 'number', coalesce(nullif(pi.supplier_invoice_number, ''), pi.invoice_number),
             'status', pi.status, 'total', pi.total) order by pi.created_at) as data
      from public.purchase_invoices pi
     where pi.tenant_id = (p_order).tenant_id
       and (pi.id = (p_order).purchase_invoice_id
            or pi.id in (select ev.source_id::uuid from ev where ev.source_type = 'purchase_invoice'))
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_order).id,
    'supplier_id', (p_order).supplier_id,
    'supplier_name', (select s.name from public.suppliers s
                       where s.id = (p_order).supplier_id and s.tenant_id = (p_order).tenant_id),
    'ref', (p_order).order_ref,
    'origin', (p_order).origin,
    'ordered_at', (p_order).ordered_at,
    'state', case
      when (p_order).closed_at is not null then 'closed'
      when m.received_at is not null then 'received'
      when m.delivered_at is not null then 'arrived'
      when m.shipped_at is not null or m.out_at is not null then 'shipping'
      when m.invoiced_at is not null then 'invoiced'
      when m.ready_at is not null then 'ready'
      else 'ordered' end,
    'ready_at', m.ready_at, 'invoiced_at', m.invoiced_at,
    'shipped_at', coalesce(m.shipped_at, m.out_at), 'delivered_at', m.delivered_at,
    'registered_at', case when (p_order).origin = 'erp' then (p_order).ordered_at else m.registered_at end,
    'received_at', m.received_at,
    -- Un mes sin ninguna señal: o no se pagó, o ya no viene.
    'stale', case when m.invoiced_at is null and m.shipped_at is null and m.out_at is null
                   and m.delivered_at is null and m.registered_at is null and (p_order).origin <> 'erp'
                   and (p_order).ordered_at < now() - interval '30 days' then true end,
    'net', (p_order).net_amount, 'total', (p_order).total_amount,
    'lines_state', case when (p_order).origin = 'erp' then 'ok' else (p_order).lines_state end,
    'lines', coalesce(lines.data, erp_lines.data, '[]'::jsonb),
    'freight', case when freight.n > 0 then freight.data end,
    'purchases', purchases.data,
    'closed_reason', (p_order).closed_reason,
    'closed_note', (p_order).closed_note))
    from moments m, freight, lines, erp_lines, purchases
$function$;

create or replace function public.supplier_orders_in_transit_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  return public.supplier_orders_in_transit_internal(v_tenant);
end;
$function$;

create or replace function public.supplier_orders_in_transit_internal(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select jsonb_build_object(
    'orders', coalesce((
      select jsonb_agg(public.supplier_order_json_internal(so) order by so.ordered_at desc)
        from public.supplier_orders so
       where so.tenant_id = p_tenant_id and so.closed_at is null
         and not exists (
           select 1 from public.supplier_order_events e
            where e.order_id = so.id and e.kind = 'received')), '[]'::jsonb),
    -- Bultos de un proveedor cuyo pedido todavía no se conoce.
    'loose_shipments', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'supplier_id', s.supplier_id,
               'supplier_name', coalesce((select x.name from public.suppliers x
                                           where x.id = s.supplier_id and x.tenant_id = p_tenant_id), s.sender),
               'carrier', s.carrier, 'freight_order', s.freight_order, 'due', s.due,
               'shipped_at', s.shipped_at, 'delivered_at', s.delivered_at)) order by s.shipped_at desc)
        from (
          select (array_agg(e.supplier_id) filter (where e.supplier_id is not null))[1] as supplier_id,
                 max(e.details->>'sender') as sender, max(e.details->>'carrier') as carrier,
                 e.details->>'freight_order' as freight_order, max((e.details->>'due')::numeric) as due,
                 min(e.occurred_at) as shipped_at,
                 min(e.occurred_at) filter (where e.kind = 'delivered') as delivered_at
            from public.supplier_order_events e
           where e.tenant_id = p_tenant_id and e.order_id is null and e.details ? 'freight_order'
             and e.occurred_at > now() - interval '30 days'
           group by e.details->>'freight_order'
          -- El que ya se entregó hace días dejó de ser una noticia.
          having coalesce(min(e.occurred_at) filter (where e.kind = 'delivered'), now())
                 > now() - interval '3 days') s), '[]'::jsonb))
$function$;

-- Sacar de la lista un pedido que no viene, o devolverlo.
create or replace function public.supplier_order_close_v1(p_order_id uuid, p_reason text, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_order public.supplier_orders%rowtype;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  if p_reason is not null and p_reason not in ('cancelled', 'not_coming', 'mistake') then
    raise exception 'supplier_orders_bad_reason' using errcode = '22023';
  end if;
  update public.supplier_orders so
     set closed_at = case when p_reason is null then null else clock_timestamp() end,
         closed_reason = p_reason,
         closed_note = case when p_reason is null then null else left(nullif(btrim(p_note), ''), 300) end,
         closed_by = case when p_reason is null then null else auth.uid() end,
         updated_at = clock_timestamp()
   where so.id = p_order_id and so.tenant_id = v_tenant
  returning so.* into v_order;
  if v_order.id is null then
    raise exception 'supplier_order_not_found' using errcode = 'P0002';
  end if;
  return public.supplier_order_json_internal(v_order);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 7. Permisos y agenda
-- ---------------------------------------------------------------------------

revoke all on function public.supplier_order_clean_text_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_lines_read_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_mail_read_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_freight_read_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_supplier_by_name_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_save_internal(uuid, uuid, text, timestamptz, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_pick_internal(uuid, uuid, timestamptz, text[], text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_orders_settle_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.supplier_orders_settle_all_v1() from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_json_internal(public.supplier_orders) from public, anon, authenticated, service_role;
revoke all on function public.supplier_orders_in_transit_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.record_supplier_portal_orders_v1(uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.supplier_orders_in_transit_v1() from public, anon, authenticated, service_role;
revoke all on function public.supplier_order_close_v1(uuid, text, text) from public, anon, authenticated, service_role;

grant execute on function public.supplier_orders_in_transit_internal(uuid) to service_role;
grant execute on function public.record_supplier_portal_orders_v1(uuid, jsonb) to authenticated;
grant execute on function public.supplier_orders_in_transit_v1() to authenticated;
grant execute on function public.supplier_order_close_v1(uuid, text, text) to authenticated;

do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('vinabike_supplier_orders', '4-59/10 * * * *',
      'select public.supplier_orders_settle_all_v1();');
  end if;
end;
$$;

commit;
