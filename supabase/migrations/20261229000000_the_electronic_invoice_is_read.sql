-- La factura electrónica que manda un proveedor por correo se lee entera (2026-12-28).
--
-- Es el mismo documento que recibe el SII: folio, fecha, cada producto con su código,
-- su cantidad y su precio. Comercial Ciclo y TeknoBike la mandan desde octubre, y el
-- ERP sólo leía el número escrito en el correo. `mail-sync` baja el archivo tal como
-- viene, aquí se guarda y se lee, y queda en `received_tax_documents`, que es donde
-- van los documentos recibidos desde 20260808210000 y estaba vacía.
--
-- Nada se registra ni se paga con esto: 20261229010000 la une a su pedido, y una
-- persona ingresa la caja.

set lock_timeout = '5s';

-- 1. El archivo --------------------------------------------------------------------

create table if not exists public.mail_tax_files (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  message_id uuid references public.mail_messages(id) on delete set null,
  part text not null,
  filename text,
  received_at timestamptz not null,
  xml text,
  documents integer not null default 0,
  tries integer not null default 0,
  asked_at timestamptz,
  read_at timestamptz,
  error text,
  unique (message_id, part),
  constraint mail_tax_files_size check (length(xml) <= 4000000)
);
comment on table public.mail_tax_files is
  'La factura electrónica que llegó por correo, tal como la mandó el proveedor. La lee tax_documents_read_internal.';
alter table public.mail_tax_files enable row level security;
revoke all on table public.mail_tax_files from public, anon, authenticated;
create index if not exists mail_tax_files_tenant_idx on public.mail_tax_files (tenant_id, received_at desc);

-- Como el correo del que salió: no se recupera con el taller.
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''mail_messages''';
begin
  if source like '%mail_tax_files%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''mail_tax_files''');
end
$policy$;

-- 2. Leerla ------------------------------------------------------------------------

create or replace function public.tax_number_internal(p_text text)
returns numeric
language sql
immutable parallel safe
set search_path = pg_catalog
as $$
  select case
    when btrim(p_text) ~ '^-?[0-9]{1,15}(\.[0-9]{1,8})?$' then btrim(p_text)::numeric
    when btrim(p_text) ~ '^-?[0-9]{1,15},[0-9]{1,8}$' then replace(btrim(p_text), ',', '.')::numeric
  end
$$;

create or replace function public.tax_day_internal(p_text text)
returns date
language sql
immutable parallel safe
set search_path = pg_catalog
as $$
  select case when p_text ~ '^20[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])'
              then to_date(left(p_text, 10), 'YYYY-MM-DD') end
$$;

-- Los documentos de un envío, con sus líneas. Nulo si no es un envío del SII: un
-- XML cualquiera no detiene la lectura del correo.
create or replace function public.tax_documents_read_internal(p_xml text)
returns jsonb
language plpgsql
immutable
set search_path = pg_catalog, public
as $$
declare
  v_text text := p_xml;
  v_read jsonb;
begin
  if v_text is null or v_text ~* '<!(doctype|entity)' then return null; end if;
  -- El nombre de la norma va en la raíz y se hereda: sin él, cada ruta se lee sola.
  v_text := regexp_replace(v_text, '^[^<]*<\?xml[^>]*\?>', '');
  v_text := regexp_replace(v_text, '\s(xmlns(:[A-Za-z0-9_]+)?|[A-Za-z0-9_]+:schemaLocation)\s*=\s*("[^"]*"|''[^'']*'')', '', 'g');
  begin
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'type', btrim(head.kind), 'folio', btrim(head.folio),
             'issued_on', public.tax_day_internal(head.issued), 'due_on', public.tax_day_internal(head.due),
             'payment', nullif(btrim(head.payment), ''),
             'issuer_rut', public.mail_rut_key_internal(head.issuer_rut),
             'issuer_name', nullif(btrim(coalesce(head.issuer_name, head.issuer_short)), ''),
             'receiver_rut', public.mail_rut_key_internal(head.receiver_rut),
             'net', public.tax_number_internal(head.net), 'exempt', public.tax_number_internal(head.exempt),
             'tax', public.tax_number_internal(head.tax), 'total', public.tax_number_internal(head.total),
             'lines', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'n', line.n, 'code', nullif(btrim(coalesce(line.own_code, line.code_1)), ''),
                        'codes', (select jsonb_agg(distinct btrim(c)) from unnest(array[line.own_code, line.code_1, line.code_2, line.code_3]) c where btrim(c) <> ''),
                        'name', nullif(btrim(regexp_replace(line.name, '\s+', ' ', 'g')), ''),
                        'detail', nullif(btrim(regexp_replace(line.detail, '\s+', ' ', 'g')), ''),
                        'quantity', public.tax_number_internal(line.quantity), 'measure', nullif(btrim(line.measure), ''),
                        'price', public.tax_number_internal(line.price), 'discount', public.tax_number_internal(line.discount),
                        'surcharge', public.tax_number_internal(line.surcharge), 'amount', public.tax_number_internal(line.amount)))
                      order by line.n)
                 from xmltable('/Documento/Detalle' passing sent.doc columns
                        n for ordinality, name text path 'NmbItem', detail text path 'DscItem',
                        own_code text path 'CdgItem[starts-with(translate(TpoCodigo, "int", "INT"), "INT")][1]/VlrCodigo',
                        code_1 text path 'CdgItem[1]/VlrCodigo', code_2 text path 'CdgItem[2]/VlrCodigo', code_3 text path 'CdgItem[3]/VlrCodigo',
                        quantity text path 'QtyItem', measure text path 'UnmdItem', price text path 'PrcItem',
                        discount text path 'DescuentoMonto', surcharge text path 'RecargoMonto', amount text path 'MontoItem') line),
             'adjustments', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', btrim(adj.kind), 'unit', btrim(adj.unit),
                        'value', public.tax_number_internal(adj.amount), 'reason', nullif(btrim(adj.reason), ''))))
                 from xmltable('/Documento/DscRcgGlobal' passing sent.doc columns
                        kind text path 'TpoMov', unit text path 'TpoValor', amount text path 'ValorDR', reason text path 'GlosaDR') adj),
             'references', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('type', btrim(ref.kind), 'folio', nullif(btrim(ref.folio), ''),
                        'on', public.tax_day_internal(ref.day), 'reason', nullif(btrim(ref.reason), ''))))
                 from xmltable('/Documento/Referencia' passing sent.doc columns
                        kind text path 'TpoDocRef', folio text path 'FolioRef', day text path 'FchRef', reason text path 'RazonRef') ref)))
             order by sent.n)
      into v_read
      from unnest(xpath('//Documento', xmlparse(document v_text))) with ordinality as sent(doc, n)
      cross join lateral xmltable('/Documento/Encabezado' passing sent.doc columns
        kind text path 'IdDoc/TipoDTE', folio text path 'IdDoc/Folio', issued text path 'IdDoc/FchEmis', due text path 'IdDoc/FchVenc',
        payment text path 'IdDoc/FmaPago', issuer_rut text path 'Emisor/RUTEmisor', issuer_name text path 'Emisor/RznSoc',
        issuer_short text path 'Emisor/RznSocEmisor', receiver_rut text path 'Receptor/RUTRecep',
        net text path 'Totales/MntNeto', exempt text path 'Totales/MntExe', tax text path 'Totales/IVA', total text path 'Totales/MntTotal') head
     where btrim(head.kind) ~ '^[0-9]{2,3}$' and btrim(head.folio) ~ '^[0-9]{1,10}$';
  exception when others then
    return null;
  end;
  return v_read;
end
$$;

-- 3. Pedirla y guardarla -----------------------------------------------------------

-- La siguiente que falta. Cada archivo se pide hasta cinco veces, con diez minutos
-- entre una y otra: un correo que Gmail no entrega no detiene a los demás.
create or replace function public.claim_mail_tax_file_v1()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_next record;
begin
  select msg.tenant_id, msg.id as message_id, msg.received_at, file.part, file.filename into v_next
    from public.mail_messages msg
    join public.mail_mailboxes box on box.id = msg.mailbox_id and box.tenant_id = msg.tenant_id and box.is_active
    cross join lateral (
      select coalesce(nullif(btrim(x->>'part_id'), ''), nullif(btrim(x->>'attachment_id'), '')) as part, x->>'filename' as filename,
             coalesce(public.tax_number_internal(x->>'size'), 0) as size
        from jsonb_array_elements(case when jsonb_typeof(msg.attachments) = 'array' then msg.attachments else '[]'::jsonb end) x) file
   where msg.has_attachments and msg.direction = 'in' and msg.received_at > now() - interval '400 days'
     and file.part is not null and lower(file.filename) like '%.xml' and file.size <= 3000000
     and not exists (
       select 1 from public.mail_tax_files seen
        where seen.message_id = msg.id and seen.part = file.part
          and (seen.read_at is not null or seen.tries >= 5 or seen.asked_at > now() - interval '10 minutes'))
   order by msg.received_at desc, msg.id, file.part
   limit 1;
  if not found then return null; end if;
  insert into public.mail_tax_files as f (tenant_id, message_id, part, filename, received_at, tries, asked_at)
  values (v_next.tenant_id, v_next.message_id, v_next.part, left(v_next.filename, 200), v_next.received_at, 1, clock_timestamp())
  on conflict (message_id, part) do update set tries = f.tries + 1, asked_at = clock_timestamp();
  return jsonb_build_object('tenant_id', v_next.tenant_id, 'message_id', v_next.message_id, 'part', v_next.part);
end
$$;

-- De quién es: por el RUT del documento. Si la ficha del proveedor no lo tiene, por
-- quien mandó el correo, siempre que el nombre se parezca; ahí queda anotado, porque
-- un mismo emisor de correos puede mandar las facturas de varios.
create or replace function public.tax_document_supplier_internal(p_tenant_id uuid, p_rut text, p_name text, p_message_id uuid)
returns uuid
language plpgsql
stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_ids uuid[];
  v_id uuid;
begin
  select array_agg(s.id) into v_ids from public.suppliers s
   where s.tenant_id = p_tenant_id and public.mail_rut_key_internal(s.rut) = p_rut;
  if cardinality(v_ids) = 1 then return v_ids[1]; end if;
  if cardinality(v_ids) > 1 then return null; end if;
  select s.id into v_id
    from public.mail_messages msg
    join public.suppliers s on s.id = msg.sender_party_id and s.tenant_id = msg.tenant_id
   where msg.id = p_message_id and msg.tenant_id = p_tenant_id and msg.sender_party_type = 'supplier'
     and public.mail_rut_key_internal(s.rut) is null
     and exists (
       select 1 from unnest(array[s.name, s.trade_name, s.legal_name] || coalesce(s.aliases, '{}')) known
        where length(regexp_replace(public.mail_fold_internal(known), '[^a-z0-9]', '', 'g')) >= 3
          and position(regexp_replace(public.mail_fold_internal(known), '[^a-z0-9]', '', 'g')
                       in regexp_replace(public.mail_fold_internal(p_name), '[^a-z0-9]', '', 'g')) > 0);
  return v_id;
end
$$;

-- Los documentos de un archivo, cada uno una vez. Los que no son para el taller, o
-- de alguien que no es su proveedor, quedan sólo en el archivo.
create or replace function public.mail_tax_file_apply_internal(p_file_id uuid)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_file public.mail_tax_files%rowtype;
  v_doc jsonb;
  v_supplier uuid;
  v_party uuid;
  v_saved integer := 0;
begin
  select f.* into v_file from public.mail_tax_files f where f.id = p_file_id for update;
  if not found then return 0; end if;
  for v_doc in select d from jsonb_array_elements(coalesce(public.tax_documents_read_internal(v_file.xml), '[]'::jsonb)) d
  loop
    continue when not exists (
      select 1 from public.companies c
       where c.tenant_id = v_file.tenant_id
         and v_doc->>'receiver_rut' in (public.mail_rut_key_internal(c.tax_id), public.mail_rut_key_internal(c.rut)));
    v_supplier := public.tax_document_supplier_internal(v_file.tenant_id, v_doc->>'issuer_rut', v_doc->>'issuer_name', v_file.message_id);
    continue when v_supplier is null;
    select s.party_id into v_party from public.suppliers s where s.id = v_supplier and s.tenant_id = v_file.tenant_id;
    continue when v_party is null;
    update public.suppliers s
       set rut = regexp_replace(v_doc->>'issuer_rut', '^(.*)(.)$', '\1-\2')
     where s.id = v_supplier and s.tenant_id = v_file.tenant_id and nullif(btrim(s.rut), '') is null;
    insert into public.received_tax_documents (
      tenant_id, issuer_party_id, supplier_id, document_type_code, normalized_folio, display_folio, issued_on, received_at,
      net_amount, exempt_amount, tax_amount, total_amount, status, source, metadata)
    values (
      v_file.tenant_id, v_party, v_supplier, v_doc->>'type', v_doc->>'folio', v_doc->>'folio', (v_doc->>'issued_on')::date, v_file.received_at,
      coalesce((v_doc->>'net')::numeric, 0), coalesce((v_doc->>'exempt')::numeric, 0), coalesce((v_doc->>'tax')::numeric, 0),
      coalesce((v_doc->>'total')::numeric, 0), 'captured', 'integration',
      jsonb_strip_nulls(jsonb_build_object('file', v_file.id, 'message', v_file.message_id, 'due_on', v_doc->'due_on', 'payment', v_doc->'payment',
        'lines', v_doc->'lines', 'adjustments', v_doc->'adjustments', 'references', v_doc->'references')))
    on conflict (tenant_id, issuer_party_id, document_type_code, normalized_folio) do nothing;
    if found then v_saved := v_saved + 1; end if;
  end loop;
  return v_saved;
end
$$;

create or replace function public.save_mail_tax_file_v1(p_message_id uuid, p_part text, p_xml text, p_error text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid;
  v_read jsonb;
begin
  select f.id into v_id from public.mail_tax_files f where f.message_id = p_message_id and f.part = p_part for update;
  if not found then raise exception 'mail_tax_file_unknown' using errcode = 'P0002'; end if;
  if nullif(btrim(coalesce(p_xml, '')), '') is null then
    update public.mail_tax_files f set error = left(coalesce(nullif(btrim(p_error), ''), 'sin contenido'), 300) where f.id = v_id;
    return jsonb_build_object('read', false);
  end if;
  v_read := public.tax_documents_read_internal(p_xml);
  update public.mail_tax_files f
     set xml = p_xml, documents = coalesce(jsonb_array_length(v_read), 0), read_at = clock_timestamp(),
         error = case when v_read is null then 'no es un envío del SII' end
   where f.id = v_id;
  return jsonb_build_object('read', v_read is not null, 'saved', public.mail_tax_file_apply_internal(v_id));
end
$$;

revoke all on function
  public.tax_number_internal(text), public.tax_day_internal(text), public.tax_documents_read_internal(text),
  public.claim_mail_tax_file_v1(), public.tax_document_supplier_internal(uuid, text, text, uuid),
  public.mail_tax_file_apply_internal(uuid), public.save_mail_tax_file_v1(uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.claim_mail_tax_file_v1(), public.save_mail_tax_file_v1(uuid, text, text, text) to service_role;

comment on function public.tax_documents_read_internal(text) is
  'Una factura electrónica chilena (envío del SII) como datos: encabezado, líneas con su código, descuentos y referencias. Nulo si no es eso.';
comment on function public.claim_mail_tax_file_v1() is 'La siguiente factura electrónica del correo que falta bajar (mail-sync).';
comment on function public.save_mail_tax_file_v1(uuid, text, text, text) is 'Guarda el archivo que bajó mail-sync, lo lee y deja sus documentos en received_tax_documents.';
