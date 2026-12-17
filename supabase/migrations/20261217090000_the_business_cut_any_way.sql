-- El negocio, cortado por donde haga falta (dueño, 2026-12-16).
--
-- «cada vez que le pregunté por un análisis financiero me mostraba el mismo
-- gráfico… no pudiera salir más allá de eso» y «que las barras son cliqueables
-- y te muestran detalles… piensa más allá». Los nueve gráficos de ese día eran
-- de ventas por día: era lo único que llegaba listo para dibujar.
--
-- `business_cut_internal` es una sola lectura para todo: qué se mide (vendido,
-- cobrado, margen, compras, gastos, trabajos, horas, resultado), por qué se
-- corta (día, mes, hora, categoría, producto, cliente, proveedor…), con una
-- segunda división si sirve (hora × día de la semana), en qué fechas, con qué
-- filtro y contra qué. Con `by = record` devuelve los documentos que hay detrás.
--
-- La usan el asistente, para elegir qué mostrar, y la app, para abrir una barra
-- sin volver a preguntar ni gastar. Por eso también dice cómo se llama lo que
-- se abrió, por dónde se puede seguir y de qué otras formas se puede mirar: una
-- dimensión nueva se agrega aquí y la pantalla la ofrece sin publicar la app.
--
-- Cuenta igual que lo que ya existía: lo vendido es el total de las facturas
-- vigentes y el resultado sale de `business_result_internal`. Sólo son lecturas.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217090000_the_business_cut_any_way.sql

begin;

-- Una llave de tiempo, como se dice: `10 dic`, `dic 25`, `lunes`, `12:00`.
create or replace function public.business_cut_time_label_internal(p_by text, p_key text, p_with_year boolean)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_by in ('day', 'week') then
      ltrim(substr(p_key, 9, 2), '0') || ' '
        || (array['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'])[substr(p_key, 6, 2)::integer]
        || case when p_with_year then ' ' || substr(p_key, 3, 2) else '' end
    when p_by = 'month' then
      (array['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'])[substr(p_key, 6, 2)::integer]
        || case when p_with_year then ' ' || substr(p_key, 3, 2) else '' end
    when p_by = 'weekday' then
      (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[p_key::integer]
    when p_by = 'hour' then p_key || ':00'
  end
$$;

-- Unas fechas, como se dicen: `noviembre`, `diciembre, al 16`, `jul – dic`.
create or replace function public.business_cut_period_internal(p_from date, p_to date, p_today date)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select case
    when p_from = p_to then
      (array['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'])[extract(isodow from p_from)::integer] || ' '
        || public.business_cut_time_label_internal('day', to_char(p_from, 'YYYY-MM-DD'), extract(year from p_from) <> extract(year from p_today))
    when p_from = date_trunc('month', p_from)::date and date_trunc('month', p_from) = date_trunc('month', p_to)
         and (p_to = p_today or p_to = (date_trunc('month', p_from) + interval '1 month')::date - 1) then
      (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from p_from)::integer]
        || case when extract(year from p_from) <> extract(year from p_today) then ' ' || extract(year from p_from) else '' end
        || case when p_to < (date_trunc('month', p_from) + interval '1 month')::date - 1 then ', al ' || extract(day from p_to) else '' end
    when p_from = date_trunc('month', p_from)::date and (p_to = p_today or p_to = (date_trunc('month', p_to) + interval '1 month')::date - 1) then
      public.business_cut_time_label_internal('month', to_char(p_from, 'YYYY-MM'), extract(year from p_from) <> extract(year from p_to)) || ' – '
        || public.business_cut_time_label_internal('month', to_char(p_to, 'YYYY-MM'), extract(year from p_from) <> extract(year from p_to))
    else
      public.business_cut_time_label_internal('day', to_char(p_from, 'YYYY-MM-DD'), extract(year from p_from) <> extract(year from p_to)) || ' – '
        || public.business_cut_time_label_internal('day', to_char(p_to, 'YYYY-MM-DD'), extract(year from p_from) <> extract(year from p_to))
  end
$$;

-- Cómo se llama cada medida y cada forma de cortar.
create or replace function public.business_cut_word_internal(p_kind text, p_key text, p_measure text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case p_kind
    when 'measure' then case p_key
      when 'sold' then 'Vendido' when 'net' then 'Vendido sin IVA' when 'units' then 'Unidades' when 'tickets' then 'Cantidad de ventas'
      when 'margin' then 'Margen' when 'goods' then 'Costo de lo vendido' when 'collected' then 'Cobrado' when 'spent' then 'Gastos'
      when 'bought' then 'Compras' when 'jobs' then 'Trabajos que entraron' when 'delivered' then 'Trabajos entregados'
      when 'hours' then 'Horas' when 'wages' then 'Sueldos por horas' when 'result' then 'Resultado' end
    when 'by' then case p_key
      when 'day' then 'por día' when 'week' then 'por semana' when 'month' then 'por mes' when 'weekday' then 'por día de la semana'
      when 'hour' then 'por hora' when 'group' then 'por tipo' when 'category' then 'por categoría' when 'subcategory' then 'por subcategoría'
      when 'product' then 'por producto' when 'customer' then 'por cliente' when 'channel' then 'por canal' when 'method' then 'por medio de pago'
      when 'expense_type' then 'por tipo de gasto' when 'supplier' then 'por proveedor' when 'brand' then 'por marca' when 'status' then 'por estado'
      when 'person' then 'por persona' when 'part' then 'en partes' when 'detail' then 'en detalle' when 'record' then 'una por una' end
    else case p_key
      when 'day' then 'Días' when 'week' then 'Semanas' when 'month' then 'Meses' when 'weekday' then 'Días de la semana' when 'hour' then 'Horas'
      when 'group' then 'Tipos' when 'category' then 'Categorías' when 'subcategory' then 'Subcategorías' when 'product' then 'Productos'
      when 'customer' then 'Clientes' when 'channel' then 'Canales' when 'method' then 'Medios de pago' when 'expense_type' then 'Tipos de gasto'
      when 'supplier' then 'Proveedores' when 'brand' then 'Marcas' when 'status' then 'Estados' when 'person' then 'Personas'
      when 'part' then 'En partes' when 'detail' then 'Detalle'
      when 'record' then case when p_measure = 'spent' then 'Gastos' when p_measure = 'bought' then 'Facturas' when p_measure in ('jobs', 'delivered') then 'Trabajos'
                              when p_measure in ('hours', 'wages') then 'Turnos' when p_measure = 'result' then 'Movimientos' else 'Ventas' end end
  end
$$;

-- Por dónde se puede cortar cada medida.
create or replace function public.business_cut_dimensions_internal(p_measure text)
returns text[]
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_measure in ('sold', 'net', 'units', 'tickets', 'margin', 'goods') then
      array['day', 'week', 'month', 'weekday', 'hour', 'group', 'category', 'subcategory', 'product', 'customer', 'channel', 'record']
    when p_measure = 'collected' then array['day', 'week', 'month', 'weekday', 'hour', 'method', 'customer', 'channel', 'record']
    when p_measure = 'spent' then array['day', 'week', 'month', 'expense_type', 'supplier', 'record']
    when p_measure = 'bought' then array['day', 'week', 'month', 'supplier', 'record']
    when p_measure in ('jobs', 'delivered') then array['day', 'week', 'month', 'weekday', 'hour', 'brand', 'status', 'record']
    when p_measure in ('hours', 'wages') then array['day', 'week', 'month', 'weekday', 'person', 'record']
    when p_measure = 'result' then array['month', 'part', 'detail', 'record']
    else array[]::text[] end
$$;

-- Qué se ofrece: al abrir una fila (`next`), o para mirar lo mismo de otra
-- forma (`views`), de lo más útil a lo menos.
create or replace function public.business_cut_choices_internal(p_kind text, p_measure text, p_by text, p_filters jsonb, p_days integer)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with used as (
    select distinct one->>'by' as by, one->>'key' as key from jsonb_array_elements(case when jsonb_typeof(p_filters) = 'array' then p_filters else '[]'::jsonb end) one
  ), offered as (
    select step.by, step.n from unnest(case
      when p_kind = 'views' then public.business_cut_dimensions_internal(p_measure)
      when p_measure in ('sold', 'net', 'units', 'tickets', 'margin', 'goods') then
        case p_by
          when 'month' then array['category', 'day', 'product', 'customer', 'record']
          when 'week' then array['day', 'category', 'product', 'record']
          when 'day' then array['record', 'category', 'hour']
          when 'weekday' then array['hour', 'category', 'record']
          when 'hour' then array['weekday', 'category', 'record']
          when 'group' then array['category', 'product', 'month', 'record']
          when 'category' then array['product', 'month', 'customer', 'record']
          when 'subcategory' then array['product', 'month', 'record']
          when 'product' then array['record', 'month', 'customer']
          when 'customer' then array['record', 'category', 'month']
          when 'channel' then array['category', 'month', 'record']
          else array['category', 'month', 'record'] end
      when p_measure = 'collected' then
        case p_by
          when 'month' then array['method', 'day', 'record']
          when 'week' then array['day', 'method', 'record']
          when 'day' then array['record', 'method']
          when 'method' then array['month', 'record', 'day']
          else array['record', 'method', 'month'] end
      when p_measure = 'spent' then
        case p_by when 'expense_type' then array['record', 'supplier', 'month'] when 'month' then array['expense_type', 'supplier', 'record']
          else array['record', 'expense_type', 'month'] end
      when p_measure = 'bought' then
        case p_by when 'supplier' then array['record', 'month'] when 'month' then array['supplier', 'record'] else array['record', 'supplier'] end
      when p_measure in ('jobs', 'delivered') then
        case p_by when 'month' then array['record', 'brand', 'weekday', 'status'] else array['record', 'month', 'brand', 'status'] end
      when p_measure in ('hours', 'wages') then
        case p_by when 'person' then array['week', 'day', 'month', 'record'] when 'day' then array['record', 'person'] else array['person', 'record'] end
      when p_measure = 'result' then
        case p_by when 'month' then array['part'] when 'part' then array['detail']
          when 'detail' then case (select used.key from used where used.by = 'part') when 'sales' then array['product', 'record'] when 'goods' then array['product', 'record']
            when 'wages' then array['week', 'record'] else array['record'] end
          else array[]::text[] end
      else array[]::text[] end) with ordinality step(by, n)
  )
  select coalesce(jsonb_agg(jsonb_build_object('by', offered.by, 'label', public.business_cut_word_internal(case p_kind when 'views' then 'by' else 'next' end, offered.by, p_measure)) order by offered.n), '[]'::jsonb)
    from offered
   where offered.by not in (select used.by from used where used.by <> 'part')
     and (p_kind = 'views' or offered.by <> p_by)
     and (p_kind <> 'views' or p_measure <> 'result')
     -- Un día no se corta por día, ni tres meses de a un día.
     and not (offered.by = 'day' and (p_days <= 1 or p_days > 62) or offered.by = 'week' and (p_days <= 14 or p_days > 372)
              or offered.by = 'month' and p_days <= 31 or offered.by = 'weekday' and p_days < 14)
$$;

-- Lo que hay detrás de una fila: la misma medida, adentro de lo que se tocó. Un
-- día, una semana o un mes achican las fechas; lo demás se agrega como filtro.
-- `tabs` son las formas de mirarlo por dentro, ya con sus fechas: un mes se abre
-- en días aunque el gráfico cubra medio año.
create or replace function public.business_cut_into_internal(p_cut jsonb, p_into jsonb, p_then text)
returns jsonb
language plpgsql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_measure text := p_cut->>'measure';
  v_by text := p_cut->>'by';
  v_key text := p_into->>'key';
  v_filters jsonb := coalesce(case when jsonb_typeof(p_cut->'filters') = 'array' then p_cut->'filters' end, '[]'::jsonb);
  v_part text := (select one->>'key' from jsonb_array_elements(v_filters) one where one->>'by' = 'part' limit 1);
  v_from date := (p_cut->>'start')::date;
  v_to date := (p_cut->>'end')::date;
  v_first date;
  v_last date;
  v_tabs jsonb;
begin
  if v_key is null or v_by is null or v_by = 'record' then
    raise exception 'business_cut_invalid' using errcode = '22023';
  end if;
  if v_by in ('day', 'week', 'month') then
    v_first := to_date(case v_by when 'month' then v_key || '-01' else v_key end, 'YYYY-MM-DD');
    v_last := case v_by when 'month' then (v_first + interval '1 month')::date - 1 when 'week' then v_first + 6 else v_first end;
    v_from := greatest(v_from, v_first);
    v_to := least(v_to, v_last);
  elsif v_measure = 'result' and v_by = 'detail' then
    if v_part in ('sales', 'goods') then
      v_measure := case v_part when 'sales' then 'net' else 'goods' end;
      v_filters := jsonb_build_array(jsonb_build_object('by', 'category', 'key', v_key));
    elsif v_part = 'wages' and p_into->>'kind' is distinct from 'account' then
      v_measure := 'wages';
      v_filters := jsonb_build_array(jsonb_build_object('by', 'person', 'key', v_key));
    else
      v_filters := v_filters || jsonb_build_array(jsonb_build_object('by', 'account', 'key', v_key));
    end if;
  else
    v_filters := v_filters || jsonb_build_array(jsonb_build_object('by', v_by, 'key', v_key));
  end if;
  if nullif(p_cut->>'split', '') is not null and p_into->>'split' is not null then
    v_filters := v_filters || jsonb_build_array(jsonb_build_object('by', p_cut->>'split', 'key', p_into->>'split'));
  end if;
  -- Qué se ofrece lo dice la fila que se tocó; cómo se llama, lo que quedó.
  select coalesce(jsonb_agg(jsonb_build_object('by', one.value->>'by', 'label', public.business_cut_word_internal('next', one.value->>'by', v_measure)) order by one.n), '[]'::jsonb)
    into v_tabs
    from jsonb_array_elements(public.business_cut_choices_internal('next', p_cut->>'measure', v_by,
           coalesce(case when jsonb_typeof(p_cut->'filters') = 'array' then p_cut->'filters' end, '[]'::jsonb) || v_filters, v_to - v_from + 1))
         with ordinality one(value, n);
  -- Lo que se pide, si tiene sentido en lo que quedó; si no, lo más útil.
  select coalesce(
      (select one->>'by' from jsonb_array_elements(public.business_cut_choices_internal('views', v_measure, '', v_filters, v_to - v_from + 1) || v_tabs) one where one->>'by' = p_then limit 1),
      v_tabs->0->>'by', 'record')
    into v_by;
  return jsonb_build_object('measure', v_measure, 'by', v_by, 'start', to_char(v_from, 'YYYY-MM-DD'), 'end', to_char(v_to, 'YYYY-MM-DD'), 'filters', v_filters, 'tabs', v_tabs);
end;
$$;

create or replace function public.business_cut_internal(
  p_tenant_id uuid, p_measure text, p_by text, p_split text, p_from date, p_to date,
  p_filters jsonb, p_compare text, p_limit integer, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_from date := p_from;
  v_to date := least(p_to, v_today);
  v_by text := p_by;
  v_split text := nullif(p_split, '');
  v_before_from date;
  v_before_to date;
  v_read_from timestamptz;
  v_read_to timestamptz;
  v_limit integer := least(greatest(coalesce(p_limit, 12), 1), 62);
  -- Lo que se cuenta en documentos, no en plata.
  v_counts boolean := p_measure in ('tickets', 'jobs', 'delivered');
  v_digits integer := case when p_measure in ('hours', 'units') then 1 else 0 end;
  v_by_time boolean;
  v_ordered boolean;
  v_step interval;
  v_years boolean;
  v_result jsonb;
begin
  if p_measure is null or p_by is null or p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100
     or coalesce(p_compare, 'none') not in ('none', 'previous', 'year')
     or not p_by = any (public.business_cut_dimensions_internal(p_measure))
     -- Una venta con tres categorías no se reparte entre ellas.
     or v_split is not null and (v_split = p_by or p_by = 'record' or v_split in ('day', 'week', 'month', 'hour', 'record', 'part', 'detail')
                                 or not v_split = any (public.business_cut_dimensions_internal(p_measure))
                                 or p_measure = 'tickets' and v_split in ('group', 'category', 'subcategory', 'product')) then
    raise exception 'business_cut_invalid' using errcode = '22023';
  end if;
  if p_measure = 'result' then
    return public.business_result_cut_internal(p_tenant_id, p_by, v_from, v_to, p_filters, p_limit, p_now);
  end if;

  -- Más de dos meses por día, o más de un año por semana, no se lee.
  if v_by = 'day' and v_to - v_from > 61 then v_by := 'week'; end if;
  if v_by = 'week' and v_to - v_from > 371 then v_by := 'month'; end if;
  v_by_time := v_by in ('day', 'week', 'month');
  v_ordered := v_by_time or v_by in ('weekday', 'hour');
  v_step := case v_by when 'month' then interval '1 month' when 'week' then interval '1 week' else interval '1 day' end;

  -- Contra qué: el mismo tramo del año pasado, o el anterior a la misma altura
  -- (la regla de `assistant_analyze_sales_period_v3`).
  if p_compare = 'year' then
    v_before_from := (v_from - interval '1 year')::date;
    v_before_to := (v_to - interval '1 year')::date;
  elsif p_compare = 'previous' then
    if v_from = date_trunc('month', v_from)::date and v_to < (date_trunc('month', v_from) + interval '1 month')::date
       and (v_to = v_today or v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1) then
      v_before_from := (v_from - interval '1 month')::date;
      v_before_to := case when v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1 then v_from - 1
                          else least((v_to - interval '1 month')::date, v_from - 1) end;
    else
      v_before_from := v_from - greatest(v_to - v_from + 1, 7);
      v_before_to := v_before_from + (v_to - v_from);
    end if;
  end if;
  v_read_from := least(v_from, coalesce(v_before_from, v_from))::timestamp at time zone v_zone;
  v_read_to := (v_to + 1)::timestamp at time zone v_zone;
  v_years := extract(year from v_from) <> extract(year from v_to);

  with raw as materialized (
    -- Cada línea vendida, con su parte del neto y su costo. Lo que las líneas
    -- no explican del total, o una factura sin líneas, va como «Sin detalle».
    select 'sales_invoice'::text as kind, invoice.id, invoice.invoice_number as title,
           coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado') as detail,
           invoice.date at time zone v_zone as at,
           case p_measure when 'sold' then line.gross when 'units' then line.units when 'goods' then line.cost
             when 'net' then line.gross * share.net when 'margin' then line.gross * share.net - line.cost else line.gross end as amount,
           jsonb_build_object(
             'group', coalesce(nullif(path.one, ''), '-'),
             'category', coalesce(nullif(concat_ws(' / ', nullif(path.one, ''), nullif(path.two, '')), ''), '-'),
             'subcategory', coalesce(nullif(concat_ws(' / ', nullif(path.one, ''), nullif(path.two, ''), nullif(path.three, '')), ''), '-'),
             'product', coalesce(kept.id::text, item.id::text, 'n:' || lower(btrim(coalesce(line.name, '')))),
             'customer', coalesce(invoice.customer_id::text, 'n:' || lower(btrim(coalesce(invoice.customer_name, '')))),
             'channel', channel.key) as keys,
           jsonb_build_object(
             'group', case when path.one = 'Componentes' then 'Repuestos' when path.one = 'Servicio' then 'Servicios'
                           when path.one <> '' then path.one else 'Sin categoría' end,
             'category', case when path.two = '' then case when path.one = 'Componentes' then 'Otros repuestos' when path.one = 'Servicio' then 'Otros servicios'
                                                           when path.one <> '' then path.one else 'Sin categoría' end
                              when path.one = 'Componentes' then 'Repuestos de ' || lower(left(path.two, 1)) || substr(path.two, 2)
                              when path.one = 'Servicio' then 'Servicios de ' || lower(left(path.two, 1)) || substr(path.two, 2)
                              else path.two end,
             'subcategory', coalesce(nullif(path.three, ''), nullif(path.two, ''), nullif(path.one, ''), 'Sin categoría'),
             'product', public.assistant_truncate_utf8_internal_v1(btrim(regexp_replace(coalesce(kept.name, item.name, line.name, 'Sin detalle'), '\s+', ' ', 'g')), 90),
             'customer', coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado'),
             'channel', channel.label) as labels
      from public.sales_invoices invoice
      cross join lateral (select case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end as items) written
      cross join lateral (
        select coalesce((one.value->>'line_total')::numeric, (one.value->>'quantity')::numeric * (one.value->>'unit_price')::numeric, 0) as gross,
               coalesce((one.value->>'quantity')::numeric, 1) as units,
               coalesce((one.value->>'cost')::numeric, 0) * coalesce((one.value->>'quantity')::numeric, 1) as cost,
               one.value->>'product_id' as ref, one.value->>'product_name' as name
          from jsonb_array_elements(written.items) one(value)
        union all
        select coalesce(invoice.total, 0) - added.gross, case when added.many = 0 then 1 else 0 end, 0, null, 'Sin detalle'
          from (select coalesce(sum(coalesce((one.value->>'line_total')::numeric, (one.value->>'quantity')::numeric * (one.value->>'unit_price')::numeric, 0)), 0) as gross,
                       count(*) as many
                  from jsonb_array_elements(written.items) one(value)) added
         where added.many = 0 or abs(coalesce(invoice.total, 0) - added.gross) >= 1) line
      cross join lateral (
        select case when invoice.total > 0 then coalesce(invoice.net_amount, invoice.total) / invoice.total else 0 end as net) share
      cross join lateral (
        select case invoice.source when 'mechanic_job' then 'workshop' when 'ecommerce' then 'web' else 'counter' end as key,
               case invoice.source when 'mechanic_job' then 'Taller' when 'ecommerce' then 'Web' else 'Mostrador' end as label) channel
      left join public.products item on item.tenant_id = p_tenant_id
           and item.id = case when line.ref ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then line.ref::uuid end
      left join public.products kept on kept.tenant_id = p_tenant_id and kept.id = item.merged_into_product_id
      left join public.product_categories shelf on shelf.tenant_id = p_tenant_id and shelf.id = coalesce(kept.category_id, item.category_id)
      cross join lateral (
        select split_part(coalesce(shelf.full_path, ''), ' / ', 1) as one, split_part(coalesce(shelf.full_path, ''), ' / ', 2) as two,
               split_part(coalesce(shelf.full_path, ''), ' / ', 3) as three) path
     where p_measure in ('sold', 'net', 'units', 'tickets', 'margin', 'goods')
       and invoice.tenant_id = p_tenant_id and invoice.date >= v_read_from and invoice.date < v_read_to and invoice.voided_at is null
       and lower(coalesce(invoice.status, '')) not in ('draft', 'borrador', 'cancelled', 'canceled', 'cancelado', 'cancelada', 'anulado', 'anulada')

    union all
    select 'sales_invoice', invoice.id, invoice.invoice_number,
           coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado'),
           payment.date at time zone v_zone, payment.amount,
           jsonb_build_object('method', coalesce(method.id::text, '-'),
             'customer', coalesce(invoice.customer_id::text, 'n:' || lower(btrim(coalesce(invoice.customer_name, '')))),
             'channel', case invoice.source when 'mechanic_job' then 'workshop' when 'ecommerce' then 'web' else 'counter' end),
           jsonb_build_object('method', coalesce(method.name, 'Sin medio de pago'),
             'customer', coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado'),
             'channel', case invoice.source when 'mechanic_job' then 'Taller' when 'ecommerce' then 'Web' else 'Mostrador' end)
      from public.sales_payments payment
      join public.sales_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = p_tenant_id
      left join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = p_tenant_id
     where p_measure = 'collected' and payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.amount > 0
       and payment.date >= v_read_from and payment.date < v_read_to
       and lower(coalesce(invoice.status, '')) not in ('draft', 'borrador')

    union all
    select 'expense', expense.id, coalesce(nullif(btrim(expense.supplier_name), ''), category.name, expense.expense_number),
           public.assistant_truncate_utf8_internal_v1(coalesce(nullif(btrim(expense.notes), ''), category.name), 160),
           expense.issue_date at time zone v_zone, expense.total_amount,
           jsonb_build_object('expense_type', coalesce(category.id::text, '-'),
             'supplier', coalesce(expense.supplier_id::text, 'n:' || lower(btrim(coalesce(expense.supplier_name, ''))))),
           jsonb_build_object('expense_type', coalesce(category.name, 'Sin categoría'),
             'supplier', coalesce(nullif(btrim(expense.supplier_name), ''), 'Sin proveedor'))
      from public.expenses expense
      left join public.expense_categories category on category.id = expense.category_id and category.tenant_id = p_tenant_id
     where p_measure = 'spent' and expense.tenant_id = p_tenant_id and expense.posting_status = 'posted'
       and expense.issue_date >= v_read_from and expense.issue_date < v_read_to

    union all
    select 'purchase_invoice', purchase.id, purchase.invoice_number, coalesce(nullif(btrim(purchase.supplier_name), ''), 'Sin proveedor'),
           purchase.date at time zone v_zone, purchase.total,
           jsonb_build_object('supplier', coalesce(purchase.supplier_id::text, 'n:' || lower(btrim(coalesce(purchase.supplier_name, ''))))),
           jsonb_build_object('supplier', coalesce(nullif(btrim(purchase.supplier_name), ''), 'Sin proveedor'))
      from public.purchase_invoices purchase
     where p_measure = 'bought' and purchase.tenant_id = p_tenant_id
       and lower(coalesce(purchase.status, '')) not in ('draft', 'borrador', 'cancelled', 'canceled', 'cancelado', 'cancelada', 'anulado', 'anulada')
       and purchase.date >= v_read_from and purchase.date < v_read_to

    union all
    -- Los trabajos que entraron, o los que se entregaron.
    select 'workshop_job', job.id, concat_ws(' · ', job.job_number, nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '')),
           concat_ws(' · ', customer.name, status.name),
           moment.at at time zone v_zone, 1,
           jsonb_build_object('brand', coalesce(nullif(lower(btrim(bike.brand)), ''), '-'), 'status', coalesce(status.id::text, '-')),
           jsonb_build_object('brand', coalesce(nullif(btrim(bike.brand), ''), 'Sin marca'), 'status', coalesce(status.name, job.status, 'Sin estado'))
      from public.mechanic_jobs job
      cross join lateral (select case p_measure when 'delivered' then job.delivered_at else job.created_at end as at) moment
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = p_tenant_id
     where p_measure in ('jobs', 'delivered') and job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind is distinct from 'sale'
       and moment.at >= v_read_from and moment.at < v_read_to

    union all
    select 'shift', shift.id, person.first_name, replace(round(shift.worked_hours, 1)::text, '.', ',') || ' h', shift.check_in at time zone v_zone,
           case p_measure when 'wages' then shift.worked_hours * coalesce(person.hourly_rate, 0) else shift.worked_hours end,
           jsonb_build_object('person', person.id), jsonb_build_object('person', person.first_name)
      from public.attendances shift
      join public.employees person on person.id = shift.employee_id and person.tenant_id = p_tenant_id
     where p_measure in ('hours', 'wages') and shift.tenant_id = p_tenant_id and shift.worked_hours > 0
       and shift.check_in >= v_read_from and shift.check_in < v_read_to

  ), timed as materialized (
    select raw.kind, raw.id, raw.title, raw.detail, raw.at, raw.amount, raw.labels,
           raw.at::date between v_from and v_to as is_now,
           coalesce(raw.at::date between v_before_from and v_before_to, false) as is_before,
           raw.keys || jsonb_build_object('day', to_char(raw.at, 'YYYY-MM-DD'), 'week', to_char(date_trunc('week', raw.at), 'YYYY-MM-DD'),
             'month', to_char(raw.at, 'YYYY-MM'), 'weekday', to_char(raw.at, 'ID'),
             -- Sin hora anotada, o de cuando la app la guardaba corrida (hasta el 21 de julio de 2026).
             'hour', case when raw.at::time = time '00:00' or raw.at < timestamp '2026-07-22' then '-' else to_char(raw.at, 'HH24') end) as keys
      from raw
  ), wanted as materialized (
    select f.value->>'by' as by, f.value->>'key' as key, f.n
      from jsonb_array_elements(case when jsonb_typeof(p_filters) = 'array' then p_filters else '[]'::jsonb end) with ordinality f(value, n)
  ), seen as materialized (
    select distinct wanted.n, wanted.by, wanted.key as want, timed.keys->>wanted.by as key, timed.labels->>wanted.by as label
      from wanted join timed on timed.keys ? wanted.by
  ), fitted as materialized (
    -- La llave exacta manda; si no está, el nombre; y si no, lo que lo contiene.
    select seen.n, seen.by, seen.key, seen.label,
           case when seen.key = seen.want then 1
                when public.assistant_normalize_query_internal_v1(seen.label) = public.assistant_normalize_query_internal_v1(seen.want) then 2
                when length(public.assistant_normalize_query_internal_v1(seen.want)) >= 3
                 and position(public.assistant_normalize_query_internal_v1(seen.want) in public.assistant_normalize_query_internal_v1(seen.label)) > 0 then 3 end as fit
      from seen
  ), chosen as materialized (
    select fitted.n, fitted.by, fitted.key, fitted.label
      from fitted where fitted.fit = (select min(other.fit) from fitted other where other.n = fitted.n)
  ), fact as materialized (
    select timed.*,
           -- Lo de antes cae en el mismo lugar del período: el día 10 con el 10.
           case when not timed.is_before or timed.is_now then timed.keys->>v_by
                when v_by = 'day' then to_char(v_from + (timed.at::date - v_before_from), 'YYYY-MM-DD')
                when v_by = 'week' then to_char(date_trunc('week', v_from::timestamp)::date
                  + (date_trunc('week', timed.at)::date - date_trunc('week', v_before_from::timestamp)::date), 'YYYY-MM-DD')
                when v_by = 'month' then to_char(date_trunc('month', v_from::timestamp) + make_interval(months =>
                  ((extract(year from timed.at) - extract(year from v_before_from)) * 12 + extract(month from timed.at) - extract(month from v_before_from))::integer), 'YYYY-MM')
                else timed.keys->>v_by end as bucket
      from timed
     where (timed.is_now or timed.is_before)
       and not exists (select 1 from wanted where not exists (
             select 1 from chosen where chosen.n = wanted.n and chosen.key = timed.keys->>wanted.by))
  ), grouped as materialized (
    select coalesce(fact.bucket, '-') as key,
           coalesce(max(fact.labels->>v_by) filter (where fact.is_now), max(fact.labels->>v_by)) as label,
           case when v_counts then count(distinct fact.id) filter (where fact.is_now) else coalesce(sum(fact.amount) filter (where fact.is_now), 0) end as value,
           count(distinct fact.id) filter (where fact.is_now) as many,
           case when v_counts then count(distinct fact.id) filter (where fact.is_before) else coalesce(sum(fact.amount) filter (where fact.is_before), 0) end as before
      from fact where v_by <> 'record' group by 1
  ), cell as materialized (
    -- La segunda división: cuánto de cada fila es de cada serie.
    select coalesce(fact.bucket, '-') as key, coalesce(fact.keys->>v_split, '-') as part, max(fact.labels->>v_split) as label,
           case when v_counts then count(distinct fact.id) else sum(fact.amount) end as value
      from fact where v_split is not null and fact.is_now group by 1, 2
  ), ranked as materialized (
    select cell.part, max(cell.label) as label, sum(cell.value) as value, count(*) over () as many,
           row_number() over (order by case when v_split = 'weekday' then cell.part end, sum(cell.value) desc, max(cell.label)) as n
      from cell group by cell.part
  ), serie as materialized (
    -- Hasta cinco nombres; si hay más, cuatro y el resto junto. Los días de la
    -- semana van todos.
    select ranked.part, case when v_split = 'weekday' or ranked.many <= 5 or ranked.n <= 4 then ranked.n else 5 end as n,
           case when v_split = 'weekday' then public.business_cut_time_label_internal(v_split, ranked.part, false)
                when ranked.many <= 5 or ranked.n <= 4 then ranked.label else 'Otros' end as label,
           case when v_split = 'weekday' or ranked.many <= 5 or ranked.n <= 4 then ranked.part else '~' end as key, ranked.value
      from ranked
  ), open_hours as materialized (
    -- Las horas en que de verdad pasa algo: un pedido de madrugada no estira el
    -- gráfico, se cuenta aparte.
    select percentile_disc(0.02) within group (order by one.hour)::integer as lo, percentile_disc(0.98) within group (order by one.hour)::integer as hi
      from (select distinct fact.id, fact.bucket as hour from fact where v_by = 'hour' and fact.is_now and fact.bucket <> '-') one
  ), slot as materialized (
    select to_char(one, case v_by when 'month' then 'YYYY-MM' else 'YYYY-MM-DD' end) as key,
           one::date < v_from or (one + v_step)::date - 1 > v_to or v_by = 'day' and one::date = v_today as partial
      from generate_series(date_trunc(case when v_by_time then v_by else 'day' end, v_from::timestamp), v_to::timestamp, v_step) one
     where v_by_time
    union all
    select one::text, null from generate_series(1, 7) one
     where v_by = 'weekday' and exists (select 1 from grouped) and (one < 7 or exists (select 1 from grouped where grouped.key = '7' and grouped.many > 0))
    union all
    select lpad(one::text, 2, '0'), null from open_hours cross join lateral generate_series(open_hours.lo, open_hours.hi) one where v_by = 'hour'
  ), listed as materialized (
    -- Por fecha salen todos los días, también los que no tuvieron nada.
    select slot.key, public.business_cut_time_label_internal(v_by, slot.key, v_years) as label, slot.partial,
           coalesce(grouped.value, 0) as value, coalesce(grouped.many, 0) as many, coalesce(grouped.before, 0) as before,
           row_number() over (order by slot.key) as n
      from slot left join grouped on grouped.key = slot.key
    union all
    select grouped.key, grouped.label, null, grouped.value, grouped.many, grouped.before,
           row_number() over (order by grouped.value desc, grouped.label)
      from grouped where not v_ordered and (grouped.many > 0 or grouped.before <> 0)
  ), document as materialized (
    select fact.kind, fact.id, max(fact.title) as title, max(fact.detail) as detail, max(fact.at) as at,
           case when p_measure not in ('jobs', 'delivered') then sum(fact.amount) end as value,
           row_number() over (order by max(fact.at) desc, max(fact.title) desc) as n
      from fact where v_by = 'record' and fact.is_now group by fact.kind, fact.id
  ), named as materialized (
    select wanted.n, wanted.by, coalesce(one.key, wanted.key) as key, one.key is not null as found,
           coalesce(case when one.many > 1 then wanted.key end, one.label,
             case when wanted.by = 'hour' and one.key = '-' then 'Sin hora' when one.key is not null then public.business_cut_time_label_internal(wanted.by, one.key, false) end, wanted.key) as label
      from wanted
      left join lateral (select min(chosen.key) as key, min(chosen.label) as label, count(*) as many from chosen where chosen.n = wanted.n) one on true
  )
  select jsonb_build_object(
      'measure', p_measure, 'by', v_by, 'split', v_split, 'start', to_char(v_from, 'YYYY-MM-DD'), 'end', to_char(v_to, 'YYYY-MM-DD'), 'today', to_char(v_today, 'YYYY-MM-DD'),
      'compare', coalesce(p_compare, 'none'),
      'previousStart', to_char(v_before_from, 'YYYY-MM-DD'), 'previousEnd', to_char(v_before_to, 'YYYY-MM-DD'),
      'previousPeriod', case when v_before_from is not null then public.business_cut_period_internal(v_before_from, v_before_to, v_today) end,
      'filters', coalesce((select jsonb_agg(jsonb_build_object('by', named.by, 'key', case when named.label = wanted.key then wanted.key else named.key end, 'label', named.label, 'found', named.found) order by named.n)
                             from named join wanted on wanted.n = named.n), '[]'::jsonb),
      'total', (select case when v_counts then count(distinct fact.id) else round(coalesce(sum(fact.amount), 0), v_digits) end from fact where fact.is_now),
      'previousTotal', case when v_before_from is not null then (
        select case when v_counts then count(distinct fact.id) else round(coalesce(sum(fact.amount), 0), v_digits) end from fact where fact.is_before) end,
      'count', (select count(distinct fact.id) from fact where fact.is_now),
      'series', coalesce((select jsonb_agg(jsonb_build_object('key', one.key, 'label', one.label, 'value', round(one.value, v_digits)) order by one.n)
                            from (select serie.n, min(serie.key) as key, min(serie.label) as label, sum(serie.value) as value from serie group by serie.n) one), '[]'::jsonb),
      'rows', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', listed.key, 'label', listed.label, 'value', round(listed.value, v_digits), 'count', listed.many,
                 'previous', case when v_before_from is not null then round(listed.before, v_digits) end,
                 'partial', nullif(listed.partial, false), 'opens', listed.many > 0,
                 'parts', case when v_split is not null then (
                   select jsonb_agg(round(coalesce(one.value, 0), v_digits) order by one.n)
                     from (select serie.n, sum(cell.value) as value from serie left join cell on cell.part = serie.part and cell.key = listed.key group by serie.n) one) end)) order by listed.n)
          from listed where v_ordered or listed.n <= v_limit), '[]'::jsonb),
      'restGroups', (select count(*) from listed where not v_ordered and listed.n > v_limit) + (select count(*) from document where document.n > v_limit),
      'restValue', round(coalesce((select sum(listed.value) from listed where not v_ordered and listed.n > v_limit), 0)
                    + coalesce((select sum(document.value) from document where document.n > v_limit), 0)
                    + coalesce((select sum(grouped.value) from grouped where v_by = 'hour' and not exists (select 1 from slot where slot.key = grouped.key)), 0), v_digits),
      'records', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', document.kind, 'id', document.id, 'title', document.title, 'detail', nullif(document.detail, ''),
                 'at', to_char(document.at, 'YYYY-MM-DD"T"HH24:MI'), 'value', round(document.value, v_digits))) order by document.n)
          from document where document.n <= v_limit), '[]'::jsonb),
      'next', case when v_by = 'record' then '[]'::jsonb else public.business_cut_choices_internal('next', p_measure, v_by, p_filters, v_to - v_from + 1) end)
    into v_result;
  return v_result;
end;
$$;

comment on function public.business_cut_internal(uuid, text, text, text, date, date, jsonb, text, integer, timestamptz) is
  'El negocio cortado por lo que sea: una medida por una dimensión (y otra más si sirve), en unas fechas, con filtros y contra el período anterior; con by=record, los documentos que hay detrás. Sólo lee.';

-- El resultado por mes, un mes en partes, de qué está hecha una parte, o los
-- movimientos de una cuenta.
create or replace function public.business_result_cut_internal(
  p_tenant_id uuid, p_by text, p_from date, p_to date, p_filters jsonb, p_limit integer, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_months jsonb := public.business_result_internal(p_tenant_id, 6, p_now)->'months';
  v_first text := to_char(p_from, 'YYYY-MM');
  v_last text := to_char(p_to, 'YYYY-MM');
  v_filters jsonb := case when jsonb_typeof(p_filters) = 'array' then p_filters else '[]'::jsonb end;
  v_part text := (select one->>'key' from jsonb_array_elements(v_filters) one where one->>'by' = 'part' limit 1);
  v_account uuid := (select case when one->>'key' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (one->>'key')::uuid end
                       from jsonb_array_elements(v_filters) one where one->>'by' = 'account' limit 1);
  v_limit integer := least(greatest(coalesce(p_limit, 12), 1), 62);
  v_month jsonb;
  v_starts date;
  v_ends date;
  v_rows jsonb;
  v_inner jsonb;
  v_total numeric;
  v_base jsonb;
  v_name text;
begin
  -- El último mes del tramo: las partes son de un mes.
  select one into v_month from jsonb_array_elements(v_months) one where one->>'month' between v_first and v_last order by one->>'month' desc limit 1;
  v_starts := to_date((v_month->>'month') || '-01', 'YYYY-MM-DD');
  v_ends := (v_month->>'through')::date;
  v_base := jsonb_build_object('measure', 'result', 'by', p_by, 'split', null, 'today', to_char(v_today, 'YYYY-MM-DD'), 'compare', 'none',
    'start', to_char(coalesce(v_starts, p_from), 'YYYY-MM-DD'), 'end', to_char(coalesce(v_ends, least(p_to, v_today)), 'YYYY-MM-DD'),
    'previousStart', null, 'previousEnd', null, 'previousPeriod', null, 'previousTotal', null, 'filters', '[]'::jsonb, 'series', '[]'::jsonb,
    'rows', '[]'::jsonb, 'total', 0, 'count', 0, 'restGroups', 0, 'restValue', 0, 'records', '[]'::jsonb, 'next', '[]'::jsonb);

  if p_by = 'month' then
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', one->>'month', 'label', public.business_cut_time_label_internal('month', one->>'month', false),
             'value', (one->>'result')::numeric, 'count', 1, 'opens', true,
             'partial', nullif((one->>'partial')::boolean, false),
             'estimated', nullif(one->>'rentSource' <> 'booked' or one->>'wagesSource' <> 'booked', false))) order by one->>'month'), '[]'::jsonb),
           coalesce(sum((one->>'result')::numeric), 0), to_date(min(one->>'month') || '-01', 'YYYY-MM-DD')
      into v_rows, v_total, v_starts
      from jsonb_array_elements(v_months) one where one->>'month' between v_first and v_last;
    return v_base || jsonb_build_object('start', to_char(coalesce(v_starts, p_from), 'YYYY-MM-DD'), 'rows', v_rows, 'total', v_total, 'count', jsonb_array_length(v_rows),
      'next', public.business_cut_choices_internal('next', 'result', 'month', '[]'::jsonb, 31));
  end if;
  if v_month is null then
    return v_base;
  end if;

  if p_by = 'part' then
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', part.key, 'label', part.label, 'value', part.value, 'count', 1, 'opens', true, 'estimated', part.guessed)) order by part.n)
      into v_rows
      from (values (1, 'sales', 'Vendido sin IVA', (v_month->>'netSales')::numeric, null::boolean),
                   (2, 'goods', 'Mercadería', -(v_month->>'goodsCost')::numeric, null),
                   (3, 'wages', 'Sueldos', -(v_month->>'wages')::numeric, nullif(v_month->>'wagesSource' = 'estimated', false)),
                   (4, 'rent', 'Arriendo', -(v_month->>'rent')::numeric, nullif(v_month->>'rentSource' = 'estimated', false)),
                   (5, 'other', 'Otros gastos', -(v_month->>'otherExpenses')::numeric, null)) part(n, key, label, value, guessed)
     where part.value <> 0 or part.key = 'sales';
    return v_base || jsonb_build_object('rows', v_rows, 'total', (v_month->>'result')::numeric, 'count', jsonb_array_length(v_rows),
      'partial', (v_month->>'partial')::boolean, 'next', public.business_cut_choices_internal('next', 'result', 'part', '[]'::jsonb, 31));
  end if;

  if v_part is null or v_part not in ('sales', 'goods', 'wages', 'rent', 'other') then
    raise exception 'business_cut_invalid' using errcode = '22023';
  end if;
  v_name := case v_part when 'sales' then 'Vendido sin IVA' when 'goods' then 'Mercadería' when 'wages' then 'Sueldos' when 'rent' then 'Arriendo' else 'Otros gastos' end;
  v_base := v_base || jsonb_build_object('filters', jsonb_build_array(jsonb_build_object('by', 'part', 'key', v_part, 'label', v_name, 'found', true)));

  if p_by = 'record' then
    -- Los movimientos de la cuenta; el que nació de un gasto abre ese gasto.
    select v_base || jsonb_build_object(
        'filters', v_base->'filters' || jsonb_build_array(jsonb_build_object('by', 'account', 'key', v_account, 'label', coalesce(max(one.account_name), v_name), 'found', count(*) > 0)),
        'total', coalesce(sum(one.value), 0), 'count', count(*),
        'restGroups', count(*) filter (where one.n > v_limit), 'restValue', coalesce(sum(one.value) filter (where one.n > v_limit), 0),
        'records', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', one.kind, 'id', one.id, 'title', one.title, 'detail', one.detail,
          'at', to_char(one.on_day, 'YYYY-MM-DD'), 'value', one.value)) order by one.n) filter (where one.n <= v_limit), '[]'::jsonb))
      into v_inner
      from (select case when expense.id is null then 'journal_entry' else 'expense' end as kind, coalesce(expense.id, entry.id) as id, account.name as account_name,
                   coalesce(nullif(btrim(expense.supplier_name), ''), account.name) as title,
                   public.assistant_truncate_utf8_internal_v1(coalesce(nullif(btrim(expense.notes), ''), nullif(btrim(entry.description), '')), 160) as detail,
                   entry.entry_date as on_day, round(sum(coalesce(posting.debit_amount, 0) - coalesce(posting.credit_amount, 0))) as value,
                   row_number() over (order by entry.entry_date desc, entry.id) as n
              from public.journal_lines posting
              join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
              join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
              left join public.expenses expense on expense.tenant_id = posting.tenant_id and entry.source_module = 'expenses' and expense.expense_number = entry.source_reference
             where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and posting.account_id = v_account
               and entry.entry_date between v_starts and v_ends
             group by entry.id, entry.entry_date, entry.description, expense.id, expense.supplier_name, expense.notes, account.name) one;
    return v_inner;
  end if;

  -- El detalle de una parte, en positivo.
  if v_part in ('sales', 'goods') then
    v_inner := public.business_cut_internal(p_tenant_id, case v_part when 'sales' then 'net' else 'goods' end, 'category', null, v_starts, v_ends, '[]'::jsonb, 'none', v_limit, p_now);
    -- Lo que está en los libros y no en una venta: un flete, un insumo cargado al
    -- comprarlo, o al revés. Con esa fila, lo de adentro suma lo de afuera (menos
    -- de diez pesos es redondeo).
    v_total := (v_month->>case v_part when 'sales' then 'netSales' else 'goodsCost' end)::numeric - (v_inner->>'total')::numeric;
    if abs(v_total) >= 10 then
      v_inner := jsonb_set(v_inner, '{rows}', v_inner->'rows' || jsonb_build_array(jsonb_build_object('key', 'books',
        'label', case v_part when 'sales' then 'Ajustes de los libros' else 'Compras directas y ajustes' end, 'value', v_total, 'count', 1, 'opens', false)));
    end if;
  elsif v_part = 'wages' and v_month->>'wagesSource' = 'estimated' then
    v_inner := public.business_cut_internal(p_tenant_id, 'wages', 'person', null, v_starts, v_ends, '[]'::jsonb, 'none', v_limit, p_now);
  elsif v_part = 'rent' and (v_month->>'rentSource' = 'estimated' or (v_month->>'partial')::boolean) then
    -- El mes que va corriendo lleva el arriendo de sus días, no el mes entero.
    v_inner := jsonb_build_object('rows', jsonb_build_array(jsonb_build_object('key', 'rent', 'label',
      case when v_month->>'rentSource' = 'estimated' then 'Según el último arriendo anotado' else 'Lo que va del mes' end, 'value', (v_month->>'rent')::numeric, 'count', 1, 'opens', false)));
  else
    select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('key', one.key, 'label', one.label, 'value', one.value, 'count', one.many, 'opens', true, 'kind', 'account') order by one.value desc, one.label), '[]'::jsonb))
      into v_inner
      from (select account.id::text as key, public.assistant_truncate_utf8_internal_v1(account.name, 90) as label,
                   round(sum(coalesce(posting.debit_amount, 0) - coalesce(posting.credit_amount, 0))) as value, count(distinct entry.id) as many
              from public.journal_lines posting
              join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
              join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
             where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and account.type in ('income', 'expense')
               and entry.entry_date between v_starts and v_ends
               and case v_part when 'rent' then account.code like '6201%'
                               when 'wages' then account.code like '6101%' or account.code like '6102%' or account.code like '6104%'
                               else coalesce(account.category, '') not in ('operatingIncome', 'costOfGoodsSold') and account.code not in ('4203', '6198')
                                    and account.code not like '6201%' and account.code not like '6101%' and account.code not like '6102%' and account.code not like '6104%' end
             group by account.id, account.name) one
     where one.value <> 0;
  end if;
  return v_base || jsonb_build_object(
    'rows', v_inner->'rows', 'restGroups', coalesce((v_inner->>'restGroups')::integer, 0), 'restValue', coalesce((v_inner->>'restValue')::numeric, 0),
    'total', case v_part when 'sales' then (v_month->>'netSales')::numeric when 'goods' then (v_month->>'goodsCost')::numeric
      when 'wages' then (v_month->>'wages')::numeric when 'rent' then (v_month->>'rent')::numeric else (v_month->>'otherExpenses')::numeric end,
    'count', jsonb_array_length(v_inner->'rows'),
    'next', public.business_cut_choices_internal('next', 'result', 'detail', v_base->'filters', 31));
end;
$$;

comment on function public.business_result_cut_internal(uuid, text, date, date, jsonb, integer, timestamptz) is
  'El resultado del negocio por mes, en qué partes se divide un mes, de qué está hecha cada parte y los movimientos de una cuenta. Sólo lee.';

-- Qué permiso pide cada medida.
create or replace function public.business_cut_capability_internal(p_measure text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_measure in ('sold', 'net', 'units', 'tickets', 'collected') then 'ai.read.sales'
    when p_measure = 'bought' then 'ai.read.purchases'
    when p_measure in ('jobs', 'delivered') then 'ai.read.operational'
    when p_measure in ('margin', 'goods', 'spent', 'hours', 'wages', 'result') then 'ai.read.accounting'
  end
$$;

-- Cómo se llama un corte, en qué se mide y de qué otras formas se mira: lo que
-- la pantalla escribe sin inventar nada.
create or replace function public.business_cut_dressed_internal(p_cut jsonb, p_capabilities jsonb)
returns jsonb
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with cut as (
    select p_cut->>'measure' as measure, (p_cut->>'start')::date as starts, (p_cut->>'end')::date as ends, (p_cut->>'today')::date as today,
           date_trunc('month', (p_cut->>'today')::date)::date as month
  )
  select p_cut || jsonb_build_object(
      'measureLabel', public.business_cut_word_internal('measure', cut.measure, cut.measure),
      'byLabel', concat_ws(' y ', public.business_cut_word_internal('by', p_cut->>'by', cut.measure), public.business_cut_word_internal('by', p_cut->>'split', cut.measure)),
      'period', public.business_cut_period_internal(cut.starts, cut.ends, cut.today),
      'unit', case when cut.measure in ('tickets', 'jobs', 'delivered') then 'count' when cut.measure = 'units' then 'units' when cut.measure = 'hours' then 'hours' else 'clp' end,
      'recordUnit', case when cut.measure in ('jobs', 'delivered') then 'none' when cut.measure in ('units', 'hours') then cut.measure else 'clp' end,
      'views', public.business_cut_choices_internal('views', cut.measure, p_cut->>'by', p_cut->'filters', cut.ends - cut.starts + 1),
      'measures', coalesce((
        select jsonb_agg(jsonb_build_object('key', one.measure, 'label', public.business_cut_word_internal('measure', one.measure, one.measure)) order by one.n)
          from unnest(case when cut.measure in ('sold', 'net', 'units', 'tickets', 'margin', 'goods', 'collected') then array['sold', 'collected', 'margin', 'units', 'tickets']
                           when cut.measure in ('jobs', 'delivered') then array['jobs', 'delivered']
                           when cut.measure in ('hours', 'wages') then array['hours', 'wages'] end) with ordinality one(measure, n)
         where p_capabilities ? public.business_cut_capability_internal(one.measure)
           and (p_cut->>'by') = any (public.business_cut_dimensions_internal(one.measure))
           and not exists (select 1 from jsonb_array_elements(p_cut->'filters') used where not (used->>'by') = any (public.business_cut_dimensions_internal(one.measure)))), '[]'::jsonb),
      'periods', case when cut.measure = 'result' then '[]'::jsonb else (
        select jsonb_agg(jsonb_build_object('label', one.label, 'start', to_char(one.starts, 'YYYY-MM-DD'), 'end', to_char(one.ends, 'YYYY-MM-DD')) order by one.n)
          from (values (1, 'Este mes', cut.month, cut.today),
                       (2, 'Mes pasado', (cut.month - interval '1 month')::date, cut.month - 1),
                       (3, 'Últimos 3 meses', (cut.month - interval '2 months')::date, cut.today),
                       (4, 'Últimos 6 meses', (cut.month - interval '5 months')::date, cut.today),
                       (5, 'Últimos 12 meses', (cut.month - interval '11 months')::date, cut.today)) one(n, label, starts, ends)) end)
    from cut
$$;

-- Lo que lee la app al tocar un gráfico: con el permiso de quien lo toca. Con
-- `into` abre una fila del corte que trae; con `then` elige por dónde cortarla.
create or replace function public.business_cut_v1(p_cut jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '6000ms'
as $$
declare
  v_cut jsonb := p_cut - 'tabs';
  v_days integer;
  v_capability text;
  v_authority record;
begin
  if p_cut is null or jsonb_typeof(p_cut) <> 'object' or pg_column_size(p_cut) > 4000
     or coalesce(p_cut->>'start', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(p_cut->>'end', '') !~ '^\d{4}-\d{2}-\d{2}$' then
    raise exception 'business_cut_invalid' using errcode = '22023';
  end if;
  if jsonb_typeof(p_cut->'into') = 'object' then
    v_cut := public.business_cut_into_internal(p_cut, p_cut->'into', p_cut->>'then');
  end if;
  v_capability := public.business_cut_capability_internal(v_cut->>'measure');
  if v_capability is null then
    raise exception 'business_cut_invalid' using errcode = '22023';
  end if;
  -- Quien cambia la medida o las fechas no elige de nuevo lo demás: la segunda
  -- división que ya no calza se suelta, y un solo mes se mira por día.
  v_days := (v_cut->>'end')::date - (v_cut->>'start')::date + 1;
  if not coalesce(v_cut->>'split' = any (public.business_cut_dimensions_internal(v_cut->>'measure')), false)
     or v_cut->>'measure' = 'tickets' and v_cut->>'split' in ('group', 'category', 'subcategory', 'product') then
    v_cut := v_cut - 'split';
  end if;
  if v_cut->>'measure' <> 'result' and (v_cut->>'by' = 'month' and v_days <= 31 or v_cut->>'by' = 'week' and v_days <= 14) then
    v_cut := v_cut || jsonb_build_object('by', 'day');
  end if;
  select authority.tenant_id, authority.capabilities into strict v_authority
    from public.assistant_require_capability_internal_v1(v_capability) authority;
  return public.business_cut_dressed_internal(
    public.business_cut_internal(v_authority.tenant_id, v_cut->>'measure', v_cut->>'by', v_cut->>'split', (v_cut->>'start')::date, (v_cut->>'end')::date,
      v_cut->'filters', v_cut->>'compare', (p_cut->>'limit')::integer, statement_timestamp()), v_authority.capabilities)
    || jsonb_build_object('tabs', coalesce(v_cut->'tabs', '[]'::jsonb));
end;
$$;

comment on function public.business_cut_v1(jsonb) is
  'Un corte del negocio para la app: lo que hay detrás de una barra, u otra forma de mirarla, con el permiso de quien la toca.';

-- Lo mismo para el asistente. El sobre trae un solo elemento, el corte entero:
-- el gateway le da al modelo las filas y deja el corte para dibujarlo.
create or replace function public.assistant_cut_business_v1(
  p_measure text, p_by text, p_split text, p_start text, p_end text, p_filters jsonb, p_compare text, p_limit integer)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '6000ms'
as $$
declare
  v_authority record;
  v_cut jsonb;
begin
  if public.business_cut_capability_internal(p_measure) is null or p_limit is null or p_limit not between 1 and 24
     or coalesce(p_start, '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(p_end, '') !~ '^\d{4}-\d{2}-\d{2}$'
     or (p_filters is not null and (jsonb_typeof(p_filters) <> 'array' or jsonb_array_length(p_filters) > 3)) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  select authority.tenant_id, authority.capabilities into strict v_authority
    from public.assistant_require_capability_internal_v1(public.business_cut_capability_internal(p_measure)) authority;
  v_cut := public.business_cut_dressed_internal(
    public.business_cut_internal(v_authority.tenant_id, p_measure, p_by, p_split, p_start::date, p_end::date, coalesce(p_filters, '[]'::jsonb),
      p_compare, p_limit, statement_timestamp()), v_authority.capabilities);
  return public.assistant_tool_envelope_internal_v1(v_authority.tenant_id, jsonb_build_array(v_cut), false);
end;
$$;

comment on function public.assistant_cut_business_v1(text, text, text, text, text, jsonb, text, integer) is
  'Un corte del negocio para el asistente: las filas para pensar y el corte entero para dibujarlo.';

-- Los recibos: una herramienta nueva (cuerpo de 20261217070000).
CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('list_today', 'read', 'allowed', 20),
    ('list_stock_needs', 'read', 'allowed', 20),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_business_result', 'read', 'allowed', 6),
    ('cut_business', 'read', 'allowed', 62),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

revoke all on function public.business_cut_time_label_internal(text, text, boolean) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_period_internal(date, date, date) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_word_internal(text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_dimensions_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_choices_internal(text, text, text, jsonb, integer) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_into_internal(jsonb, jsonb, text) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_capability_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_dressed_internal(jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_internal(uuid, text, text, text, date, date, jsonb, text, integer, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.business_result_cut_internal(uuid, text, date, date, jsonb, integer, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.business_cut_v1(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.assistant_cut_business_v1(text, text, text, text, text, jsonb, text, integer) from public, anon, authenticated, service_role;
revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.business_cut_v1(jsonb) to authenticated;
grant execute on function public.assistant_cut_business_v1(text, text, text, text, text, jsonb, text, integer) to authenticated;

commit;
