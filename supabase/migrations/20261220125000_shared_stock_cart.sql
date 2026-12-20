-- La propuesta sigue viva en stock_needs_now_internal. Sólo se escribe una
-- decisión o una solicitud efectivamente iniciada. Una cantidad es siempre
-- el total de unidades de taller, nunca un incremento enviado por el cliente.
begin;
set local lock_timeout = '5s';

create table public.stock_cart_lines (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  line_key text not null,
  revision integer not null check (revision > 0),
  kind text not null check (kind in ('need','job','product','listing')),
  supplier_id uuid,
  need_key text,
  product_id uuid,
  job_part_id uuid,
  quantity integer not null check (quantity between 0 and 100000),
  listing jsonb,
  actor_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  ask_id uuid,
  paid_order_ref text,
  ordered_on date,
  superseded boolean not null default false,
  check (kind = 'need' or supplier_id is not null),
  check (kind <> 'product' or product_id is not null),
  check (kind <> 'need' or need_key is not null),
  check ((kind = 'job') = (job_part_id is not null)),
  check ((kind = 'listing') = (listing is not null)),
  check (listing is null or (jsonb_typeof(listing) = 'object' and octet_length(listing::text) <= 65536)),
  check (paid_order_ref is null or (ask_id is not null and ordered_on is not null and kind = 'listing'))
);
comment on table public.stock_cart_lines is
  'Decisiones del equipo por necesidad, repuesto de trabajo, producto o variante de una publicación. No es inventario ni una compra contable.';
comment on column public.stock_cart_lines.quantity is
  'Total en unidades de inventario. Cero recuerda que el equipo lo sacó. Las sugerencias automáticas no se copian.';
comment on column public.stock_cart_lines.revision is
  'Versión de la decisión. Sólo se cambia el total que se leyó. Un conflicto requiere volver a elegir.';
comment on column public.stock_cart_lines.listing is
  'Página y variante observadas, precio por paquete, envío, fechas y datos citados. Una lectura no confirma una especificación del catálogo.';
comment on column public.stock_cart_lines.ask_id is
  'Vínculo al pedido. El texto preparado en un chat sólo sale del carro al enviarse.';
comment on column public.stock_cart_lines.paid_order_ref is
  'Número leído del pedido pagado de la variante. Identifica la misma compra en lecturas posteriores.';
create unique index stock_cart_current on public.stock_cart_lines(tenant_id, line_key) where not superseded;
create unique index stock_cart_ask on public.stock_cart_lines(tenant_id, ask_id) where ask_id is not null;
create unique index stock_cart_paid on public.stock_cart_lines
  (tenant_id, paid_order_ref, (listing->>'item_id'), (listing->>'variant_key')) where paid_order_ref is not null;
alter table public.stock_cart_lines enable row level security;
revoke all on public.stock_cart_lines from public, anon, authenticated, service_role;

-- La notificación privada contiene sólo el id. La relectura exige pertenecer
-- al equipo. Los costos y la publicación no se difunden por el canal.
create trigger table_changes_broadcast_insert after insert on public.stock_cart_lines
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.stock_cart_lines
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

-- La restauración de un trabajo conserva la compra actual. Se añade una
-- decisión explícita a la política del taller, sin copiar el resto del catálogo.
do $policy$
declare
  original text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := $a$'stock_supplier_cycles', 'stock_events'$a$;
begin
  if position(anchor in original) = 0 then raise exception 'Revisar la política de compras'; end if;
  execute replace(original, anchor, anchor || ', ''stock_cart_lines''');
end
$policy$;

-- Se puede encargar una necesidad sin que exista todavía la ficha elegida.
-- No se rellena product_id con una de las marcas por conjetura.
alter table public.stock_need_asks alter column product_id drop not null;
alter table public.stock_need_asks add column paid_order_ref text;
comment on column public.stock_need_asks.paid_order_ref is
  'Referencia externa del pedido pagado. Sólo la misma compra puede sustituir esta espera.';
alter table public.stock_need_asks drop constraint stock_need_asks_quantity;
alter table public.stock_need_asks add constraint stock_need_asks_quantity check (
  quantity between 1 and case when paid_order_ref is not null then 100000 else 500 end);

create function public.stock_cart_ali_internal(p_website text,p_name text)
returns boolean language sql immutable set search_path=pg_catalog as $$
  select coalesce(btrim(p_website),'') ~* '^(https?://)?([a-z0-9-]+\.)*aliexpress\.(com|cl|es|us|ru)(/|$)'
      or coalesce(btrim(p_name),'') ~* '^ali ?express( |$)'
$$;

create function public.stock_cart_suppliers_internal(p_tenant uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog,public,pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,
      'ali',public.stock_cart_ali_internal(s.website,s.name)) order by s.name,s.id),'[]'::jsonb)
    from public.suppliers s where s.tenant_id=p_tenant and s.is_active
$$;

-- El dominio de EE. UU. suma 2^51 al número de la publicación. Limitar
-- esta equivalencia a los originales de 16 dígitos 1005… observados.
-- La URL se conserva para abrir la tienda y el historial no se reescribe.
create function public.stock_cart_item_internal(p_id text)
returns text language plpgsql immutable strict set search_path=pg_catalog as $$
declare
  original text;
begin
  if p_id ~ '^[0-9]{16}$' then
    original := (p_id::bigint - 2251799813685248)::text;
    if original ~ '^1005[0-9]{12}$' then return original; end if;
  end if;
  return p_id;
end
$$;

-- Clave de la intención, independiente de la descripción y del precio.
-- Una sustitución de la ficha elegida sigue siendo la misma necesidad.
create function public.stock_cart_key_internal(l jsonb)
returns text language sql immutable set search_path=pg_catalog as $$
  select case l->>'kind'
    when 'need' then 'need:'||(l->>'need_key')
    when 'product' then 'product:'||(l->>'supplier_id')::uuid||':'||(l->>'product_id')::uuid
    when 'job' then 'job:'||(l->>'job_part_id')::uuid
    when 'listing' then 'listing:'||(l->>'supplier_id')::uuid||':'||public.stock_cart_item_internal(l#>>'{listing,item_id}')||':'||lower(l#>>'{listing,variant_key}')
  end
$$;

create function public.stock_cart_open_internal(p_tenant uuid)
returns setof public.stock_cart_lines language sql stable security definer set search_path=pg_catalog,public,pg_temp as $$
  select c.* from public.stock_cart_lines c
    left join public.stock_need_asks a on a.tenant_id=c.tenant_id and a.id=c.ask_id
   where c.tenant_id=p_tenant and not c.superseded and c.paid_order_ref is null
     and (c.ask_id is null or a.cancelled_at is not null or
          (a.conversation_id is not null and not public.stock_need_ask_sent_internal(a.tenant_id,a.conversation_id,a.asked_at)))
$$;

create function public.stock_cart_rows_internal(p_tenant uuid)
returns table(id uuid,line_key text,data jsonb)
language sql stable security definer set search_path=pg_catalog,public,pg_temp as $$
  select c.id,c.line_key,jsonb_strip_nulls(jsonb_build_object(
    'id',c.id,'revision',c.revision,'kind',c.kind,'supplier_id',c.supplier_id,'supplier',s.name,
    'need_key',c.need_key,'product_id',c.product_id,'job_part_id',c.job_part_id,
    'quantity',c.quantity,'actor_id',c.actor_id,'updated_at',c.updated_at,
    'actor',coalesce(nullif(btrim(e.first_name),''),'Equipo'),
    'pending_chat_id',case when a.cancelled_at is null then a.conversation_id end,
    'listing',c.listing,
    'buy',case when p.id is not null then jsonb_build_object(
      'product_id',p.id,'name',p.name,'sku',p.sku,'price',p.price,
      'cost',coalesce(case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost),
      'bought_on',case when m.supplier_id=c.supplier_id then m.bought_on end,
      'stock',coalesce(p.stock_quantity,p.inventory_qty,0),
      'image_url',coalesce(nullif(p.image_url_optimized,''),p.image_url),
      'supplier_id',c.supplier_id,'supplier',s.name) end))
    from public.stock_cart_open_internal(p_tenant) c
    left join public.stock_need_asks a on a.id=c.ask_id and a.tenant_id=c.tenant_id
    left join public.suppliers s on s.id=c.supplier_id and s.tenant_id=c.tenant_id
    left join public.products p on p.id=c.product_id and p.tenant_id=c.tenant_id
    left join public.stock_need_products m on m.product_id=p.id and m.tenant_id=c.tenant_id
    left join public.user_profiles u on u.user_id=c.actor_id and u.tenant_id=c.tenant_id
    left join public.employees e on e.id=u.employee_id and e.tenant_id=c.tenant_id
$$;

-- Un único cerrojo transaccional por taller para las escrituras cortas.
-- La revisión observada se comprueba dentro del cerrojo, incluso al crear.
create function public.stock_cart_save_v1(p_line jsonb,p_revision integer default 0)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  k text := public.stock_cart_key_internal(p_line);
  kind_in text := p_line->>'kind';
  n text := nullif(p_line->>'need_key','');
  supplier uuid := (p_line->>'supplier_id')::uuid;
  product uuid := (p_line->>'product_id')::uuid;
  part uuid := (p_line->>'job_part_id')::uuid;
  listing_in jsonb := nullif(p_line->'listing','null'::jsonb);
  qty int := (p_line->>'quantity')::int;
  prior public.stock_cart_lines;
  current_line jsonb;
  member text;
  saved uuid;
begin
  if kind_in='listing' and listing_in->>'item_id' is not null then
    listing_in := jsonb_set(listing_in,'{item_id}',to_jsonb(public.stock_cart_item_internal(listing_in->>'item_id')));
  end if;
  if k is null or length(k) > 600 or p_revision is null or p_revision < 0
     or qty is null or qty not between 0 and (case when kind_in='listing' then 100000 else 500 end)
     or (kind_in='listing') <> (listing_in is not null) or (kind_in='job') <> (part is not null)
     or (supplier is null and kind_in <> 'need') then
    raise exception 'stock_cart_invalid' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('stock-cart:'||t,0));
  select c.* into prior from public.stock_cart_lines c
   where c.tenant_id=t and c.line_key=k and not c.superseded for update;
  if found then
    select r.data into current_line from public.stock_cart_rows_internal(t) r where r.id=prior.id;
  end if;
  if coalesce((current_line->>'revision')::int,0) <> p_revision then
    return jsonb_build_object('ok',false,'line',current_line);
  end if;

  if qty=0 and current_line is not null then
    -- Quitar sigue siendo posible si entretanto se archivó la ficha.
    supplier := prior.supplier_id;
    product := prior.product_id;
    n := prior.need_key;
    listing_in := prior.listing;
  else
    if supplier is not null and not exists (
      select from public.suppliers s where s.id=supplier and s.tenant_id=t and s.is_active
    ) then raise exception 'stock_supplier_unknown' using errcode='22023'; end if;
    if product is not null then
      select m.need_key into member from public.products p
        left join public.stock_need_products m on m.tenant_id=t and m.product_id=p.id
       where p.tenant_id=t and p.id=product and p.is_active and not coalesce(p.is_service,false)
         and p.merged_into_product_id is null;
      if not found then raise exception 'stock_product_unknown' using errcode='22023'; end if;
      if kind_in='need' and n is distinct from member then
        raise exception 'stock_cart_product_mismatch' using errcode='22023';
      end if;
      if kind_in in ('product','job') then n := member; end if;
      if kind_in='listing' then n := coalesce(n,member); end if;
    end if;
    if n is not null and not exists (select from public.stock_needs s where s.tenant_id=t and s.need_key=n) then
      raise exception 'stock_need_unknown' using errcode='22023';
    end if;
    if part is not null and not exists (
      select from public.supply_needs s where s.tenant_id=t and s.id=part and s.product_id=product
    ) then raise exception 'stock_job_part_unknown' using errcode='22023'; end if;
    if listing_in is not null and (
        jsonb_typeof(listing_in) <> 'object' or octet_length(listing_in::text)>65536
        or coalesce(listing_in->>'item_id','') !~ '^[a-zA-Z0-9._-]{1,160}$'
        or length(btrim(coalesce(listing_in->>'variant_key',''))) not between 1 and 240
        or length(btrim(coalesce(listing_in->>'title',''))) not between 1 and 1000
        or coalesce(listing_in->>'url','') !~ '^https://[A-Za-z0-9.-]+/[^[:space:]]+$'
        or (listing_in ? 'pack_size' and listing_in->>'pack_size' is not null
          and ((listing_in->>'pack_size')::integer not between 1 and 100000
            or qty % nullif((listing_in->>'pack_size')::integer,0) <> 0))
        or coalesce((listing_in->>'price')::numeric,0)<0 or coalesce((listing_in->>'shipping')::numeric,0)<0
        or coalesce(listing_in->>'verdict','unknown') not in ('match','unknown','conflict')
        or (listing_in->>'arrives_from')::date > (listing_in->>'arrives_to')::date
        or (listing_in->>'read_at')::timestamptz is null
    ) then raise exception 'stock_cart_listing_invalid' using errcode='22023'; end if;
  end if;

  if current_line is not null then
    -- Un borrador anterior del chat ya no describe la decisión nueva.
    update public.stock_need_asks a set cancelled_at=clock_timestamp()
     where a.tenant_id=t and a.id=prior.ask_id and a.cancelled_at is null and a.conversation_id is not null;
    update public.stock_cart_lines c
       set supplier_id=supplier, need_key=n, product_id=product, quantity=qty, listing=listing_in,
           revision=c.revision+1, actor_id=auth.uid(), updated_at=clock_timestamp(), ask_id=null
     where c.id=prior.id and c.tenant_id=t returning c.id into saved;
  else
    update public.stock_cart_lines c set superseded=true where c.id=prior.id and c.tenant_id=t;
    insert into public.stock_cart_lines(tenant_id,line_key,revision,kind,supplier_id,need_key,product_id,
                                       job_part_id,quantity,listing,actor_id)
    values(t,k,coalesce(prior.revision,0)+1,kind_in,supplier,n,product,part,qty,listing_in,auth.uid())
    returning id into saved;
  end if;
  select r.data into strict current_line from public.stock_cart_rows_internal(t) r where r.id=saved;
  return jsonb_build_object('ok',true,'line',current_line);
end
$$;

create function public.stock_cart_remove_v1(p_lines jsonb)
returns void language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  l jsonb;
begin
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) not between 1 and 500 then
    raise exception 'stock_cart_invalid' using errcode='22023';
  end if;
  for l in select value from jsonb_array_elements(p_lines) loop
    if not (public.stock_cart_save_v1(l||'{"quantity":0}'::jsonb,(l->>'revision')::int)->>'ok')::boolean then
      raise exception 'stock_cart_changed' using errcode='40001';
    end if;
  end loop;
end
$$;

-- Una solicitud por línea conserva la procedencia si coinciden dos productos.
-- El saludo de chat no convierte la solicitud en unidades en tránsito.
create function public.stock_cart_ask_v1(p_supplier_id uuid,p_lines jsonb,p_conversation_id uuid default null)
returns uuid[] language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  l jsonb;
  c public.stock_cart_lines;
  ids uuid[] := '{}';
  pending uuid[] := '{}';
  req uuid;
  result jsonb;
  expected int;
  suggestions jsonb;
  k text;
begin
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) not between 1 and 100
     or not exists (select from public.suppliers s where s.tenant_id=t and s.id=p_supplier_id and s.is_active)
     or (p_conversation_id is not null and not exists (
       select from public.conversations v where v.id=p_conversation_id and v.tenant_id=t))
     or (select count(distinct public.stock_cart_key_internal(x)) from jsonb_array_elements(p_lines) x) <> jsonb_array_length(p_lines)
  then raise exception 'stock_cart_invalid' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended('stock-cart:'||t,0));
  for l in select value from jsonb_array_elements(p_lines) loop
    expected := (l->>'revision')::int;
    k := public.stock_cart_key_internal(l);
    if l->>'kind' not in ('need','product','job') or (l->>'supplier_id')::uuid is distinct from p_supplier_id
       or (l->>'quantity')::int <= 0 or expected is null then
      raise exception 'stock_cart_invalid' using errcode='22023';
    end if;
    select o.* into c from public.stock_cart_open_internal(t) o where o.line_key=k;
    if coalesce(c.revision,0) <> expected then raise exception 'stock_cart_changed' using errcode='40001'; end if;
    if expected=0 then
      -- Una sugerencia no tiene fila. Se valida al convertirla en pedido,
      -- dentro del mismo cerrojo que protege los encargos simultáneos.
      if l->>'kind'='need' and suggestions is null then
        -- Una sola lectura para el grupo. Una ficha agregada aparte o una
        -- variante que calza ya cubren parte de lo sugerido por el cálculo.
        with added as materialized (
          select * from public.stock_cart_open_internal(t) a
           where a.quantity>0 and (a.kind='product' or
             (a.kind='listing' and a.listing->>'verdict'='match' and a.listing->>'pack_size' is not null))
        )
        select coalesce(jsonb_object_agg(n.need_key,n.suggest-coalesce((
                 select sum(a.quantity) from added a
                  where a.need_key=n.need_key or a.product_id=(n.buy->>'product_id')::uuid),0)),'{}')
          into suggestions from public.stock_needs_now_internal(t) n where n.suggest>0;
      end if;
      if (l->>'kind'='need' and (suggestions->>(l->>'need_key'))::int is distinct from (l->>'quantity')::int)
        or (l->>'kind'='job' and exists (
          select from public.stock_cart_lines j join public.stock_need_asks_open_internal(t) a on a.ask_id=j.ask_id
           where j.tenant_id=t and j.line_key=k))
        or l->>'kind'='product' then raise exception 'stock_cart_changed' using errcode='40001'; end if;
      result := public.stock_cart_save_v1(l,0);
      if not (result->>'ok')::bool then raise exception 'stock_cart_changed' using errcode='40001'; end if;
      select x.* into strict c from public.stock_cart_lines x where x.tenant_id=t and x.id=(result#>>'{line,id}')::uuid;
    end if;
    if c.supplier_id is distinct from p_supplier_id or c.quantity is distinct from (l->>'quantity')::int
       or c.product_id is distinct from (l->>'product_id')::uuid then
      raise exception 'stock_cart_changed' using errcode='40001';
    end if;
    pending := array_append(pending,c.id);
  end loop;
  update public.stock_need_asks a set cancelled_at=clock_timestamp()
   where a.tenant_id=t and a.supplier_id=p_supplier_id and a.cancelled_at is null and a.conversation_id is not null
     and not public.stock_need_ask_sent_internal(t,a.conversation_id,a.asked_at);
  for c in select x.* from public.stock_cart_lines x where x.tenant_id=t and x.id=any(pending) loop
    insert into public.stock_need_asks(tenant_id,supplier_id,product_id,need_key,quantity,conversation_id,actor)
    values(t,p_supplier_id,c.product_id,coalesce(c.need_key,'producto:'||c.product_id),c.quantity,p_conversation_id,auth.uid())
    returning id into req;
    update public.stock_cart_lines x set ask_id=req,revision=x.revision+1,updated_at=clock_timestamp()
     where x.tenant_id=t and x.id=c.id;
    ids := array_append(ids,req);
  end loop;
  return ids;
end
$$;

-- La identidad histórica y la medida ofrecida son hechos independientes.
-- Separa las opciones ANTES de clasificar. Los cortes de ancho, los nombres
-- y los códigos de forma pertenecen únicamente a stock_need_internal.
create function public.stock_cart_group_internal(p_title text,p_variant text)
returns jsonb language plpgsql immutable set search_path=pg_catalog,public,pg_temp as $$
declare
  fam text := coalesce(public.stock_need_text_family_internal(p_variant),
                       public.stock_need_text_family_internal(p_title));
  both_text text := public.stock_need_fold_internal(concat_ws(' ',p_variant,p_title));
  origin text;
  literal text;
  txt text;
  wheel_pattern constant text := '\m((?:700|\d{2}(?:\.\d+)?)\s*c?(?:\s*x\s*\d+(?:\.\d+)?(?:\s*[/a-]\s*\d+(?:\.\d+)?)?\s*c?)?)(?=$|[^a-z0-9.])';
  options text[];
  measure text;
  valve_origin text;
  valve text;
  french boolean;
  schrader boolean;
  missing text;
  k text;
  name text;
  category text;
  evidence jsonb;
begin
  -- La variante frecuentemente sólo dice la medida. Estos son indicios de
  -- familia, nunca equivalencias entre marcas ni claves de necesidad.
  if fam is null then
    fam := case
      when both_text ~ '\minner tubes?\M' then 'Cámaras'
      when both_text ~ '\m(tires?|tyres?|cubiertas?)\M' then 'Neumáticos'
      when both_text ~ '\mbrake pads?\M|\m(ds|m[sj])-?\d{2}[a-z]?\M' then 'Pastillas'
      when both_text ~ '\m(presta|schrader|av|fv)\M' and both_text ~ '\d\s*[x×]\s*\d' then 'Cámaras'
    end;
  end if;
  if fam is null then return null; end if;

  foreach origin in array array['variant','title'] loop
    literal := case origin when 'variant' then p_variant else p_title end;
    continue when nullif(btrim(literal),'') is null;
    evidence := jsonb_build_object('source',origin,'quote',literal);
    txt := translate(public.stock_need_fold_internal(literal),'×–—','x--');
    measure := txt;
    if fam in ('Cámaras','Neumáticos') then
      -- Un rango 700x23/28 es UNA medida. No tomar el 28 de ancho por aro,
      -- ni el 48 mm de una válvula. Una lista de aros tampoco es elección.
      select array_agg(distinct m[1]) into options
        from regexp_matches(txt,wheel_pattern,'g') m
       where m[1] ~ 'x' or exists(select from public.stock_need_internal(fam,m[1],null));
      if cardinality(options)>1 then return evidence || jsonb_build_object('family',fam,'ambiguous',true); end if;
      measure := options[1];
      continue when measure is null;
      if fam='Cámaras' then
        -- El clasificador del catálogo supone auto si no dice francesa. En
        -- una publicación externa la ausencia de válvula no es evidencia.
        foreach valve_origin in array array['variant','title'] loop
          valve := case valve_origin when 'variant' then p_variant else p_title end;
          valve := translate(public.stock_need_fold_internal(valve),'×–—','x--');
          -- No tomar de otra opción su válvula. «26 x 1.95 Presta» no
          -- prueba nada de la válvula de la opción elegida «29 x 2.20».
          exit when valve_origin='title' and origin='variant' and exists(
            select from regexp_matches(valve,wheel_pattern,'g') m
             where (m[1] ~ 'x' or exists(select from public.stock_need_internal(fam,m[1],null)))
               and translate(m[1],' c','')<>translate(measure,' c',''));
          french := valve ~ '(?:^|[^a-z])(frances[ao]|presta|v/?f|f/?v|sv)(\M|\d)';
          schrader := valve ~ '(?:^|[^a-z])(auto|schrader|v/?a|a/?v)(\M|\d)';
          if french or schrader then
            if french<>schrader and origin<>valve_origin then
              evidence := evidence || jsonb_build_object('valve_source',valve_origin,
                'valve_quote',case valve_origin when 'variant' then p_variant else p_title end);
            end if;
            exit;
          end if;
        end loop;
        if french=schrader then missing := 'Válvula';
        else measure := measure || case when french then ' presta' else ' auto' end; end if;
      end if;
    elsif fam='Rotores' then
      select array_agg(distinct m[1]) into options
        from regexp_matches(txt,'\m([12]\d{2})(?:\s*mm)?\M','g') m;
      if cardinality(options)>1 then return evidence || jsonb_build_object('family',fam,'ambiguous',true); end if;
      measure := options[1];
      continue when measure is null;
    elsif fam='Luces' then
      txt := replace(replace(txt,'front','delantera'),'rear','trasera');
      if txt ~ 'delanter' and txt ~ 'traser' then return evidence || jsonb_build_object('family',fam,'ambiguous',true); end if;
      -- Los lúmenes no dicen dónde se instala.
      continue when txt !~ 'delanter|traser';
      measure := txt;
    elsif fam='Pastillas' then
      if regexp_count(txt,'\m(ds|m[sj])-?\d{2}[a-z]?\M')>1 then
        return evidence || jsonb_build_object('family',fam,'ambiguous',true);
      end if;
    else
      -- Variantes de color, cantidad, etc. no activan los valores por
      -- omisión de una familia sin una medida que interpretar.
      continue when origin='variant' and txt !~ '\d' and public.stock_need_text_family_internal(txt) is null;
      if regexp_count(txt,'\m\d{1,2}\s*(velocidades|veloc|vel|v|speed|s)\M')>1
         or txt ~ '\m\d{1,2}\s*[/ -]\s*\d{1,2}\s*(velocidades|veloc|vel|v|speed|s)\M' then
        return evidence || jsonb_build_object('family',fam,'ambiguous',true);
      end if;
    end if;
    select g.need_key,g.label,g.family into k,name,category
      from public.stock_need_internal(fam,measure,null) g;
    if k is null then
      -- Una medida explícita fuera del catálogo tampoco autoriza sustituirla
      -- por la primera del título.
      if fam in ('Cámaras','Neumáticos','Rotores') then return evidence || '{"missing":"Medida"}'::jsonb; end if;
      continue;
    end if;
    if fam in ('Cámaras','Neumáticos') and measure !~ 'x' and
       (k ~ '^camara:(700|26|24|20):' or k ~ '^neumatico:(700|26):') then
      k := split_part(k,':',1)||':'||split_part(k,':',2);
      name := split_part(name,' ',1)||' '||split_part(k,':',2);
      missing := 'Ancho';
    elsif missing='Válvula' then
      k := regexp_replace(k,':[^:]+$','');
      name := split_part(name,',',1);
    end if;
    return evidence || jsonb_strip_nulls(jsonb_build_object(
      'key',k,'label',name,'family',category,'missing',missing));
  end loop;
  return null;
end
$$;

-- Dos claves del mismo tipo que se contradicen no se rescatan por el
-- nombre. Entre sku y props exigir la misma etiqueta completa, no vacía.
create function public.stock_cart_variant_internal(listing jsonb,p_key text,p_variant text)
returns boolean language sql immutable set search_path=pg_catalog as $$
  select case
    when lower(listing->>'variant_key')=lower(p_key) and lower(p_key) ~ '^(sku|props):' then true
    when lower(listing->>'variant_key')='default' or lower(p_key)='default' then
      lower(listing->>'variant_key')=lower(p_key) and coalesce(listing->>'variant','')='' and coalesce(p_variant,'')=''
    when lower(listing->>'variant_key') ~ '^(sku|props):' and lower(p_key) ~ '^(sku|props):'
      and split_part(lower(listing->>'variant_key'),':',1)=split_part(lower(p_key),':',1) then false
    else public.normalize_supplier_identity_text(listing->>'variant') =
         public.normalize_supplier_identity_text(p_variant) end
$$;

-- Se reconoce una ficha sólo cuando la resolución de la variante sigue
-- activa, tuvo una compra válida y tiene un único producto de destino.
create function public.stock_cart_identify_v1(p_item_id text,p_variant_key text,p_title text,p_variant text default '')
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  supplier uuid;
  product uuid;
  n text;
  matched text;
  reading jsonb;
  offers jsonb := public.stock_cart_suppliers_internal(t);
begin
  if length(p_title)>2000 or length(p_variant)>2000 or length(p_item_id)>160 or length(p_variant_key)>240 then
    raise exception 'stock_cart_invalid' using errcode='22023';
  end if;
  -- Una clave exacta prima sobre una etiqueta histórica. No descartar
  -- combos o destinos inactivos antes de comprobar la unicidad: una sola
  -- arista visible de un juego tampoco identifica la ficha.
  with candidates as (
    select r.id,r.supplier_id,r.resolution_kind,r.variant_key=lower(p_variant_key) as exact
      from public.supplier_variant_resolution_revisions r
      join public.suppliers s on s.tenant_id=t and s.id=r.supplier_id and s.is_active
        and public.stock_cart_ali_internal(s.website,s.name)
     where r.tenant_id=t and r.state='active'
       and public.stock_cart_item_internal(r.listing_id)=public.stock_cart_item_internal(lower(p_item_id))
       and r.variant_key ~ '^(sku|props):' and lower(p_variant_key) ~ '^(sku|props):.+'
       and exists (
         select from public.purchase_invoice_source_resolutions src
           join public.purchase_invoices i on i.id=src.purchase_invoice_id and i.tenant_id=t
          where src.tenant_id=t and src.supplier_resolution_revision_id=r.id
            and i.supplier_id=r.supplier_id and i.status in ('received','paid')
            and src.supplier_variant_key=r.variant_key
            and public.stock_cart_item_internal(src.supplier_listing_id)=public.stock_cart_item_internal(r.listing_id)
            and public.stock_cart_variant_internal(jsonb_build_object(
              'variant_key',r.variant_key,'variant',src.selected_option),p_variant_key,p_variant))
  )
  select min(r.supplier_id::text)::uuid,min(p.id::text)::uuid,min(m.need_key)
    into supplier,product,n
    from candidates r
    left join public.supplier_variant_resolution_edges e on e.tenant_id=t and e.revision_id=r.id
    left join public.products p on p.id=e.product_id and p.tenant_id=t and p.is_active and p.merged_into_product_id is null
    left join public.stock_need_products m on m.tenant_id=t and m.product_id=p.id
   where r.exact or not exists(select from candidates where exact)
  having bool_and(r.resolution_kind in ('single','homogeneous') and p.id is not null)
     and count(distinct (r.supplier_id,p.id))=1;
  if product is not null then matched := 'purchase'; end if;
  if supplier is null then
    select min(value->>'id')::uuid into supplier from jsonb_array_elements(offers)
     where (value->>'ali')::boolean having count(*)=1;
  end if;
  reading := public.stock_cart_group_internal(p_title,p_variant);
  if product is null and reading ? 'key' and not (reading ? 'missing') then
    select sn.need_key into n from public.stock_needs sn
     where sn.tenant_id=t and sn.need_key=reading->>'key';
    if n is not null then matched := reading->>'source'; end if;
  end if;
  return jsonb_strip_nulls(jsonb_build_object('supplier_id',supplier,'product_id',product,
           'need_key',n,'match',matched,'suppliers',offers,'group',reading));
end
$$;

-- Compras del día conserva la referencia y las cantidades por pedido antes de
-- consolidar. No crea una segunda factura ni declara recibida la mercadería.
create function public.stock_cart_paid_v1(p_orders jsonb)
returns integer language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  sold record;
  c public.stock_cart_lines;
  candidates uuid[];
  req uuid;
  units int;
  done int := 0;
begin
  if jsonb_typeof(p_orders) is distinct from 'array' or jsonb_array_length(p_orders)>500 then
    raise exception 'stock_cart_invalid' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('stock-cart:'||t,0));
  for sold in
    select o.ref,o.day,public.stock_cart_item_internal(l.item_id) as item_id,lower(l.variant_key) as variant_key,min(l.variant) as variant,
           sum(l.packs) as packs
      from jsonb_to_recordset(p_orders) o(ref text,day date,paid boolean,items jsonb)
      cross join lateral jsonb_to_recordset(o.items) l(item_id text,variant_key text,variant text,packs int)
     where o.paid and o.ref ~ '^[0-9]{5,60}$' and o.day <= public.tenant_business_date(t,statement_timestamp())
       and l.item_id is not null and nullif(l.variant_key,'') is not null and l.packs between 1 and 100000
     group by o.ref,o.day,public.stock_cart_item_internal(l.item_id),lower(l.variant_key)
     having count(distinct l.variant)<=1
     order by o.day,o.ref
  loop
    -- Ni un reintento ni volver a leer la compra de ayer cierra un carro nuevo.
    continue when exists (
      select from public.stock_cart_lines old where old.tenant_id=t and old.paid_order_ref=sold.ref
       and old.listing->>'item_id'=sold.item_id
       and public.stock_cart_variant_internal(old.listing,sold.variant_key,sold.variant));
    select array_agg(x.id) into candidates
      from public.stock_cart_open_internal(t) x
     where x.kind='listing' and x.quantity>0 and x.listing->>'item_id'=sold.item_id
       and public.tenant_business_date(t,x.created_at)<=sold.day
       and x.listing->>'url' ~* '^https://([a-z0-9-]+\.)*aliexpress\.(com|cl|es|us|ru)/'
       and public.stock_cart_variant_internal(x.listing,sold.variant_key,sold.variant);
    continue when cardinality(candidates) is distinct from 1;
    select * into strict c from public.stock_cart_lines x where x.tenant_id=t and x.id=candidates[1] for update;
    -- La cantidad pagada viene en paquetes. Sin conversión conocida se
    -- conserva la línea para revisión, nunca se inventan unidades.
    continue when c.listing->>'pack_size' is null or sold.packs*(c.listing->>'pack_size')::int>100000;
    units := sold.packs*(c.listing->>'pack_size')::int;
    insert into public.stock_need_asks(tenant_id,supplier_id,product_id,need_key,quantity,actor,paid_order_ref)
      values(t,c.supplier_id,c.product_id,coalesce(case when c.listing->>'verdict'='match' then c.need_key end,'publicacion:'||c.id),units,auth.uid(),sold.ref)
      returning id into req;
    update public.stock_cart_lines x set quantity=units,ask_id=req,paid_order_ref=sold.ref,
           ordered_on=sold.day,revision=revision+1,updated_at=clock_timestamp(),superseded=units<c.quantity
     where x.tenant_id=t and x.id=c.id;
    if units<c.quantity then
      insert into public.stock_cart_lines(tenant_id,line_key,revision,kind,supplier_id,need_key,product_id,
                                         quantity,listing,actor_id,created_at)
      values(t,c.line_key,c.revision+2,c.kind,c.supplier_id,c.need_key,c.product_id,c.quantity-units,
             c.listing,c.actor_id,c.created_at);
    end if;
    done := done+1;
  end loop;
  return done;
end
$$;

-- Sólo propuestas de esta compra para fichas sin datos. Nunca escribe una
-- medida en spec_facts. La evidencia conserva la fuente y la cita literal.
create function public.stock_cart_proposals_v1(p_supplier_id uuid,p_items jsonb)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
begin
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items)>500 then
    raise exception 'stock_cart_invalid' using errcode='22023';
  end if;
  return (
    select coalesce(jsonb_agg(distinct jsonb_build_object('product_id',p.id,'name',p.name,
        'facts',h.facts,'variant',c.listing->>'variant','verdict',c.listing->>'verdict',
        'photos',coalesce(c.listing#>'{evidence,images}',c.listing->'photos'),'url',c.listing->>'url')),'[]'::jsonb)
      from jsonb_to_recordset(p_items) i(product_id uuid,item_id text,variant_key text,variant text,refs text[],box_line uuid)
      cross join lateral (select public.stock_cart_item_internal(i.item_id) as item_id) item
      join public.products p on p.id=i.product_id and p.tenant_id=t and p.is_active
      join public.stock_cart_lines c on c.tenant_id=t and c.supplier_id=p_supplier_id
       and c.paid_order_ref=any(i.refs) and c.listing->>'item_id'=item.item_id
       and (c.product_id is null or c.product_id=p.id)
       and ((i.box_line is null and public.stock_cart_variant_internal(c.listing,i.variant_key,i.variant))
            or (i.box_line is not null and exists (
              -- El detalle de la caja a veces sólo conserva el código. Sin
              -- variante, exigir una sola opción en ese pedido y esa línea.
              select from public.supplier_orders so
                join public.supplier_order_lines l on l.tenant_id=t and l.order_id=so.id
               where so.tenant_id=t and so.supplier_id=p_supplier_id and so.order_ref=c.paid_order_ref
                 and l.id=i.box_line and public.stock_cart_item_internal(l.supplier_code)=item.item_id
                 and not exists (select from public.supplier_order_lines l2 where l2.tenant_id=t
                       and l2.order_id=so.id and public.stock_cart_item_internal(l2.supplier_code)=item.item_id and l2.id<>l.id)
                 and not exists (select from public.stock_cart_lines c2 where c2.tenant_id=t
                       and c2.paid_order_ref=c.paid_order_ref and c2.supplier_id=c.supplier_id and c2.id<>c.id
                       and c2.listing->>'item_id'=item.item_id))))
      cross join lateral (
        select jsonb_agg(f) as facts from jsonb_array_elements(
          case when jsonb_typeof(c.listing#>'{evidence,facts}')='array'
               then c.listing#>'{evidence,facts}' else '[]'::jsonb end) f
         where nullif(btrim(f->>'quote'),'') is not null and nullif(btrim(f->>'key'),'') is not null
           and f->>'source' ~ '^(title|variant|property:[0-9]+|photo:[123])$'
      ) h
     where h.facts is not null and not exists (
       select from public.spec_facts f where f.tenant_id=t and f.subject_type='product' and f.subject_id=p.id));
end
$$;

CREATE OR REPLACE FUNCTION public.stock_need_asks_open_internal(p_tenant_id uuid)
 RETURNS TABLE(ask_id uuid, supplier_id uuid, product_id uuid, need_key text, quantity integer, asked_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select a.id, a.supplier_id, a.product_id, a.need_key, a.quantity, a.asked_at
    from (select ask.*, (ask.asked_at at time zone public.workshop_time_zone_internal(ask.tenant_id))::date as asked_on
            from public.stock_need_asks ask
           where ask.tenant_id = p_tenant_id and ask.cancelled_at is null and ask.paid_order_ref is null
             -- Lo que no se pidió por chat suele venir de afuera: demora más.
             and ask.asked_at > clock_timestamp() - case when ask.conversation_id is null then interval '60 days' else interval '21 days' end) a
   where (a.conversation_id is null or public.stock_need_ask_sent_internal(a.tenant_id, a.conversation_id, a.asked_at))
     -- El pedido leído después. O el de ese mismo día con lo mismo: se pidió en
     -- el portal y recién después alguien lo anotó.
     and not exists (
           select 1 from public.supplier_orders so
            where so.tenant_id = a.tenant_id and so.supplier_id = a.supplier_id and so.lines_state = 'ok'
              and (so.ordered_at >= a.asked_at
                   or (so.ordered_at >= a.asked_at - interval '1 day' and exists (
                         select 1 from public.supplier_order_lines l
                          where l.order_id = so.id and l.product_id = a.product_id))))
     -- Su factura, si trae lo pedido. Al que se le escribe, también cualquiera de
     -- después: si no viene ahí, no lo mandó.
     and not exists (
           select 1 from public.purchase_invoices i
            where i.tenant_id = a.tenant_id and i.supplier_id = a.supplier_id
              and lower(coalesce(i.status, '')) not in ('draft', 'cancelled', 'canceled', 'void', 'voided')
              and ((a.conversation_id is not null and i.date::date > a.asked_on)
                   or (i.date::date >= a.asked_on and exists (
                         select 1 from public.purchase_invoice_lines l
                           left join public.stock_need_products member on member.tenant_id = a.tenant_id and member.product_id = l.product_id
                          where l.purchase_invoice_id = i.id and (member.need_key = a.need_key or l.product_id = a.product_id)))))
  union all
  -- Una lectura de otro pedido del mismo proveedor no absorbe el de
  -- esta variante. Cuando llega su pedido real o factura, cuentan ellos.
  select a.id,a.supplier_id,a.product_id,a.need_key,a.quantity,a.asked_at
    from public.stock_need_asks a
    join public.stock_cart_lines c on c.tenant_id=a.tenant_id and c.ask_id=a.id
   where a.tenant_id=p_tenant_id and a.paid_order_ref is not null
     and a.cancelled_at is null and a.asked_at>clock_timestamp()-interval '60 days'
     and not exists (
       select from public.supplier_orders so join public.supplier_order_lines l on l.order_id=so.id and l.tenant_id=so.tenant_id
        where so.tenant_id=a.tenant_id and so.supplier_id=a.supplier_id
          and so.order_ref=a.paid_order_ref and so.lines_state='ok'
          and (l.product_id=a.product_id or (a.product_id is null and public.stock_cart_item_internal(l.supplier_code)=c.listing->>'item_id')))
     and not exists (
       select from public.purchase_invoice_source_resolutions r
         join public.purchase_invoices i on i.id=r.purchase_invoice_id and i.tenant_id=r.tenant_id
        where r.tenant_id=a.tenant_id and i.supplier_id=a.supplier_id and i.status in ('paid','received')
          and a.paid_order_ref=any(r.source_order_numbers) and public.stock_cart_item_internal(r.supplier_listing_id)=c.listing->>'item_id'
          and public.stock_cart_variant_internal(c.listing,r.supplier_variant_key,r.selected_option))
     and not exists (
       select from public.purchase_invoice_lines l join public.purchase_invoices i on i.id=l.purchase_invoice_id and i.tenant_id=l.tenant_id
        where l.tenant_id=a.tenant_id and i.supplier_id=a.supplier_id and i.status in ('paid','received')
          and public.stock_cart_item_internal(l.source_item->>'supplier_listing_id')=c.listing->>'item_id'
          and l.source_item->'source_order_numbers' ? a.paid_order_ref
          and public.stock_cart_variant_internal(c.listing,l.source_item->>'supplier_variant_key',l.source_item->>'selected_option'))
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_ask_cancel_v1(p_ids uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  update public.stock_need_asks a set cancelled_at = clock_timestamp()
   where a.tenant_id = v_tenant and a.id = any(p_ids) and a.cancelled_at is null;
  -- «No viene» descuenta también la compra pagada. En ese caso conserva su
  -- referencia para que una relectura no la encargue por segunda vez.
  update public.stock_cart_lines c set revision=revision+1,updated_at=clock_timestamp(),
         ask_id=case when c.paid_order_ref is not null then c.ask_id end
   where c.tenant_id=v_tenant and c.ask_id=any(p_ids) and not c.superseded;
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_position_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, buy jsonb, enabled boolean, m numeric, v numeric, every_days integer, lead_days integer, ratio numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with mode as materialized (select public.stock_forecast_enabled_internal(p_tenant_id) as enabled), incoming as (
    select coalesce(ask.need_key, member.need_key, guess.need_key) as need_key,
           coalesce(sum(line.quantity) filter (where not line.delivered), 0) as coming,
           coalesce(sum(line.quantity) filter (where line.delivered), 0) as on_site
      from public.supplier_incoming_lines_internal(p_tenant_id) line
      left join public.stock_need_asks ask on ask.id=line.order_id and ask.tenant_id=p_tenant_id
        and (line.product_id is null or ask.paid_order_ref is not null)
      left join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member
        on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, line.product_id)
      left join lateral public.stock_need_internal(
        public.stock_need_text_family_internal(line.description), line.description, null) guess on member.need_key is null
     group by 1
  ), held as (
    select c.product_id, sum(c.quantity) as quantity
      from public.active_inventory_commitments_v1 c where c.tenant_id = p_tenant_id group by c.product_id
  ), shelf as (
    select member.need_key,
           sum(greatest(coalesce(product.stock_quantity, product.inventory_qty, 0) - coalesce(held.quantity, 0), 0))::integer as have,
           (count(*) filter (where coalesce(product.stock_quantity, product.inventory_qty, 0) < 0))::integer as negatives
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join held on held.product_id = member.product_id
     where member.tenant_id = p_tenant_id
     group by member.need_key
  ), jobs as (
    -- Lo que ya es de un trabajo que sigue adelante (20261218034000).
    select member.need_key, sum(line.wanted) as units
      from public.job_parts_lines_internal(p_tenant_id) line
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = line.product_id
     group by member.need_key
  ), buying as (
    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, lo último que se compró.
    select distinct on (member.need_key) member.need_key,
           case when product.price > 0 and coalesce(member.bought_cost, product.cost) > 0
                then greatest(product.price / 1.19 / coalesce(member.bought_cost, product.cost) - 1, 0) end as ratio,
           case when member.bought_on is not null then jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'image_url', coalesce(nullif(product.image_url_optimized,''),product.image_url),
             'stock',coalesce(product.stock_quantity,product.inventory_qty,0), 'price', product.price, 'cost', coalesce(member.bought_cost, product.cost), 'bought_on', member.bought_on,
             'supplier_id', supplier.id, 'supplier', supplier.name)) end as buy
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id
     where member.tenant_id = p_tenant_id
     order by member.need_key, (member.bought_on > current_date - 540) desc nulls last,
              member.sold_year desc, member.bought_on desc nulls last, member.product_id
  ), looked as (
    select distinct on (c.need_key) c.need_key, c.seen, c.created_at
      from public.stock_need_checks c where c.tenant_id = p_tenant_id
     order by c.need_key, c.created_at desc
  ), facts as materialized (
    select need.need_key, need.label, need.family, need.by_eye or (mode.enabled and need.untracked) as by_eye, coalesce(choice.rhythm, need.rhythm) as rhythm,
           choice.rhythm is not null or choice.min_units is not null as chosen, choice.min_units, choice.note,
           case when mode.enabled then need.weekly_mean * 4.345
                else round(greatest(need.used_year / 12, need.used_quarter / 3), 1) end as per_month, need.used_year, need.last_used_on,
           greatest(coalesce(shelf.have, 0) - coalesce(jobs.units, 0), 0)::integer as have, coalesce(shelf.negatives, 0) as negatives,
           greatest(coalesce(incoming.on_site, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0), 0), 0) as on_site,
           greatest(coalesce(incoming.coming, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0) - coalesce(incoming.on_site, 0), 0), 0) as coming,
           -- Lo que se vio hace más de un mes ya no dice nada.
           case when looked.created_at > clock_timestamp() - interval '30 days' then looked.seen end as seen,
           looked.created_at as seen_at, buying.buy, mode.enabled, need.weekly_mean, need.weekly_variance,
           coalesce(c.every_days, 14) as every_days, coalesce(c.lead_days, 7) as lead_days, buying.ratio
      from public.stock_needs need cross join mode
      left join public.stock_need_choices choice on choice.tenant_id = need.tenant_id and choice.need_key = need.need_key
      left join shelf on shelf.need_key = need.need_key
      left join incoming on incoming.need_key = need.need_key
      left join jobs on jobs.need_key = need.need_key
      left join buying on buying.need_key = need.need_key
      left join public.stock_supplier_cycles c on c.tenant_id = need.tenant_id and c.supplier_id = (buying.buy->>'supplier_id')::uuid
      left join looked on looked.need_key = need.need_key
     where need.tenant_id = p_tenant_id
  ), medians as (
    select family, percentile_cont(0.5) within group (order by ratio)::numeric as median
      from facts where ratio is not null group by family
  )
  select f.need_key, f.label, f.family, f.by_eye, f.rhythm, f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at, f.buy, f.enabled,
         f.weekly_mean, f.weekly_variance, f.every_days, f.lead_days, coalesce(f.ratio, medians.median, 1)
    from facts f left join medians using (family)
$function$;

CREATE OR REPLACE FUNCTION public.stock_needs_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'forecast_enabled', public.stock_forecast_enabled_internal(v_tenant),
    'tenant_id',v_tenant,'cart_suppliers',public.stock_cart_suppliers_internal(v_tenant),
    'cart',coalesce((select jsonb_agg(r.data order by r.line_key)
                       from public.stock_cart_rows_internal(v_tenant) r),'[]'::jsonb),
    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
    -- A quién se le compra y en qué chat se le pide.
    'suppliers', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', s.id, 'name', s.name, 'chat', chat.data->>'conversation_id',
               'window_open', nullif((chat.data->>'last_inbound_at')::timestamptz > clock_timestamp() - interval '24 hours', false)))
               order by s.name)
        from (select distinct member.supplier_id from public.stock_need_products member
               where member.tenant_id = v_tenant and member.bought_on > current_date - 540
               union select x.supplier_id from public.stock_cart_open_internal(v_tenant) x
                where x.quantity>0 and x.supplier_id is not null) used
        join public.suppliers s on s.id = used.supplier_id and s.tenant_id = v_tenant
        cross join lateral (select public.supplier_order_chat_internal(v_tenant, s.id) as data) chat), '[]'::jsonb),
    'needs', coalesce((
      with asks as materialized (select * from public.stock_need_asks_open_internal(v_tenant))
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'key', n.need_key, 'label', n.label, 'family', n.family, 'by_eye', n.by_eye, 'rhythm', n.rhythm, 'chosen', n.chosen,
               'min_units', n.min_units, 'note', n.note, 'per_month', n.per_month, 'used_year', n.used_year,
               'last_used_on', n.last_used_on, 'have', n.have, 'negatives', nullif(n.negatives, 0), 'on_site', nullif(n.on_site, 0),
               'coming', nullif(n.coming, 0), 'seen', n.seen, 'seen_at', n.seen_at, 'months', n.months, 'state', n.state,
               'worth', n.worth, 'suggest', nullif(n.suggest, 0), 'topup', nullif(n.topup, 0), 'buy', n.buy,
               'asks', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', ask.ask_id, 'quantity', ask.quantity,
                          'asked_at', ask.asked_at, 'supplier', supplier.name)) order by ask.asked_at)
                   from asks ask
                   left join public.suppliers supplier on supplier.id = ask.supplier_id and supplier.tenant_id = v_tenant
                  where ask.need_key = n.need_key),
               'products', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                          'image_url',coalesce(nullif(product.image_url_optimized,''),product.image_url),
                          'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                          'price', product.price, 'cost', coalesce(member.bought_cost, product.cost), 'bought_on', member.bought_on,
                          'supplier', supplier.name, 'supplier_id', supplier.id))
                        order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name)
                   from public.stock_need_products member
                   join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                   left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id
                  where member.tenant_id = v_tenant and member.need_key = n.need_key
                    and (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                         or member.bought_on > current_date - 540))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n), '[]'::jsonb));
end;
$function$;

revoke all on function
  public.stock_cart_ali_internal(text,text),public.stock_cart_suppliers_internal(uuid),
  public.stock_cart_key_internal(jsonb),public.stock_cart_open_internal(uuid),
  public.stock_cart_rows_internal(uuid),public.stock_cart_variant_internal(jsonb,text,text),
  public.stock_cart_group_internal(text,text),public.stock_cart_item_internal(text),
  public.stock_cart_save_v1(jsonb,integer),public.stock_cart_remove_v1(jsonb),
  public.stock_cart_ask_v1(uuid,jsonb,uuid),public.stock_cart_paid_v1(jsonb),
  public.stock_cart_identify_v1(text,text,text,text),public.stock_cart_proposals_v1(uuid,jsonb)
from public, anon, authenticated, service_role;
grant execute on function
  public.stock_cart_save_v1(jsonb,integer),public.stock_cart_remove_v1(jsonb),
  public.stock_cart_ask_v1(uuid,jsonb,uuid),public.stock_cart_paid_v1(jsonb),
  public.stock_cart_identify_v1(text,text,text,text),public.stock_cart_proposals_v1(uuid,jsonb)
to authenticated;
commit;
