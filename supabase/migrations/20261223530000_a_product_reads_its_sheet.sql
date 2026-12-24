-- Un producto lee su ficha (dueño, 2026-12-23: «debería haber un proceso de análisis de IA al momento
-- de crear un producto, sobre todo por el tema de la ficha técnica»).
--
-- Al crear un producto —a mano, desde una factura, en lote o desde un proveedor— queda en una fila. El
-- servidor lee su nombre, su descripción y su foto, llena los datos de los que está seguro y anota lo
-- que no calza (la foto de otra pieza, una medida imposible). Nadie espera: se guarda igual y la ficha
-- aparece sola. Lo que escribió una persona no se toca y lo que no se sabe queda vacío.
--
-- La función `product-sheet-read` no decide nada: canjea un boleto de un solo uso, recibe qué leer y
-- devuelve lo leído. Cada valor se revisa aquí contra su ficha antes de guardarse.
--
-- Interruptor: `company_settings.product_sheet_reader` = 'on'. Sin él, no se lee nada.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '5min';

-- 1. La fila ----------------------------------------------------------------------------------------

create table if not exists public.product_sheet_reads (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  -- `fill` llena la ficha; `try` contesta sin ver lo anotado y no escribe: sirve para medirlo.
  mode text not null default 'fill' check (mode in ('fill', 'try')),
  asked_by text not null default 'new' check (asked_by in ('new', 'change', 'person', 'batch')),
  state text not null default 'queued' check (state in ('queued', 'reading', 'done', 'failed')),
  attempts smallint not null default 0,
  next_at timestamptz not null default now(),
  lease_until timestamptz,
  token_hash text,
  model text,
  found jsonb,
  written integer not null default 0,
  doubts text[] not null default '{}',
  doubts_seen_at timestamptz,
  error text,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
comment on table public.product_sheet_reads is
  'Lecturas de fichas técnicas: qué producto falta leer, qué se leyó y qué no calzó.';

create unique index if not exists product_sheet_reads_one_fill on public.product_sheet_reads (product_id) where mode = 'fill';
create index if not exists product_sheet_reads_due on public.product_sheet_reads (next_at) where state in ('queued', 'reading');
create index if not exists product_sheet_reads_tenant on public.product_sheet_reads (tenant_id, read_at);

alter table public.product_sheet_reads enable row level security;
revoke all on public.product_sheet_reads from public, anon, authenticated;
grant select, insert, update, delete on public.product_sheet_reads to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if source like '%product_sheet_reads%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('La fila de lectura de fichas se rehace sola; lo leído ya vive en la ficha de cada producto.',
       array['product_sheet_reads']),$more$);
end
$policy$;

create or replace function public.product_sheet_reader_mode_internal(p_tenant uuid)
returns text
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select coalesce((select case lower(btrim(s.value, '"" ')) when 'on' then 'on' end
                     from public.company_settings s
                    where s.tenant_id = p_tenant and s.key = 'product_sheet_reader' limit 1), 'off')
$function$;

insert into public.claude_model_routes (route, label, line, model, switching)
values ('product_sheet_read', 'Ficha de un producto', 'opus', 'claude-opus-5-6', 'notice')
on conflict (route) do nothing;
insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'función nueva', route.changed_at
  from public.claude_model_routes route
 where route.route = 'product_sheet_read'
   and not exists (select from public.claude_model_changes change where change.route = route.route);

-- 2. Qué se le manda a leer -----------------------------------------------------------------------------
--
-- El producto y su ficha, nada del taller: ni costo, ni proveedor, ni stock.

create or replace function public.product_sheet_read_input_internal(p_product_id uuid, p_blind boolean)
returns jsonb
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with product as (
    select p.*, b.template_id, t.key as family, t.name as family_name, t.form_contract as contract
      from public.products p
      join public.product_spec_bindings_internal_v1 b on b.product_id = p.id and b.tenant_id = p.tenant_id
      join public.spec_templates t on t.id = b.template_id and t.is_active
     where p.id = p_product_id
  ), written as (
    select public.spec_active_product_values_internal_v1(product.id, product.template_id) as said from product
  ), fields as (
    select tf.sort_order, d.key, d.id, d.data_type,
      jsonb_strip_nulls(jsonb_build_object(
        'field', d.key, 'label', coalesce(product.contract->'labels'->>d.key, d.label), 'type', d.data_type,
        'unit', nullif(btrim(d.unit), ''),
        'options', case when d.data_type in ('single_select', 'multi_select') then
          (select jsonb_agg(coalesce(nullif(btrim(v.display_label), ''), v.label) order by v.sort_order)
             from public.spec_definition_values v
            where v.spec_definition_id = d.id and v.is_active and v.tenant_id is null
              and (not product.contract->'allowed_options' ? d.key or product.contract->'allowed_options'->d.key ? v.label)) end,
        'only_when', case when product.contract->'allowed_when' ? d.key then
          (select jsonb_build_object('field', c->>'field', 'is',
             case when c->>'value_type' = 'token' then
               (select jsonb_agg(coalesce(nullif(btrim(v.display_label), ''), one.label))
                  from jsonb_array_elements_text(case jsonb_typeof(c->'value') when 'array' then c->'value' else jsonb_build_array(c->'value') end) one(label)
                  left join public.spec_definitions asks on asks.tenant_id is null and asks.key = c->>'field'
                  left join public.spec_definition_values v on v.spec_definition_id = asks.id and v.tenant_id is null and v.label = one.label)
             else c->'value' end)
             from jsonb_path_query_first(product.contract->'allowed_when'->d.key, '$.rows[0][0]') c) end,
        'hint', left(coalesce(nullif(btrim(d.store_hint), ''), nullif(btrim(d.description), '')), 160),
        'matters', case when product.contract->'required_when' ? d.key then true end)) as field
      from product
      join public.spec_template_fields tf on tf.template_id = product.template_id
      join public.spec_definitions d on d.id = tf.spec_definition_id
     where d.data_type in ('text', 'number', 'boolean', 'single_select', 'multi_select') or d.key = 'tube_fit_rows'
  )
  select jsonb_build_object(
    'product', jsonb_strip_nulls(jsonb_build_object(
      'name', product.name, 'brand', nullif(btrim(product.brand), ''), 'model', nullif(btrim(product.model), ''),
      'code', nullif(btrim(product.manufacturer_sku), ''), 'category', nullif(btrim(product.category_name), ''),
      'description', nullif(left(btrim(regexp_replace(coalesce(product.description, ''), '\s+', ' ', 'g')), 1500), ''))),
    'family', jsonb_build_object('key', product.family, 'name', product.family_name),
    'families', (select jsonb_object_agg(t.key, t.name) from public.spec_templates t where t.is_active and t.tenant_id is null),
    'fields', (select jsonb_agg(field order by sort_order) from fields),
    'written', case when p_blind then '{}'::jsonb else
      coalesce((select jsonb_object_agg(f.key, written.said->f.key) from fields f, written
                 where public.spec_rule_known_internal_v1(written.said->f.key)), '{}') end,
    'photos', coalesce((select jsonb_agg(url order by place) from (
      select distinct on (url) url, place from (
        select coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')) as url, 0 as place
        union all
        select nullif(btrim(more), ''), 1 + n::integer from unnest(coalesce(product.additional_images, '{}')) with ordinality m(more, n)
      ) all_photos where url ~ '^https://' order by url, place) seen where place <= 3), '[]'))
  from product
$function$;

-- 3. Lo leído, en la forma de su campo --------------------------------------------------------------------
--
-- Viene en palabras: «180», «sí», «IS», «26; 27.5». Lo que no se puede leer así no se guarda.

create or replace function public.spec_value_from_words_internal(p_definition uuid, p_words text)
returns jsonb
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_type text;
  v_key text;
  v_text text := nullif(btrim(p_words), '');
  v_plain text;
  v_picked jsonb;
  v_rows jsonb;
begin
  select data_type, key into v_type, v_key from public.spec_definitions where id = p_definition;
  if v_type is null or v_text is null then return null; end if;
  v_plain := public.assistant_normalize_query_internal_v1(v_text);
  if v_plain in ('desconocido', 'no se sabe', 'sin confirmar', 'no aplica', 'n/a') then return null; end if;

  if v_type = 'text' then
    return to_jsonb(left(v_text, 240));
  elsif v_type = 'boolean' then
    return case when v_plain in ('si', 'true', 'yes') then 'true'::jsonb when v_plain in ('no', 'false') then 'false'::jsonb end;
  elsif v_type = 'number' then
    v_text := replace(regexp_replace(v_text, '\s*(mm|cm|m|ml|l|g|kg|psi|bar|t|dientes|pulgadas|"|°)$', '', 'i'), ',', '.');
    return case when v_text ~ '^\d{1,6}(\.\d{1,3})?$' then to_jsonb(v_text::numeric) end;
  elsif v_type in ('single_select', 'multi_select') then
    select jsonb_agg(picked.label order by n) into v_picked
      from regexp_split_to_table(case when v_type = 'multi_select' then v_text else v_text end,
                                 case when v_type = 'multi_select' then '\s*;\s*' else '\n' end) with ordinality said(word, n)
      left join lateral (
        select v.label from public.spec_definition_values v
         where v.spec_definition_id = p_definition and v.is_active and v.tenant_id is null
           and public.assistant_normalize_query_internal_v1(word) in
             (public.assistant_normalize_query_internal_v1(v.label), public.assistant_normalize_query_internal_v1(v.display_label))
         order by v.sort_order limit 1) picked on true
     where btrim(word) <> '';
    -- Una opción que no está en la lista bota todo el dato: media respuesta engaña.
    if v_picked is null or v_picked @> 'null'::jsonb then return null; end if;
    return case when v_type = 'single_select' then v_picked->0 else v_picked end;
  elsif v_key = 'tube_fit_rows' then
    -- «622: 25-32; 559: 40-57»: aro ISO y los anchos de neumático que cubre.
    select jsonb_agg(jsonb_build_object('id', 'bsd-' || m[1], 'values', jsonb_build_object(
             'bead_seat_diameter_mm', m[1], 'width_min_mm', m[2], 'width_max_mm', m[3])) order by n) into v_rows
      from regexp_split_to_table(replace(v_text, ',', '.'), '\s*;\s*') with ordinality said(word, n)
      cross join lateral regexp_match(word, '^(\d{3})\s*:\s*(\d{1,3}(?:\.\d)?)\s*-\s*(\d{1,3}(?:\.\d)?)$') m
     where m is not null and m[2]::numeric <= m[3]::numeric and m[1]::integer between 200 and 700;
    return case when v_rows is not null then jsonb_build_object('rows', v_rows) end;
  end if;
  return null;
end
$function$;

-- 4. Quién escribe ------------------------------------------------------------------------------------------
--
-- Una sola puerta para una persona que llena en lote y para la lectura: la misma revisión. La lectura sólo
-- cambia lo que otra lectura dejó; lo que investigó o escribió alguien se queda.

create or replace function public.record_product_spec_value_internal(
  p_tenant uuid, p_actor uuid, p_source text, p_product_id uuid, p_field_key text, p_value jsonb,
  p_batch text, p_reason text, p_model text)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := p_tenant;
  v_actor uuid := p_actor;
  v_def record;
  v_role text;
  v_existing record;
  v_fact uuid;
  v_items text[];
  v_ids uuid[] := '{}';
  v_item text;
  v_id uuid;
  v_number numeric;
  v_message text;
  v_detail text;
begin
  if v_tenant is null or p_source not in ('research', 'inferred') then
    raise exception 'Sin inquilino' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_batch, '')), '') is null or length(p_batch) > 80 then
    return jsonb_build_object('verdict', 'rejected', 'reason', 'la tanda necesita un nombre de hasta 80 letras');
  end if;
  if length(coalesce(p_model, '')) > 80 or length(coalesce(p_reason, '')) > 500 then
    return jsonb_build_object('verdict', 'rejected', 'reason', 'el modelo o la razón son demasiado largos');
  end if;
  if p_value is null or jsonb_typeof(p_value) = 'null' then
    return jsonb_build_object('verdict', 'rejected', 'reason', 'falta el valor');
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':spec_fact:' || p_product_id::text, 0));
  perform 1 from public.products p where p.id = p_product_id and p.tenant_id = v_tenant for update;
  if not found then
    return jsonb_build_object('verdict', 'rejected', 'reason', 'el producto no es de este taller');
  end if;

  select d.id, d.key, d.data_type into v_def from public.spec_definitions d
  where d.id = public.spec_product_field_definition_internal_v1(v_tenant, p_product_id, p_field_key);
  if not found then
    return jsonb_build_object('verdict', 'rejected', 'reason', 'el campo no pertenece a la ficha técnica activa');
  end if;
  select coalesce(t.form_contract->'roles'->>v_def.key, 'primary') into v_role
  from public.product_spec_bindings_internal_v1 b
  join public.spec_templates t on t.id = b.template_id
  where b.product_id = p_product_id and b.tenant_id = v_tenant;
  if v_role = 'legacy' then
    return jsonb_build_object('verdict', 'rejected', 'reason', 'el campo está retirado de la ficha');
  end if;

  -- Se reemplaza una deducción que nadie confirmó, o un dato de una tanda
  -- anterior que sigue como esa tanda lo dejó (misma huella).
  select f.id, f.source, f.confirmed,
         coalesce(e.fingerprint = public.spec_fact_fingerprint_internal_v1(v_tenant, f.id), false) as untouched_fill
    into v_existing
  from public.spec_facts f
  left join public.spec_fact_expert_fills e on e.fact_id = f.id and e.tenant_id = v_tenant
  where f.tenant_id = v_tenant and f.subject_type = 'product' and f.subject_id = p_product_id
    and f.spec_definition_id = v_def.id and f.subject_scope is null;
  if found and not ((v_existing.source = 'inferred' and not v_existing.confirmed) or (v_existing.untouched_fill and p_source = 'research')) then
    return jsonb_build_object('verdict', 'kept_existing', 'reason', 'el campo ya tiene un dato '
      || case when v_existing.confirmed then 'confirmado' else 'de ' || v_existing.source end);
  end if;

  -- The value in the field's own shape; an option by its label (its
  -- identity), compared without accents or case.
  if v_def.data_type in ('single_select', 'multi_select') then
    v_items := case jsonb_typeof(p_value)
      when 'array' then array(select jsonb_array_elements_text(p_value))
      else array[p_value #>> '{}'] end;
    if cardinality(v_items) = 0 or (v_def.data_type = 'single_select' and cardinality(v_items) <> 1) then
      return jsonb_build_object('verdict', 'rejected', 'reason', 'una opción única necesita exactamente un valor');
    end if;
    foreach v_item in array v_items loop
      select v.id into v_id from public.spec_definition_values v
      where v.spec_definition_id = v_def.id and v.is_active is true
        and (v.tenant_id is null or v.tenant_id = v_tenant)
        and public.assistant_normalize_query_internal_v1(v_item)
          = public.assistant_normalize_query_internal_v1(v.label)
      order by (v.label = v_item) desc, v.sort_order nulls last
      limit 1;
      if v_id is null then
        return jsonb_build_object('verdict', 'rejected', 'reason', 'el valor no está en la lista del campo: ' || v_item);
      end if;
      if not v_id = any(v_ids) then
        v_ids := v_ids || v_id;
      end if;
    end loop;
  elsif v_def.data_type = 'number' then
    if jsonb_typeof(p_value) = 'number' or (p_value #>> '{}') ~ '^-?[0-9]+(\.[0-9]+)?$' then
      v_number := (p_value #>> '{}')::numeric;
    else
      return jsonb_build_object('verdict', 'rejected', 'reason', 'el campo espera un número');
    end if;
  elsif v_def.data_type = 'boolean' then
    if jsonb_typeof(p_value) <> 'boolean' then
      return jsonb_build_object('verdict', 'rejected', 'reason', 'el campo espera sí o no');
    end if;
  elsif v_def.data_type = 'text' then
    if jsonb_typeof(p_value) <> 'string' or nullif(btrim(p_value #>> '{}'), '') is null then
      return jsonb_build_object('verdict', 'rejected', 'reason', 'el campo espera un texto');
    end if;
  elsif v_def.data_type = 'json' then
    if jsonb_typeof(p_value) <> 'object' or jsonb_typeof(p_value->'rows') <> 'array' then
      return jsonb_build_object('verdict', 'rejected', 'reason', 'el campo espera filas');
    end if;
  else
    return jsonb_build_object('verdict', 'rejected', 'reason', 'tipo de campo no admitido: ' || v_def.data_type);
  end if;

  -- A value the sheet's rules reject rolls back its own write.
  begin
    if v_existing.id is not null then
      v_fact := v_existing.id;
      delete from public.spec_fact_values where fact_id = v_fact;
      update public.spec_facts set
        value_number = case when v_def.data_type = 'number' then v_number end,
        value_boolean = case when v_def.data_type = 'boolean' then (p_value #>> '{}')::boolean end,
        value_text = case when v_def.data_type = 'text' then btrim(p_value #>> '{}') end,
        value_json = case when v_def.data_type = 'json' then p_value end,
        source = p_source, confirmed = false, updated_at = now()
      where id = v_fact and tenant_id = v_tenant;
    else
      insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id,
        value_number, value_boolean, value_text, value_json, source, confirmed)
      values (v_tenant, 'product', p_product_id, v_def.id,
        case when v_def.data_type = 'number' then v_number end,
        case when v_def.data_type = 'boolean' then (p_value #>> '{}')::boolean end,
        case when v_def.data_type = 'text' then btrim(p_value #>> '{}') end,
        case when v_def.data_type = 'json' then p_value end,
        p_source, false)
      returning id into v_fact;
    end if;
    insert into public.spec_fact_values (fact_id, value_id, position)
    select v_fact, x.id, (x.n - 1)::integer from unnest(v_ids) with ordinality x(id, n);

    insert into public.spec_fact_expert_fills (fact_id, tenant_id, batch, model, reason, written_by, written_at, fingerprint)
    values (v_fact, v_tenant, btrim(p_batch), coalesce(nullif(btrim(p_model), ''), 'desconocido'),
      nullif(btrim(p_reason), ''), v_actor, now(), public.spec_fact_fingerprint_internal_v1(v_tenant, v_fact))
    on conflict (fact_id) do update set batch = excluded.batch, model = excluded.model,
      reason = excluded.reason, written_by = excluded.written_by, written_at = excluded.written_at,
      fingerprint = excluded.fingerprint;

    perform public.spec_validate_product_internal_v1(p_product_id);
    return jsonb_build_object('verdict', 'recorded', 'factId', v_fact,
      'replaced', case when v_existing.id is null then null else v_existing.source end);
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range
    or invalid_parameter_value or not_null_violation then
    get stacked diagnostics v_message = MESSAGE_TEXT, v_detail = PG_EXCEPTION_DETAIL;
    return jsonb_build_object('verdict', 'rejected', 'reason', v_message, 'details', v_detail);
  end;
end
$function$;

create or replace function public.record_product_spec_expert_value_v1(
  p_product_id uuid, p_field_key text, p_value jsonb, p_batch text, p_reason text default null, p_model text default null)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  if public.user_tenant_id() is null or auth.uid() is null then
    raise exception 'Sin inquilino' using errcode = '42501';
  end if;
  return public.record_product_spec_value_internal(public.user_tenant_id(), auth.uid(), 'research',
    p_product_id, p_field_key, p_value, p_batch, p_reason, p_model);
end
$function$;

alter table public.spec_fact_expert_fills alter column written_by drop not null;

-- 5. La fila se atiende ---------------------------------------------------------------------------------------

create or replace function public.product_sheet_read_ask_internal(p_product_id uuid, p_asked_by text, p_wait interval)
returns boolean
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid;
begin
  select p.tenant_id into v_tenant
    from public.products p
    join public.product_spec_bindings_internal_v1 b on b.product_id = p.id and b.template_id is not null
   where p.id = p_product_id and coalesce(p.is_active, true) and p.merged_into_product_id is null
     and not coalesce(p.is_service, false) and not coalesce(p.is_set, false);
  if v_tenant is null or public.product_sheet_reader_mode_internal(v_tenant) <> 'on' then return false; end if;
  insert into public.product_sheet_reads as r (tenant_id, product_id, asked_by, next_at)
  values (v_tenant, p_product_id, p_asked_by, clock_timestamp() + p_wait)
  on conflict (product_id) where mode = 'fill' do update set
    asked_by = excluded.asked_by, state = 'queued', attempts = 0, next_at = excluded.next_at,
    error = null, token_hash = null, lease_until = null;
  return true;
end
$function$;

create or replace function public.product_sheet_read_note_internal()
returns trigger
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  -- Un formulario guarda en varios pasos: se espera a que termine.
  perform public.product_sheet_read_ask_internal(new.id, case when tg_op = 'INSERT' then 'new' else 'change' end, interval '20 seconds');
  return null;
exception when others then
  -- Leer la ficha nunca impide guardar un producto.
  raise warning 'product_sheet_read: %', sqlerrm;
  return null;
end
$function$;

-- `create or replace`: borrar un disparador toma la tabla entera y frena a la tienda y a la caja.
create or replace trigger zzz_product_sheet_read_new after insert on public.products
  for each row execute function public.product_sheet_read_note_internal();
create or replace trigger zzz_product_sheet_read_change after update of name, category_id, spec_template_id, image_url on public.products
  for each row when (old.name is distinct from new.name or old.category_id is distinct from new.category_id
    or old.spec_template_id is distinct from new.spec_template_id
    or (nullif(btrim(old.image_url), '') is null and nullif(btrim(new.image_url), '') is not null))
  execute function public.product_sheet_read_note_internal();

create or replace function public.dispatch_product_sheet_reads(p_read_id uuid default null)
returns integer
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  host text := public.bike_portrait_host_internal();
  due record;
  ticket text;
  sent integer := 0;
begin
  if host is null then return 0; end if;
  -- Una que se colgó vuelve a la fila; a la tercera se deja.
  update public.product_sheet_reads r
     set state = case when r.attempts >= 3 then 'failed' else 'queued' end, error = 'timeout',
         token_hash = null, lease_until = null, next_at = clock_timestamp() + interval '10 minutes'
   where r.state = 'reading' and r.lease_until < clock_timestamp();

  for due in
    select r.id, r.tenant_id, r.asked_by from public.product_sheet_reads r
     where r.state = 'queued' and r.next_at <= clock_timestamp() and (p_read_id is null or r.id = p_read_id)
       and public.product_sheet_reader_mode_internal(r.tenant_id) = 'on'
     order by (r.asked_by = 'person') desc, (r.asked_by = 'batch'), r.created_at
     limit 12
     for update skip locked
  loop
    -- Tope del día para lo que entra solo: una carga masiva no se come el saldo.
    if due.asked_by in ('new', 'change') and (select count(*) from public.product_sheet_reads r
         where r.tenant_id = due.tenant_id and r.asked_by in ('new', 'change')
           and r.read_at > clock_timestamp() - interval '1 day') >= 150 then
      continue;
    end if;
    ticket := encode(extensions.gen_random_bytes(32), 'hex');
    update public.product_sheet_reads r
       set state = 'reading', attempts = r.attempts + 1, error = null,
           lease_until = clock_timestamp() + interval '4 minutes',
           token_hash = encode(extensions.digest(ticket, 'sha256'), 'hex')
     where r.id = due.id;
    perform net.http_post(
      url := host || '/functions/v1/product-sheet-read',
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('read_id', due.id, 'token', ticket),
      timeout_milliseconds := 10000);
    sent := sent + 1;
  end loop;
  return sent;
end
$function$;

create or replace function public.product_sheet_read_take_v1(p_read_id uuid, p_token text)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  r public.product_sheet_reads%rowtype;
  v_input jsonb;
begin
  update public.product_sheet_reads set token_hash = null
   where id = p_read_id and state = 'reading' and lease_until > clock_timestamp()
     and token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning * into r;
  if r.id is null then return null; end if;
  v_input := public.product_sheet_read_input_internal(r.product_id, r.mode = 'try');
  if v_input is null then
    update public.product_sheet_reads set state = 'failed', error = 'sin_ficha', read_at = clock_timestamp(), lease_until = null where id = r.id;
    return null;
  end if;
  return v_input || jsonb_build_object('tenant_id', r.tenant_id, 'model', case when r.mode = 'try' then r.model end);
end
$function$;

create or replace function public.product_sheet_read_finish_v1(p_read_id uuid, p_model text, p_reading jsonb, p_error text)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  r public.product_sheet_reads%rowtype;
  fact jsonb;
  v_definition uuid;
  v_value jsonb;
  v_verdict jsonb;
  v_facts jsonb := '[]';
  v_written integer := 0;
  v_doubts text[] := '{}';
  v_pass integer;
begin
  select * into r from public.product_sheet_reads where id = p_read_id and state = 'reading' for update;
  if not found then return null; end if;
  if p_error is not null or jsonb_typeof(p_reading->'facts') is distinct from 'array' then
    update public.product_sheet_reads
       set state = case when p_error in ('sin_saldo', 'tope_mensual') then 'queued'
                        when attempts >= 3 or p_error = 'rechazo' then 'failed' else 'queued' end,
           -- Sin saldo no es culpa del producto: espera sin gastar sus intentos.
           attempts = case when p_error in ('sin_saldo', 'tope_mensual') then 0 else attempts end,
           error = coalesce(p_error, 'respuesta_invalida'), lease_until = null, model = coalesce(p_model, model),
           next_at = clock_timestamp() + case when p_error in ('sin_saldo', 'tope_mensual') then interval '6 hours' else interval '5 minutes' end
     where id = r.id;
    return jsonb_build_object('written', 0);
  end if;

  -- Dos vueltas: el dato del que depende otro puede venir después en la lista.
  for v_pass in 1..2 loop
    for fact in select value from jsonb_array_elements(p_reading->'facts') loop
      if v_pass = 2 and not exists (select from jsonb_array_elements(v_facts) f where f->>'field' = fact->>'field' and f->>'verdict' = 'rejected') then continue; end if;
      v_verdict := null;
      v_definition := public.spec_product_field_definition_internal_v1(r.tenant_id, r.product_id, fact->>'field');
      v_value := case when v_definition is not null then public.spec_value_from_words_internal(v_definition, fact->>'value') end;
      if v_value is null then
        v_verdict := jsonb_build_object('verdict', 'unreadable');
      elsif r.mode = 'try' then
        v_verdict := jsonb_build_object('verdict', 'tried');
      elsif coalesce((fact->>'sure')::boolean, false) is not true then
        v_verdict := jsonb_build_object('verdict', 'unsure');
      else
        v_verdict := public.record_product_spec_value_internal(r.tenant_id, null, 'inferred', r.product_id, fact->>'field', v_value,
          'lectura', left('Leído por el sistema: ' || coalesce(nullif(btrim(fact->>'from'), ''), 'producto'), 500), p_model);
      end if;
      if v_verdict->>'verdict' = 'recorded' then v_written := v_written + 1; end if;
      v_facts := (select coalesce(jsonb_agg(f), '[]') from jsonb_array_elements(v_facts) f where f->>'field' <> fact->>'field')
        || jsonb_strip_nulls(jsonb_build_object('field', fact->>'field', 'value', v_value, 'said', left(fact->>'value', 240), 'from', fact->>'from',
             'sure', fact->'sure', 'verdict', v_verdict->>'verdict', 'reason', left(v_verdict->>'reason', 200)));
    end loop;
  end loop;

  select coalesce(array_agg(left(btrim(d), 160)), '{}') into v_doubts
    from (select d from jsonb_array_elements_text(case when jsonb_typeof(p_reading->'doubts') = 'array' then p_reading->'doubts' else '[]' end) d
           where nullif(btrim(d), '') is not null limit 3) x;

  update public.product_sheet_reads
     set state = 'done', model = p_model, found = (p_reading - 'facts' - 'doubts') || jsonb_build_object('facts', v_facts),
         written = v_written, doubts = v_doubts,
         doubts_seen_at = case when v_doubts = doubts then doubts_seen_at end,
         error = null, lease_until = null, read_at = clock_timestamp()
   where id = r.id;
  return jsonb_build_object('written', v_written, 'doubts', cardinality(v_doubts));
end
$function$;

-- 6. Lo que ve y pide una persona ---------------------------------------------------------------------------------

create or replace function public.product_sheet_read_status_v1(p_product_id uuid)
returns jsonb
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object('state', r.state, 'written', coalesce(r.written, 0), 'readAt', r.read_at,
           'doubts', case when r.doubts_seen_at is null then to_jsonb(coalesce(r.doubts, '{}')) else '[]'::jsonb end)
    from public.products p
    join public.product_spec_bindings_internal_v1 b on b.product_id = p.id and b.tenant_id = p.tenant_id and b.template_id is not null
    left join public.product_sheet_reads r on r.product_id = p.id and r.mode = 'fill'
   where p.id = p_product_id and p.tenant_id = (select public.user_tenant_id())
     and public.product_sheet_reader_mode_internal(p.tenant_id) = 'on'
$function$;

-- La ficha que se abre con el producto trae en qué va su lectura y lo que no calzó.
create or replace function public.product_sheet_v1(p_product_id uuid)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'family', t.key,
    'family_name', t.name,
    'reading', public.product_sheet_read_status_v1(p.id),
    'rows', coalesce((
      select jsonb_agg(to_jsonb(r) order by r.section_sort_order, r.field_sort_order, r.spec_label)
      from public.product_sheet_rows_internal_v1(p.tenant_id, p.id, true) r), '[]'::jsonb))
  from public.products p
  left join public.product_spec_bindings_internal_v1 b on b.product_id = p.id
  left join public.spec_templates t on t.id = b.template_id and t.is_active
  where p.id = p_product_id and p.tenant_id = (select public.user_tenant_id()) and auth.uid() is not null
$function$;

create or replace function public.product_sheet_read_ask_v1(p_product_id uuid)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_id uuid;
begin
  if auth.uid() is null or not exists (select from public.products p where p.id = p_product_id and p.tenant_id = (select public.user_tenant_id())) then
    raise exception 'El producto no es de este taller' using errcode = '42501';
  end if;
  if public.product_sheet_read_ask_internal(p_product_id, 'person', interval '0') then
    select id into v_id from public.product_sheet_reads where product_id = p_product_id and mode = 'fill';
    perform public.dispatch_product_sheet_reads(v_id);
  end if;
  return public.product_sheet_read_status_v1(p_product_id);
end
$function$;

create or replace function public.product_sheet_doubts_seen_v1(p_product_id uuid)
returns void
language sql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  update public.product_sheet_reads set doubts_seen_at = now()
   where product_id = p_product_id and mode = 'fill' and tenant_id = (select public.user_tenant_id()) and doubts_seen_at is null
$function$;

-- 7. Permisos --------------------------------------------------------------------------------------------------------

revoke all on function public.product_sheet_reader_mode_internal(uuid) from public, anon, authenticated;
revoke all on function public.product_sheet_read_input_internal(uuid, boolean) from public, anon, authenticated;
revoke all on function public.spec_value_from_words_internal(uuid, text) from public, anon, authenticated;
revoke all on function public.record_product_spec_value_internal(uuid, uuid, text, uuid, text, jsonb, text, text, text) from public, anon, authenticated;
revoke all on function public.product_sheet_read_ask_internal(uuid, text, interval) from public, anon, authenticated;
revoke all on function public.product_sheet_read_note_internal() from public, anon, authenticated;
revoke all on function public.dispatch_product_sheet_reads(uuid) from public, anon, authenticated;
revoke all on function public.product_sheet_read_take_v1(uuid, text) from public, anon, authenticated;
revoke all on function public.product_sheet_read_finish_v1(uuid, text, jsonb, text) from public, anon, authenticated;
revoke all on function public.product_sheet_read_status_v1(uuid) from public, anon;
revoke all on function public.product_sheet_read_ask_v1(uuid) from public, anon;
revoke all on function public.product_sheet_doubts_seen_v1(uuid) from public, anon;
grant execute on function public.product_sheet_read_take_v1(uuid, text) to service_role;
grant execute on function public.product_sheet_read_finish_v1(uuid, text, jsonb, text) to service_role;
grant execute on function public.product_sheet_read_status_v1(uuid) to authenticated;
grant execute on function public.product_sheet_read_ask_v1(uuid) to authenticated;
grant execute on function public.product_sheet_doubts_seen_v1(uuid) to authenticated;

-- La hora la da la pasada única de cada minuto (20261223610000).

notify pgrst, 'reload schema';

commit;
