-- El buscador rápido le pregunta al servidor (2026-12-18).
--
-- Por qué: el índice vivía en el cliente. Al entrar al ERP y cada 10 minutos
-- bajaba ~7.000 filas de 12 fuentes, sin gastos, pagos ni banco, sin permisos
-- por rol, y lo recién creado no aparecía hasta la carga siguiente. Además, la
-- API corta cada lectura en 2.000 filas: los productos (1.889, +187 al mes)
-- iban a pasarlas en unas tres semanas y el índice habría empezado a perderlos
-- sin avisar. Medido en producción el 2026-12-18.
--
-- Qué hace: `global_search_v1` contesta los registros de una consulta, ya
-- filtrados por taller y por lo que esa persona puede ver, con la misma forma
-- de fila que leen los constructores del cliente
-- (`lib/shared/services/global_search/global_search_index.dart`), que siguen
-- siendo los dueños del orden fino. Los destinos del menú siguen en el
-- cliente: son código y contestan al instante.
--
-- Cómo entiende la consulta (todo sin IA; `global_search_parse_v1`):
--   * palabras vacías («de», «la», «el»…) no son requisito;
--   * con dos palabras o más, una palabra de clase («gastos», «facturas»,
--     «compra», «pegas», «banco») se cumple con la clase de la fila o con su
--     texto: «gastos paula» trae los gastos de Paula y «bicicletas
--     norte» sigue encontrando al proveedor que se llama así. Sola, es texto:
--     «bicicletas» busca la categoría y los productos;
--   * con dos palabras o más, un mes («diciembre») o un año («2025») se cumple
--     con la fecha del documento o con su texto;
--   * un número de cuatro cifras o más, o un monto («$123.450»), se cumple con
--     el monto exacto o con el texto;
--   * «debo», «por pagar» piden saldo por pagar; «me deben», «por cobrar»,
--     saldo por cobrar; «pendiente», «impaga», «deuda», los dos;
--   * «sin stock», «agotado» y «con stock» filtran productos.
--
-- Seguridad: SECURITY DEFINER con los permisos escritos en la función, y cada
-- lectura filtra `tenant_id`. Se probó primero como SECURITY INVOKER y la RLS
-- costaba 600 a 850 ms por consulta (ensayo en producción, 2026-12-18): las
-- políticas llaman `is_active_tenant_member(tenant_id)` y
-- `messaging_can_access_conversation(id)` fila por fila, también en las filas
-- que el texto ya descarta (177 ms sólo los 192 archivos). Acá se aplica lo
-- mismo, una vez o sólo sobre lo que calzó:
--   * miembro activo del taller, al entrar;
--   * gastos, pagos, banco y las cifras de plata de un proveedor, con
--     `can_manage_tenant_accounting` (la RLS de `expenses` deja leer a
--     cualquier miembro y el dueño pidió que quien no ve finanzas no vea
--     gastos);
--   * el equipo, con RR.HH. o remuneraciones, o la propia ficha (la política
--     `employees_read_authorized`);
--   * una conversación, con `messaging_can_access_conversation`, y un archivo,
--     con `messaging_can_read_conversation_messages` (sus políticas).

-- 1. El plegado: el mismo de `normalizeBikeFinderSearch` en el cliente.
--
-- Las funciones chicas de abajo van **sin `set search_path`** y con cada
-- nombre calificado: una función SQL con un `SET` no se puede incorporar a la
-- consulta que la llama, y cada llamada guarda y repone la configuración. Con
-- el `SET`, plegar el texto de 1.889 productos para una consulta de dos letras
-- costaba ~100 ms (ensayo en producción, 2026-12-18).
create or replace function public.global_search_fold(p_text text)
returns text
language sql
immutable
parallel safe
as $$
  select pg_catalog.lower(pg_catalog.translate(coalesce(p_text, ''),
    'ÁÉÍÓÚÜÑáéíóúüñ', 'AEIOUUNaeiouun'))
$$;

-- 2. El texto buscable de las tablas grandes, inmutable para poder indexarlo.
-- Un RUT y un teléfono entran también compactos: «11111111-1» y «111111111»,
-- «+56 9 8765 4321» y «56987654321» encuentran a la misma persona.
create or replace function public.global_search_customer_doc(
  p_name text, p_rut text, p_phone text, p_city text
)
returns text
language sql
immutable
parallel safe
as $$
  select public.global_search_fold(
    coalesce(p_name, '') || ' ' || coalesce(p_rut, '') || ' '
    || pg_catalog.regexp_replace(coalesce(p_rut, ''), '[^0-9kK]', '', 'g') || ' '
    || coalesce(p_phone, '') || ' '
    || pg_catalog.regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g') || ' '
    || coalesce(p_city, '')
  )
$$;

create or replace function public.global_search_product_doc(
  p_name text, p_sku text, p_barcode text, p_brand text, p_model text,
  p_category text
)
returns text
language sql
immutable
parallel safe
as $$
  select public.global_search_fold(
    coalesce(p_name, '') || ' ' || coalesce(p_sku, '') || ' '
    || coalesce(p_barcode, '') || ' ' || coalesce(p_brand, '') || ' '
    || coalesce(p_model, '') || ' ' || coalesce(p_category, '')
  )
$$;

create or replace function public.global_search_sale_doc(
  p_number text, p_customer text, p_rut text, p_job text
)
returns text
language sql
immutable
parallel safe
as $$
  select public.global_search_fold(
    coalesce(p_number, '') || ' '
    || pg_catalog.regexp_replace(coalesce(p_number, ''), '[^0-9A-Za-z]', '', 'g') || ' '
    || coalesce(p_customer, '') || ' ' || coalesce(p_rut, '') || ' '
    || pg_catalog.regexp_replace(coalesce(p_rut, ''), '[^0-9kK]', '', 'g') || ' '
    || coalesce(p_job, '')
  )
$$;

create or replace function public.global_search_bank_doc(
  p_description text, p_counterparty text, p_document text
)
returns text
language sql
immutable
parallel safe
as $$
  select public.global_search_fold(
    coalesce(p_description, '') || ' ' || coalesce(p_counterparty, '') || ' '
    || coalesce(p_document, '')
  )
$$;

-- Los gastos (342) y las demás tablas chicas se recorren enteras: un índice no
-- paga ahí, y el texto del gasto necesita el nombre de su categoría, que vive
-- en otra tabla.
create index if not exists customers_global_search_trgm
  on public.customers
  using gin (public.global_search_customer_doc(name, rut, phone, city) gin_trgm_ops);

create index if not exists products_global_search_trgm
  on public.products
  using gin (
    public.global_search_product_doc(name, sku, barcode, brand, model, category_name)
    gin_trgm_ops
  );

create index if not exists sales_invoices_global_search_trgm
  on public.sales_invoices
  using gin (
    public.global_search_sale_doc(invoice_number, customer_name, customer_rut, job_number)
    gin_trgm_ops
  );

create index if not exists bank_statement_rows_global_search_trgm
  on public.bank_statement_rows
  using gin (
    public.global_search_bank_doc(description, counterparty_observed, document_number)
    gin_trgm_ops
  );

-- 3. Cómo se lee lo escrito. Una sola función, para que el servidor, las
-- pruebas y el cliente (`GlobalSearchQuery`) digan lo mismo.
create or replace function public.global_search_parse_v1(p_query text)
returns jsonb
language plpgsql
immutable
parallel safe
set search_path = pg_catalog, public
as $$
declare
  v_folded text := btrim(regexp_replace(public.global_search_fold(p_query), '\s+', ' ', 'g'));
  v_words text[];
  v_word text;
  v_prev text := null;
  v_raw text[] := array[]::text[];
  v_tokens jsonb := '[]'::jsonb;
  v_kinds text[] := array[]::text[];
  v_kind text;
  v_month integer;
  v_amount bigint := null;
  v_payable boolean := false;
  v_receivable boolean := false;
  v_stock text := null;
  v_many boolean;
  v_months constant text[] := array[
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
    'septiembre', 'octubre', 'noviembre', 'diciembre'
  ];
  v_short constant text[] := array[
    'ene', 'feb', null, 'abr', null, 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'
  ];
  v_stop constant text[] := array[
    'de', 'del', 'la', 'las', 'el', 'los', 'lo', 'a', 'al', 'en', 'y', 'o',
    'para', 'por', 'con', 'sin', 'un', 'una', 'unos', 'unas', 'que', 'mi',
    'mis', 'su', 'sus', 'le', 'les', 'me', 'se', 'nos', 'todo', 'todos',
    'todas', 'ver'
  ];
begin
  if v_folded = '' then
    return jsonb_build_object('folded', '', 'compact', '', 'tokens', '[]'::jsonb,
      'kinds', '[]'::jsonb, 'amount', null, 'payable', false, 'receivable', false,
      'stock', null);
  end if;

  -- Un monto con forma de monto: «$123.450», «123.450», «$123450».
  if v_folded ~ '^\$?\s*[0-9]{1,3}(\.[0-9]{3})+$' or v_folded ~ '^\$\s*[0-9]+$' then
    v_amount := regexp_replace(v_folded, '[^0-9]', '', 'g')::bigint;
  end if;

  v_words := regexp_split_to_array(
    regexp_replace(v_folded, '([0-9])\.([0-9]{3})', '\1\2', 'g'),
    '[^a-z0-9]+'
  );

  foreach v_word in array v_words loop
    if v_word is null or v_word = '' then
      continue;
    end if;

    -- Frases que son un estado, no palabras: «por pagar», «sin pagar»,
    -- «por cobrar», «sin stock», «con stock».
    if v_word = 'pagar' and v_prev in ('sin', 'por') then
      v_payable := true;
      if v_prev = 'sin' then v_receivable := true; end if;
      v_prev := v_word;
      continue;
    end if;
    if v_word = 'cobrar' and v_prev in ('sin', 'por') then
      v_receivable := true;
      v_prev := v_word;
      continue;
    end if;
    if v_word = 'stock' and v_prev in ('sin', 'con') then
      v_stock := case v_prev when 'sin' then 'out' else 'in' end;
      v_prev := v_word;
      continue;
    end if;
    v_prev := v_word;

    if v_word = any(v_stop) then
      continue;
    end if;

    if v_word in ('debo', 'debemos', 'adeudo') then
      v_payable := true;
      continue;
    end if;
    if v_word in ('deben', 'debe', 'fiado', 'fiados', 'fiada', 'fiadas') then
      v_receivable := true;
      continue;
    end if;
    if v_word in ('pendiente', 'pendientes', 'impaga', 'impagas', 'impago',
                  'impagos', 'deuda', 'deudas', 'saldo', 'saldos') then
      v_payable := true;
      v_receivable := true;
      continue;
    end if;
    if v_word in ('agotado', 'agotados', 'agotada', 'agotadas') then
      v_stock := 'out';
      continue;
    end if;

    v_raw := v_raw || v_word;
  end loop;

  -- Una sola palabra es texto: «gastos» lleva a Gastos y también encuentra lo
  -- que dice «gastos»; «diciembre» busca lo que dice diciembre. Las clases,
  -- los meses y los años sólo filtran cuando acompañan a otra palabra o a un
  -- estado («facturas por cobrar»).
  v_many := cardinality(v_raw) >= 2 or v_payable or v_receivable or v_stock is not null;

  foreach v_word in array v_raw loop
    if v_many then
      v_month := array_position(v_months, v_word);
      if v_month is null then
        v_month := array_position(v_short, v_word);
      end if;
      if v_month is not null then
        v_tokens := v_tokens || jsonb_build_object('t', v_word, 'month', v_month);
        continue;
      end if;

      if v_word ~ '^20[0-9]{2}$' then
        v_tokens := v_tokens || jsonb_build_object('t', v_word, 'year', v_word::integer);
        continue;
      end if;

      v_kind := case
        when v_word in ('gasto', 'gastos') then 'expense'
        when v_word in ('pago', 'pagos', 'pague', 'pagado', 'pagados', 'pagada',
                        'pagadas', 'cobro', 'cobros') then 'payment'
        when v_word in ('compra', 'compras') then 'purchase'
        when v_word in ('venta', 'ventas', 'boleta', 'boletas') then 'sales_invoice'
        when v_word in ('factura', 'facturas') then 'invoice'
        when v_word in ('cliente', 'clientes') then 'customer'
        when v_word in ('proveedor', 'proveedores', 'proveedora', 'proveedoras') then 'supplier'
        when v_word in ('trabajo', 'trabajos', 'pega', 'pegas', 'ot') then 'job'
        when v_word in ('bici', 'bicis', 'bicicleta', 'bicicletas') then 'bike'
        when v_word in ('producto', 'productos', 'stock') then 'product'
        when v_word in ('marca', 'marcas') then 'brand'
        when v_word in ('categoria', 'categorias') then 'category'
        when v_word in ('banco', 'cartola', 'cartolas', 'transferencia',
                        'transferencias', 'traspaso', 'traspasos', 'deposito',
                        'depositos', 'movimiento', 'movimientos') then 'bank'
        when v_word in ('chat', 'chats', 'conversacion', 'conversaciones',
                        'whatsapp', 'mensaje', 'mensajes') then 'conversation'
        when v_word in ('archivo', 'archivos', 'adjunto', 'adjuntos', 'pdf') then 'attachment'
        when v_word in ('trabajador', 'trabajadores', 'empleado', 'empleados') then 'employee'
        else null
      end;
      if v_kind is not null then
        v_kinds := v_kinds || v_kind;
        v_tokens := v_tokens || jsonb_build_object('t', v_word, 'kind', v_kind);
        continue;
      end if;
    end if;

    if v_word ~ '^[0-9]{4,}$' then
      v_tokens := v_tokens || jsonb_build_object('t', v_word, 'amount', v_word::bigint);
      continue;
    end if;

    v_tokens := v_tokens || jsonb_build_object('t', v_word);
  end loop;

  return jsonb_build_object(
    'folded', v_folded,
    'compact', regexp_replace(v_folded, '[^0-9a-z]', '', 'g'),
    'tokens', v_tokens,
    'kinds', to_jsonb(v_kinds),
    'amount', v_amount,
    'payable', v_payable,
    'receivable', v_receivable,
    'stock', v_stock
  );
end;
$$;

-- Una fila cumple un término si su texto lo contiene, o si su clase, su fecha
-- o su monto lo cumplen. Es la única regla de calce del servidor.
create or replace function public.global_search_row_matches_v1(
  p_doc text,
  p_kind text,
  p_date date,
  p_amount numeric,
  p_tokens jsonb
)
returns boolean
language sql
immutable
parallel safe
as $$
  select not exists (
    select 1
      from pg_catalog.jsonb_array_elements(coalesce(p_tokens, '[]'::jsonb)) as token(value)
     where not (
       p_doc like '%' || (token.value->>'t') || '%'
       or (token.value ? 'kind' and (
            token.value->>'kind' = p_kind
            or (token.value->>'kind' = 'invoice' and p_kind in ('sales_invoice', 'purchase'))
            or (token.value->>'kind' = 'payment' and p_kind = 'expense')
          ))
       or (token.value ? 'month' and p_date is not null
           and extract(month from p_date)::integer = (token.value->>'month')::integer)
       or (token.value ? 'year' and p_date is not null
           and extract(year from p_date)::integer = (token.value->>'year')::integer)
       or (token.value ? 'amount' and p_amount is not null
           and pg_catalog.round(pg_catalog.abs(p_amount))::bigint = (token.value->>'amount')::bigint)
     )
  )
$$;

-- 4. La búsqueda.
create or replace function public.global_search_v1(
  p_tenant_id uuid,
  p_query text,
  p_limit integer default 8,
  p_kinds text[] default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set plan_cache_mode = force_custom_plan
as $$
declare
  v_parsed jsonb;
  v_tokens jsonb;
  v_kinds text[];
  v_amounts bigint[];
  v_finance boolean;
  v_people boolean;
  v_own_employee uuid;
  v_doc_state boolean;
  v_records boolean;
  v_limit integer := least(greatest(coalesce(p_limit, 8), 1), 60);
  v_folded text;
  v_driver text;
  v_pattern text;
  v_payable boolean;
  v_receivable boolean;
  v_stock text;
  v_has_plain boolean;
  v_has_date boolean;
  v_wants_bank boolean;
  v_wants_payment boolean;
  v_result jsonb := '{}'::jsonb;
  v_part jsonb;
  v_tz constant text := 'America/Santiago';
begin
  if p_tenant_id is null or not public.is_active_tenant_member(p_tenant_id) then
    raise exception 'Active tenant membership required' using errcode = '42501';
  end if;

  v_parsed := public.global_search_parse_v1(p_query);
  v_tokens := coalesce(v_parsed->'tokens', '[]'::jsonb);
  v_folded := v_parsed->>'folded';
  v_kinds := array(select jsonb_array_elements_text(coalesce(v_parsed->'kinds', '[]'::jsonb)));
  v_payable := coalesce((v_parsed->>'payable')::boolean, false);
  v_receivable := coalesce((v_parsed->>'receivable')::boolean, false);
  v_stock := v_parsed->>'stock';
  v_finance := public.can_manage_tenant_accounting(p_tenant_id);
  v_people := public.can_manage_tenant_hr(p_tenant_id)
           or public.can_manage_tenant_payroll(p_tenant_id);
  if p_tenant_id = public.erp_member_tenant_id() then
    v_own_employee := public.current_erp_employee_id();
  end if;
  -- Un estado es obligatorio: «por cobrar» sólo lo cumple un documento con
  -- saldo, y «sin stock» sólo un producto.
  v_doc_state := v_payable or v_receivable;
  v_records := not v_doc_state and v_stock is null;

  v_amounts := array(
    select (token.value->>'amount')::bigint
      from jsonb_array_elements(v_tokens) as token(value)
     where token.value ? 'amount'
  );
  if (v_parsed->>'amount') is not null then
    v_amounts := v_amounts || (v_parsed->>'amount')::bigint;
  end if;

  -- El término que conduce la lectura: el texto más largo que no sea clase,
  -- mes ni año. Sin él, la consulta sólo filtra por clase, fecha o estado
  -- («gastos diciembre», «facturas por cobrar»).
  select token.value->>'t'
    into v_driver
    from jsonb_array_elements(v_tokens) as token(value)
   where not (token.value ? 'kind' or token.value ? 'month' or token.value ? 'year')
   order by length(token.value->>'t') desc, token.value->>'t'
   limit 1;
  v_has_plain := v_driver is not null;
  v_pattern := case when v_driver is null then null else '%' || v_driver || '%' end;
  v_has_date := exists (
    select 1 from jsonb_array_elements(v_tokens) as token(value)
     where token.value ? 'month' or token.value ? 'year'
  );

  -- Una consulta que sólo nombra clases («facturas de compra», «gastos
  -- pagos») la contesta su pantalla, en el cliente: el servidor no adivina
  -- registros.
  if not v_has_plain and not v_has_date and not v_payable and not v_receivable
     and v_stock is null then
    return jsonb_build_object('v', 1, 'query', v_parsed, 'finance', v_finance,
      'kinds', '{}'::jsonb);
  end if;

  v_wants_bank := v_finance and ('bank' = any(v_kinds) or cardinality(v_amounts) > 0);
  v_wants_payment := v_finance and ('payment' = any(v_kinds) or cardinality(v_amounts) > 0);

  -- Clientes ----------------------------------------------------------------
  if (p_kinds is null or 'customer' = any(p_kinds)) and v_has_plain and v_records then
    with matched as (
      select c.id, c.name, c.rut, c.phone, c.city, c.is_active, c.updated_at, c.image_url,
             public.global_search_customer_doc(c.name, c.rut, c.phone, c.city) as doc
        from public.customers c
       where c.tenant_id = p_tenant_id
         and public.global_search_customer_doc(c.name, c.rut, c.phone, c.city) like v_pattern
    ), kept as (
      select m.*,
             row_number() over (
               order by (public.global_search_fold(m.name) = v_folded) desc,
                        (public.global_search_fold(m.name) like v_driver || '%') desc,
                        coalesce(m.is_active, true) desc,
                        m.updated_at desc nulls last, m.id
             ) as rn,
             count(*) over () as total
        from matched m
       where public.global_search_row_matches_v1(m.doc, 'customer', null, null, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'name', k.name, 'rut', k.rut, 'phone', k.phone,
               'city', k.city, 'is_active', k.is_active, 'updated_at', k.updated_at,
               'image_url', k.image_url
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('customer', v_part);
    end if;
  end if;

  -- Productos ---------------------------------------------------------------
  if (p_kinds is null or 'product' = any(p_kinds)) and v_has_plain and not v_doc_state then
    with matched as (
      select p.id, p.name, p.sku, p.barcode, p.brand, p.model, p.category_name,
             p.stock_quantity, p.is_service, p.is_active, p.updated_at, p.image_url,
             p.image_url_optimized, p.parent_set_id,
             public.global_search_product_doc(p.name, p.sku, p.barcode, p.brand, p.model, p.category_name) as doc
        from public.products p
       where p.tenant_id = p_tenant_id
         and p.merged_into_product_id is null
         and public.global_search_product_doc(p.name, p.sku, p.barcode, p.brand, p.model, p.category_name) like v_pattern
         and (v_stock is null
              or (v_stock = 'out' and coalesce(p.is_service, false) = false and coalesce(p.stock_quantity, 0) <= 0)
              or (v_stock = 'in' and coalesce(p.is_service, false) = false and coalesce(p.stock_quantity, 0) > 0))
    ), kept as (
      select m.*,
             row_number() over (
               order by (public.global_search_fold(m.sku) = v_parsed->>'compact'
                         or public.global_search_fold(m.sku) = v_folded) desc,
                        (public.global_search_fold(m.barcode) = v_folded) desc,
                        (public.global_search_fold(m.name) like v_driver || '%') desc,
                        coalesce(m.is_active, true) desc,
                        (m.parent_set_id is null) desc,
                        (coalesce(m.stock_quantity, 0) > 0) desc,
                        m.updated_at desc nulls last, m.id
             ) as rn,
             count(*) over () as total
        from matched m
       where public.global_search_row_matches_v1(m.doc, 'product', null, null, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'name', k.name, 'sku', k.sku, 'barcode', k.barcode,
               'brand', k.brand, 'model', k.model, 'category_name', k.category_name,
               'stock_quantity', k.stock_quantity, 'is_service', k.is_service,
               'is_active', k.is_active, 'updated_at', k.updated_at,
               'image_url', k.image_url, 'image_url_optimized', k.image_url_optimized
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('product', v_part);
    end if;
  end if;

  -- Proveedores (con su plata, sólo para quien ve finanzas) -----------------
  -- Los gastos se le cuentan por su vínculo o, si no lo tienen, por el nombre
  -- exacto de la contraparte: la mayoría de los arriendos llegaron por la
  -- cartola sólo con el nombre (2026-12-18).
  if (p_kinds is null or 'supplier' = any(p_kinds)) and v_has_plain and v_records then
    with matched as (
      select s.id, s.name, s.rut, s.trade_name, s.legal_name, s.aliases, s.is_active,
             s.updated_at, s.image_url, s.website,
             public.global_search_fold(
               coalesce(s.name, '') || ' ' || coalesce(s.trade_name, '') || ' '
               || coalesce(s.legal_name, '') || ' ' || coalesce(s.rut, '') || ' '
               || regexp_replace(coalesce(s.rut, ''), '[^0-9kK]', '', 'g') || ' '
               || coalesce(array_to_string(s.aliases, ' '), '')
             ) as doc
        from public.suppliers s
       where s.tenant_id = p_tenant_id
    ), kept as (
      select m.*,
             row_number() over (
               order by (public.global_search_fold(m.name) = v_folded) desc,
                        coalesce(m.is_active, true) desc,
                        m.updated_at desc nulls last, m.id
             ) as rn,
             count(*) over () as total
        from matched m
       where m.doc like v_pattern
         and public.global_search_row_matches_v1(m.doc, 'supplier', null, null, v_tokens)
    ), shown as (
      select * from kept where rn <= v_limit
    ), spent as materialized (
      -- Cada gasto se lee una vez, con su contraparte ya plegada.
      select e.supplier_id,
             pg_catalog.btrim(pg_catalog.regexp_replace(
               public.global_search_fold(e.supplier_name), '\s+', ' ', 'g')) as counterparty,
             e.total_amount, e.balance, e.payment_status,
             (e.issue_date at time zone v_tz)::date as day
        from public.expenses e
       where v_finance
         and e.tenant_id = p_tenant_id
         and coalesce(e.posting_status, '') <> 'void'
    ), money as (
      select s.id,
             (select jsonb_build_object(
                       'count', count(*),
                       'total', coalesce(sum(sp.total_amount), 0),
                       'pending', coalesce(sum(greatest(coalesce(sp.balance, 0), 0))
                                    filter (where coalesce(sp.payment_status, '') <> 'paid'), 0),
                       'last', max(sp.day))
                from spent sp
               where sp.supplier_id = s.id
                  or (sp.supplier_id is null
                      and sp.counterparty = pg_catalog.btrim(pg_catalog.regexp_replace(
                            public.global_search_fold(s.name), '\s+', ' ', 'g')))
             ) as expenses,
             (select jsonb_build_object(
                       'count', count(*),
                       'total', coalesce(sum(pi.total), 0),
                       'pending', coalesce(sum(greatest(coalesce(pi.balance, 0), 0)), 0),
                       'last', max((pi.date at time zone v_tz)::date))
                from public.purchase_invoices pi
               where pi.tenant_id = p_tenant_id
                 and pi.supplier_id = s.id
                 and pi.status in ('received', 'confirmed', 'paid')
             ) as purchases
        from shown s
       where v_finance
    )
    select jsonb_build_object(
             'total', coalesce(max(s.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', s.id, 'name', s.name, 'rut', s.rut, 'trade_name', s.trade_name,
               'legal_name', s.legal_name, 'aliases', s.aliases, 'is_active', s.is_active,
               'updated_at', s.updated_at, 'image_url', s.image_url, 'website', s.website,
               'expenses', mo.expenses, 'purchases', mo.purchases
             ) order by s.rn), '[]'::jsonb))
      into v_part
      from shown s left join money mo on mo.id = s.id;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('supplier', v_part);
    end if;
  end if;

  -- Gastos (finanzas) -------------------------------------------------------
  if v_finance and v_stock is null and (not v_doc_state or v_payable)
     and (p_kinds is null or 'expense' = any(p_kinds))
     and (v_has_plain or cardinality(v_amounts) > 0 or v_payable
          or 'expense' = any(v_kinds) or 'payment' = any(v_kinds)) then
    with docs as (
      select e.id, e.expense_number, e.notes, e.supplier_name, e.document_number,
             e.issue_date, e.total_amount, e.balance, e.payment_status, e.paid_at,
             e.updated_at, ec.name as category_name,
             public.global_search_fold(
               coalesce(e.expense_number, '') || ' '
               || regexp_replace(coalesce(e.expense_number, ''), '[^0-9A-Za-z]', '', 'g') || ' '
               || coalesce(e.supplier_name, '') || ' ' || coalesce(e.supplier_rut, '') || ' '
               || coalesce(e.document_number, '') || ' ' || coalesce(e.notes, '') || ' '
               || coalesce(e.reference, '') || ' ' || coalesce(ec.name, '')
             ) as doc
        from public.expenses e
        left join public.expense_categories ec
          on ec.id = e.category_id and ec.tenant_id = e.tenant_id
       where e.tenant_id = p_tenant_id
         and coalesce(e.posting_status, '') <> 'void'
         and (not v_payable or coalesce(e.payment_status, '') <> 'paid')
    ), kept as (
      select d.*,
             row_number() over (order by d.issue_date desc nulls last, d.id) as rn,
             count(*) over () as total
        from docs d
       where (v_pattern is null or d.doc like v_pattern
              or round(abs(d.total_amount))::bigint = any(v_amounts))
         and public.global_search_row_matches_v1(
               d.doc, 'expense', (d.issue_date at time zone v_tz)::date,
               d.total_amount, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'expense_number', k.expense_number, 'notes', k.notes,
               'category_name', k.category_name, 'supplier_name', k.supplier_name,
               'document_number', k.document_number, 'issue_date', k.issue_date,
               'total_amount', k.total_amount, 'balance', k.balance,
               'payment_status', k.payment_status, 'paid_at', k.paid_at,
               'updated_at', k.updated_at
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('expense', v_part);
    end if;
  end if;

  -- Facturas de venta -------------------------------------------------------
  -- Si una factura cuenta como venta lo dice una sola regla,
  -- `sales_invoice_is_sale_internal` (deploy_invariants.sql).
  if v_stock is null and (not v_doc_state or v_receivable)
     and (p_kinds is null or 'sales_invoice' = any(p_kinds))
     and (v_has_plain or cardinality(v_amounts) > 0 or v_receivable
          or 'sales_invoice' = any(v_kinds) or 'invoice' = any(v_kinds)) then
    with kept as (
      select si.id, si.invoice_number, si.customer_name, si.customer_rut, si.total,
             si.balance, si.status, si.date, si.updated_at,
             row_number() over (order by si.date desc nulls last, si.id) as rn,
             count(*) over () as total_rows
        from public.sales_invoices si
       where si.tenant_id = p_tenant_id
         and (v_pattern is null
              or public.global_search_sale_doc(si.invoice_number, si.customer_name,
                   si.customer_rut, si.job_number) like v_pattern
              or round(abs(si.total))::bigint = any(v_amounts))
         and (not v_receivable
              or (coalesce(si.balance, 0) > 0
                  and public.sales_invoice_is_sale_internal(si.status, si.voided_at)))
         and public.global_search_row_matches_v1(
               public.global_search_sale_doc(si.invoice_number, si.customer_name,
                 si.customer_rut, si.job_number),
               'sales_invoice', (si.date at time zone v_tz)::date, si.total, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total_rows), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'invoice_number', k.invoice_number,
               'customer_name', k.customer_name, 'customer_rut', k.customer_rut,
               'total', k.total, 'balance', k.balance,
               'status', k.status, 'date', k.date, 'updated_at', k.updated_at
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('sales_invoice', v_part);
    end if;
  end if;

  -- Facturas de compra ------------------------------------------------------
  if v_stock is null and (not v_doc_state or v_payable)
     and (p_kinds is null or 'purchase' = any(p_kinds))
     and (v_has_plain or cardinality(v_amounts) > 0 or v_payable
          or 'purchase' = any(v_kinds) or 'invoice' = any(v_kinds)) then
    with docs as (
      select pi.id, pi.invoice_number, pi.supplier_name, pi.supplier_invoice_number,
             pi.total, pi.balance, pi.status, pi.date, pi.updated_at,
             public.global_search_fold(
               coalesce(pi.invoice_number, '') || ' '
               || regexp_replace(coalesce(pi.invoice_number, ''), '[^0-9A-Za-z]', '', 'g') || ' '
               || coalesce(pi.supplier_name, '') || ' '
               || coalesce(pi.supplier_invoice_number, '') || ' ' || coalesce(pi.reference, '')
             ) as doc
        from public.purchase_invoices pi
       where pi.tenant_id = p_tenant_id
         and (not v_payable
              or (coalesce(pi.balance, 0) > 0 and pi.status in ('received', 'confirmed')))
    ), kept as (
      select d.*,
             row_number() over (order by d.date desc nulls last, d.id) as rn,
             count(*) over () as total_rows
        from docs d
       where (v_pattern is null or d.doc like v_pattern
              or round(abs(d.total))::bigint = any(v_amounts))
         and public.global_search_row_matches_v1(
               d.doc, 'purchase', (d.date at time zone v_tz)::date, d.total, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total_rows), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'invoice_number', k.invoice_number,
               'supplier_name', k.supplier_name,
               'supplier_invoice_number', k.supplier_invoice_number,
               'total', k.total, 'balance', k.balance,
               'status', k.status, 'date', k.date, 'updated_at', k.updated_at
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('purchase', v_part);
    end if;
  end if;

  -- Trabajos: su número, lo pedido, el cliente y TODAS sus bicicletas --------
  if (p_kinds is null or 'job' = any(p_kinds)) and v_has_plain and v_records then
    with job_bikes as (
      select mjb.job_id,
             string_agg(btrim(coalesce(b.brand, '') || ' ' || coalesce(b.model, '')), ', '
                        order by coalesce(mjb.order_index, 0), b.id) as labels
        from public.mechanic_job_bikes mjb
        join public.bikes b on b.id = mjb.bike_id and b.tenant_id = mjb.tenant_id
       where mjb.tenant_id = p_tenant_id
       group by mjb.job_id
    ), docs as (
      select j.id, j.job_number, j.client_request, j.status, j.updated_at, j.arrival_date,
             cu.name as customer_name,
             nullif(btrim(coalesce(mb.brand, '') || ' ' || coalesce(mb.model, '')), '') as main_bike,
             jb.labels as job_bikes,
             public.global_search_fold(
               coalesce(j.job_number, '') || ' '
               || regexp_replace(coalesce(j.job_number, ''), '[^0-9A-Za-z]', '', 'g') || ' '
               || coalesce(cu.name, '') || ' '
               || coalesce(mb.brand, '') || ' ' || coalesce(mb.model, '') || ' '
               || coalesce(jb.labels, '') || ' ' || coalesce(j.client_request, '')
             ) as doc
        from public.mechanic_jobs j
        left join public.customers cu on cu.id = j.customer_id and cu.tenant_id = j.tenant_id
        left join public.bikes mb on mb.id = j.bike_id and mb.tenant_id = j.tenant_id
        left join job_bikes jb on jb.job_id = j.id
       where j.tenant_id = p_tenant_id
         and j.deleted_at is null
    ), kept as (
      select d.*,
             row_number() over (
               order by (upper(coalesce(d.status, '')) not in ('ENTREGADO', 'CANCELADO')) desc,
                        d.updated_at desc nulls last, d.id
             ) as rn,
             count(*) over () as total
        from docs d
       where d.doc like v_pattern
         and public.global_search_row_matches_v1(
               d.doc, 'job', (d.arrival_date at time zone v_tz)::date, null, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'job_number', k.job_number, 'client_request', k.client_request,
               'status', k.status, 'updated_at', k.updated_at,
               'customer_name', k.customer_name,
               'bike_label', coalesce(k.main_bike, nullif(split_part(coalesce(k.job_bikes, ''), ', ', 1), '')),
               'bike_labels', k.job_bikes
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('job', v_part);
    end if;
  end if;

  -- Bicicletas, con el nombre de su dueño ----------------------------------
  if (p_kinds is null or 'bike' = any(p_kinds)) and v_has_plain and v_records then
    with docs as (
      select b.id, b.customer_id, b.brand, b.model, b.serial_number, b.qr_code, b.color,
             b.is_active, b.updated_at, cu.name as owner_name,
             public.global_search_fold(
               coalesce(b.brand, '') || ' ' || coalesce(b.model, '') || ' '
               || coalesce(b.serial_number, '') || ' ' || coalesce(b.qr_code, '') || ' '
               || coalesce(b.color, '') || ' ' || coalesce(cu.name, '')
             ) as doc
        from public.bikes b
        left join public.customers cu on cu.id = b.customer_id and cu.tenant_id = b.tenant_id
       where b.tenant_id = p_tenant_id
    ), kept as (
      select d.*,
             row_number() over (
               order by coalesce(d.is_active, true) desc, d.updated_at desc nulls last, d.id
             ) as rn,
             count(*) over () as total
        from docs d
       where d.doc like v_pattern
         and public.global_search_row_matches_v1(d.doc, 'bike', null, null, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'customer_id', k.customer_id, 'brand', k.brand,
               'model', k.model, 'serial_number', k.serial_number, 'qr_code', k.qr_code,
               'color', k.color, 'is_active', k.is_active, 'updated_at', k.updated_at,
               'owner_name', k.owner_name
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('bike', v_part);
    end if;
  end if;

  -- Categorías del inventario, con lo que guardan (subcategorías incluidas).
  -- La cuenta se hace como la hace la lista al abrirla: activos y sin los
  -- componentes de un juego.
  if (p_kinds is null or 'category' = any(p_kinds)) and v_has_plain and v_records then
    with recursive cats as (
      select pc.id, pc.name, pc.full_path, pc.parent_id, pc.image_url, pc.updated_at
        from public.product_categories pc
       where pc.tenant_id = p_tenant_id
         and pc.is_active is not false
    ), kept as (
      select c.*,
             (select parent.full_path from cats parent where parent.id = c.parent_id) as parent_path,
             row_number() over (
               order by (public.global_search_fold(c.name) = v_folded) desc,
                        length(coalesce(c.full_path, c.name)), c.id
             ) as rn,
             count(*) over () as total
        from cats c
       where public.global_search_fold(coalesce(c.name, '') || ' ' || coalesce(c.full_path, '')) like v_pattern
         and public.global_search_row_matches_v1(
               public.global_search_fold(coalesce(c.name, '') || ' ' || coalesce(c.full_path, '')),
               'category', null, null, v_tokens)
    ), shown as (
      select * from kept where rn <= v_limit
    ), tree as (
      select s.id as root, s.id as member from shown s
      union all
      select t.root, c.id from tree t join cats c on c.parent_id = t.member
    ), counts as (
      select t.root,
             count(p.id) filter (where coalesce(p.is_service, false) = false)::integer as products,
             count(p.id) filter (where coalesce(p.is_service, false))::integer as services
        from tree t
        left join public.products p
          on p.tenant_id = p_tenant_id and p.category_id = t.member
         and p.is_active is not false and p.parent_set_id is null
       group by t.root
    )
    select jsonb_build_object(
             'total', coalesce(max(s.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', s.id, 'name', s.name, 'full_path', s.full_path, 'parent_id', s.parent_id,
               'parent_path', s.parent_path, 'image_url', s.image_url,
               'updated_at', s.updated_at,
               'product_count', coalesce(c.products, 0),
               'service_count', coalesce(c.services, 0)
             ) order by s.rn), '[]'::jsonb))
      into v_part
      from shown s left join counts c on c.root = s.id;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('category', v_part);
    end if;
  end if;

  -- Marcas (las del taller y las del catálogo compartido), con las cifras de
  -- la lista de Marcas (`brand_directory_v1`): productos activos, con stock y
  -- quién la trae (el oficial, o al que más se le compró).
  if (p_kinds is null or 'brand' = any(p_kinds)) and v_has_plain and v_records then
    with kept as (
      select b.id, b.name, b.logo_url, b.is_active, b.tenant_id is null as shared,
             row_number() over (
               order by (public.global_search_fold(b.name) = v_folded) desc,
                        coalesce(b.is_active, true) desc, length(b.name), b.id
             ) as rn,
             count(*) over () as total
        from public.product_brands b
       where (b.tenant_id = p_tenant_id or b.tenant_id is null)
         and public.global_search_fold(b.name) like v_pattern
         and public.global_search_row_matches_v1(
               public.global_search_fold(b.name), 'brand', null, null, v_tokens)
    ), shown as (
      select * from kept where rn <= v_limit
    ), stock as (
      select p.brand_id,
             count(*) filter (where p.is_active)::integer as products,
             count(*) filter (where p.is_active and greatest(coalesce(p.stock_quantity, 0), 0) > 0)::integer as in_stock
        from public.products p
       where p.tenant_id = p_tenant_id
         and p.brand_id in (select s.id from shown s)
         and coalesce(p.is_service, false) = false
       group by p.brand_id
    ), carriers as (
      select sb.brand_id, sb.supplier_id, sb.official
        from public.supplier_brands sb
       where sb.tenant_id = p_tenant_id
         and sb.removed_at is null
         and sb.brand_id in (select s.id from shown s)
    ), bought as (
      select p.brand_id, pi.supplier_id,
             count(distinct pi.id)::integer as purchases,
             max(pi.date)::date as last_purchase
        from public.purchase_invoice_lines l
        join public.purchase_invoices pi on pi.id = l.purchase_invoice_id and pi.tenant_id = l.tenant_id
        join public.products p on p.id = l.product_id and p.tenant_id = l.tenant_id
       where l.tenant_id = p_tenant_id
         and p.brand_id in (select s.id from shown s)
         and pi.supplier_id is not null
         and pi.status in ('received', 'paid')
       group by p.brand_id, pi.supplier_id
    ), links as (
      select coalesce(c.brand_id, bo.brand_id) as brand_id,
             coalesce(c.supplier_id, bo.supplier_id) as supplier_id,
             coalesce(c.official, false) as official,
             coalesce(bo.purchases, 0) as purchases,
             bo.last_purchase
        from carriers c
        full join bought bo on bo.brand_id = c.brand_id and bo.supplier_id = c.supplier_id
    ), ranked as (
      select l.brand_id, l.supplier_id, l.official, s.name, s.image_url,
             row_number() over (
               partition by l.brand_id
               order by l.official desc, coalesce(s.is_active, true) desc,
                        l.purchases desc, l.last_purchase desc nulls last,
                        lower(s.name), l.supplier_id
             ) as position,
             count(*) over (partition by l.brand_id)::integer as supplier_total
        from links l
        join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
    )
    select jsonb_build_object(
             'total', coalesce(max(s.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', s.id, 'name', s.name, 'logo_url', s.logo_url, 'is_active', s.is_active,
               'shared', s.shared, 'products', coalesce(st.products, 0),
               'in_stock', coalesce(st.in_stock, 0),
               'supplier', case when r.supplier_id is null then null
                 else jsonb_build_object('id', r.supplier_id, 'name', r.name,
                                         'official', r.official, 'image_url', r.image_url) end,
               'supplier_count', coalesce(r.supplier_total, 0)
             ) order by s.rn), '[]'::jsonb))
      into v_part
      from shown s
      left join stock st on st.brand_id = s.id
      left join ranked r on r.brand_id = s.id and r.position = 1;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('brand', v_part);
    end if;
  end if;

  -- Equipo: la RLS deja ver todo a RR.HH. y sólo la propia ficha al resto ----
  if (p_kinds is null or 'employee' = any(p_kinds)) and v_has_plain and v_records
     and (v_people or v_own_employee is not null) then
    with kept as (
      select em.id, em.first_name, em.last_name, em.job_title, em.employee_number,
             em.status, em.updated_at,
             row_number() over (order by em.first_name, em.id) as rn,
             count(*) over () as total
        from public.employees em
       where em.tenant_id = p_tenant_id
         and (v_people or em.id = v_own_employee)
         and public.global_search_fold(
               coalesce(em.first_name, '') || ' ' || coalesce(em.last_name, '') || ' '
               || coalesce(em.job_title, '') || ' ' || coalesce(em.employee_number, '')
             ) like v_pattern
         and public.global_search_row_matches_v1(
               public.global_search_fold(
                 coalesce(em.first_name, '') || ' ' || coalesce(em.last_name, '') || ' '
                 || coalesce(em.job_title, '') || ' ' || coalesce(em.employee_number, '')),
               'employee', null, null, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'first_name', k.first_name, 'last_name', k.last_name,
               'job_title', k.job_title, 'employee_number', k.employee_number,
               'status', k.status, 'updated_at', k.updated_at
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('employee', v_part);
    end if;
  end if;

  -- Conversaciones: sólo las bandejas que esa persona puede abrir -----------
  if (p_kinds is null or 'conversation' = any(p_kinds)) and v_has_plain and v_records then
    with links as (
      select w.conversation_id,
             jsonb_agg(jsonb_build_object(
               'contact_name', w.contact_name,
               'external_phone_number', w.external_phone_number,
               'supplier_contacts', case when sc.id is null then null
                 else jsonb_build_object('name', sc.name, 'role', sc.role) end)) as bindings,
             string_agg(
               coalesce(w.contact_name, '') || ' ' || coalesce(w.external_phone_number, '') || ' '
               || pg_catalog.regexp_replace(coalesce(w.external_phone_number, ''), '[^0-9]', '', 'g') || ' '
               || coalesce(sc.name, '') || ' ' || coalesce(sc.role, ''), ' ') as words
        from public.whatsapp_conversation_bindings w
        left join public.supplier_contacts sc
          on sc.id = w.supplier_contact_id and sc.tenant_id = w.tenant_id
       where w.tenant_id = p_tenant_id
       group by w.conversation_id
    ), docs as (
      select c.id, c.title, c.type, c.channel, c.counterparty_type, c.status,
             c.last_message_at, c.context_type, c.context_id, l.bindings,
             public.global_search_fold(
               coalesce(c.title, '') || ' ' || coalesce(c.counterparty_type, '') || ' '
               || coalesce(c.channel, '') || ' ' || coalesce(l.words, '')
             ) as doc
        from public.conversations c
        left join links l on l.conversation_id = c.id
       where c.tenant_id = p_tenant_id
    ), matched as materialized (
      -- El permiso se pregunta sólo por lo que ya calzó con el texto.
      select d.*
        from docs d
       where d.doc like v_pattern
         and public.global_search_row_matches_v1(
               d.doc, 'conversation', (d.last_message_at at time zone v_tz)::date,
               null, v_tokens)
    ), kept as (
      select m.*,
             row_number() over (order by m.last_message_at desc nulls last, m.id) as rn,
             count(*) over () as total
        from matched m
       where public.messaging_can_access_conversation(m.id)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'title', k.title, 'type', k.type, 'channel', k.channel,
               'counterparty_type', k.counterparty_type, 'status', k.status,
               'last_message_at', k.last_message_at, 'context_type', k.context_type,
               'context_id', k.context_id,
               'whatsapp_conversation_bindings', coalesce(k.bindings, '[]'::jsonb),
               'counterparty_image_url', case k.context_type
                 when 'supplier' then (select s.image_url from public.suppliers s
                                        where s.tenant_id = p_tenant_id and s.id = k.context_id)
                 when 'customer' then (select cu.image_url from public.customers cu
                                        where cu.tenant_id = p_tenant_id and cu.id = k.context_id)
                 else null end
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('conversation', v_part);
    end if;
  end if;

  -- Archivos recibidos por una conversación que esa persona puede leer -----
  if (p_kinds is null or 'attachment' = any(p_kinds)) and v_has_plain and v_records then
    with people as (
      select distinct on (w.conversation_id)
             w.conversation_id, coalesce(sc.name, w.contact_name) as person
        from public.whatsapp_conversation_bindings w
        left join public.supplier_contacts sc
          on sc.id = w.supplier_contact_id and sc.tenant_id = w.tenant_id
       where w.tenant_id = p_tenant_id
       order by w.conversation_id, (sc.name is null), w.contact_name
    ), docs as (
      select a.id, a.conversation_id, a.storage_path, a.original_filename, a.extension,
             a.declared_mime_type, a.attached_at, a.size_bytes,
             c.title as conversation_title, c.counterparty_type, c.channel, pe.person,
             public.global_search_fold(
               coalesce(a.original_filename, '') || ' ' || coalesce(a.extension, '') || ' '
               || coalesce(c.title, '') || ' ' || coalesce(pe.person, '')
             ) as doc
        from public.messaging_attachments a
        join public.conversations c on c.id = a.conversation_id and c.tenant_id = a.tenant_id
        left join people pe on pe.conversation_id = a.conversation_id
       where a.tenant_id = p_tenant_id
         and a.status = 'attached'
    ), matched as materialized (
      select d.*
        from docs d
       where d.doc like v_pattern
         and public.global_search_row_matches_v1(
               d.doc, 'attachment', (d.attached_at at time zone v_tz)::date,
               null, v_tokens)
    ), kept as (
      select m.*,
             row_number() over (order by m.attached_at desc nulls last, m.id) as rn,
             count(*) over () as total
        from matched m
       where public.messaging_can_read_conversation_messages(m.conversation_id)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', k.id, 'conversation_id', k.conversation_id,
               'storage_path', k.storage_path, 'original_filename', k.original_filename,
               'extension', k.extension, 'declared_mime_type', k.declared_mime_type,
               'attached_at', k.attached_at, 'size_bytes', k.size_bytes,
               'conversations', jsonb_build_object(
                 'title', k.conversation_title, 'counterparty_type', k.counterparty_type,
                 'channel', k.channel,
                 'whatsapp_conversation_bindings', case when k.person is null then '[]'::jsonb
                   else jsonb_build_array(jsonb_build_object('contact_name', k.person)) end)
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('attachment', v_part);
    end if;
  end if;

  -- Banco: sólo cuando se pide (un monto, «banco», «transferencia»…) -------
  -- Un movimiento conciliado está representado por su documento; mostrarlo
  -- siempre repetía los gastos (una fila de más por cada uno).
  if v_wants_bank and v_records and (p_kinds is null or 'bank' = any(p_kinds)) then
    with kept as (
      select r.id, r.booking_date, r.direction, r.amount, r.description,
             r.counterparty_observed, r.document_number,
             row_number() over (order by r.booking_date desc nulls last, r.id) as rn,
             count(*) over () as total
        from public.bank_statement_rows r
       where r.tenant_id = p_tenant_id
         and (v_pattern is null
              or public.global_search_bank_doc(r.description, r.counterparty_observed,
                   r.document_number) like v_pattern
              or round(abs(r.amount))::bigint = any(v_amounts))
         and public.global_search_row_matches_v1(
               public.global_search_bank_doc(r.description, r.counterparty_observed,
                 r.document_number),
               'bank', r.booking_date, r.amount, v_tokens)
    ), shown as (
      select * from kept where rn <= v_limit
    ), targets as (
      select s.id,
             (select jsonb_build_object(
                       'kind', a.target_kind,
                       'id', a.target_id,
                       'expense_id', case a.target_kind
                         when 'expense' then a.target_id
                         when 'expense_payment' then (
                           select ep.expense_id from public.expense_payments ep
                            where ep.tenant_id = p_tenant_id and ep.id = a.target_id)
                         else null end,
                       'label', case a.target_kind
                         when 'expense' then (
                           select e.expense_number from public.expenses e
                            where e.tenant_id = p_tenant_id and e.id = a.target_id)
                         when 'expense_payment' then (
                           select e.expense_number
                             from public.expense_payments ep
                             join public.expenses e on e.id = ep.expense_id and e.tenant_id = ep.tenant_id
                            where ep.tenant_id = p_tenant_id and ep.id = a.target_id)
                         when 'sales_payment' then (
                           select coalesce(si.invoice_number, sp.invoice_reference)
                             from public.sales_payments sp
                             left join public.sales_invoices si on si.id = sp.invoice_id and si.tenant_id = sp.tenant_id
                            where sp.tenant_id = p_tenant_id and sp.id = a.target_id)
                         when 'purchase_payment' then (
                           select pi.invoice_number
                             from public.purchase_payments pp
                             join public.purchase_invoices pi on pi.id = pp.invoice_id and pi.tenant_id = pp.tenant_id
                            where pp.tenant_id = p_tenant_id and pp.id = a.target_id)
                         when 'journal_entry' then (
                           select j.entry_number from public.journal_entries j
                            where j.tenant_id = p_tenant_id and j.id = a.target_id)
                         else null end)
                from public.bank_reconciliation_allocations a
               where a.tenant_id = p_tenant_id and a.row_id = s.id
               order by a.created_at, a.id
               limit 1) as target
        from shown s
    )
    select jsonb_build_object(
             'total', coalesce(max(s.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'id', s.id, 'booking_date', s.booking_date, 'direction', s.direction,
               'amount', s.amount, 'description', s.description,
               'counterparty_observed', s.counterparty_observed,
               'document_number', s.document_number, 'target', t.target
             ) order by s.rn), '[]'::jsonb))
      into v_part
      from shown s left join targets t on t.id = s.id;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('bank', v_part);
    end if;
  end if;

  -- Pagos de venta y de compra: sólo cuando se piden ------------------------
  -- Los pagos de un gasto se leen en el gasto («Pagado 15 dic»).
  if v_wants_payment and v_records and (p_kinds is null or 'payment' = any(p_kinds)) then
    with payments as (
      select 'sales'::text as side, sp.id, sp.amount, sp.date, sp.reference,
             coalesce(si.invoice_number, sp.invoice_reference) as document_number,
             si.id as document_id, si.customer_name as counterparty, pm.name as method
        from public.sales_payments sp
        left join public.sales_invoices si on si.id = sp.invoice_id and si.tenant_id = sp.tenant_id
        left join public.payment_methods pm on pm.id = sp.payment_method_id and pm.tenant_id = sp.tenant_id
       where sp.tenant_id = p_tenant_id and sp.deleted_at is null
      union all
      select 'purchase', pp.id, pp.amount, pp.date, pp.reference, pi.invoice_number,
             pi.id, pi.supplier_name, pm.name
        from public.purchase_payments pp
        join public.purchase_invoices pi on pi.id = pp.invoice_id and pi.tenant_id = pp.tenant_id
        left join public.payment_methods pm on pm.id = pp.payment_method_id and pm.tenant_id = pp.tenant_id
       where pp.tenant_id = p_tenant_id and pp.deleted_at is null
    ), docs as (
      select p.*,
             public.global_search_fold(
               coalesce(p.document_number, '') || ' ' || coalesce(p.counterparty, '') || ' '
               || coalesce(p.reference, '') || ' ' || coalesce(p.method, '')
             ) as doc
        from payments p
    ), kept as (
      select d.*,
             row_number() over (order by d.date desc nulls last, d.side, d.id) as rn,
             count(*) over () as total
        from docs d
       where (v_pattern is null or d.doc like v_pattern
              or round(abs(d.amount))::bigint = any(v_amounts))
         and public.global_search_row_matches_v1(
               d.doc, 'payment', (d.date at time zone v_tz)::date, d.amount, v_tokens)
    )
    select jsonb_build_object(
             'total', coalesce(max(k.total), 0),
             'rows', coalesce(jsonb_agg(jsonb_build_object(
               'side', k.side, 'id', k.id, 'amount', k.amount, 'date', k.date,
               'reference', k.reference, 'document_number', k.document_number,
               'document_id', k.document_id, 'counterparty', k.counterparty,
               'method', k.method
             ) order by k.rn) filter (where k.rn <= v_limit), '[]'::jsonb))
      into v_part
      from kept k;
    if (v_part->>'total')::integer > 0 then
      v_result := v_result || jsonb_build_object('payment', v_part);
    end if;
  end if;

  return jsonb_build_object(
    'v', 1,
    'query', v_parsed,
    'finance', v_finance,
    'kinds', v_result
  );
end;
$$;

revoke all on function public.global_search_v1(uuid, text, integer, text[]) from public, anon;
grant execute on function public.global_search_v1(uuid, text, integer, text[]) to authenticated, service_role;

revoke all on function public.global_search_parse_v1(text) from public, anon;
grant execute on function public.global_search_parse_v1(text) to authenticated, service_role;

revoke all on function public.global_search_row_matches_v1(text, text, date, numeric, jsonb) from public, anon;
grant execute on function public.global_search_row_matches_v1(text, text, date, numeric, jsonb) to authenticated, service_role;

comment on function public.global_search_v1(uuid, text, integer, text[]) is
  'Buscador rápido del ERP: los registros de una consulta, por taller y por permisos (gastos, pagos, banco y plata de proveedores sólo con can_manage_tenant_accounting). Ver docs/architecture/canonical-ui-surfaces.md, «Buscador global».';
