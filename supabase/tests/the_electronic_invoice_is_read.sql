-- La factura electrónica del correo se lee entera (20261229000000). Datos
-- sintéticos, con rollback.
--   * Un envío del SII queda como datos: folio, fecha, líneas con su código.
--   * Cualquier otra cosa no detiene nada.
--   * Cada archivo se pide hasta cinco veces y se guarda una.
--   * El proveedor se reconoce por su RUT; sin él, por quien mandó y su nombre.
begin;
select no_plan();
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'fac70000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.s(n text) returns uuid language sql immutable as $$ select ('fac70000-0000-4000-8000-0000000003' || n)::uuid $$;
create function pg_temp.m(n text) returns uuid language sql immutable as $$ select ('fac70000-0000-4000-8000-0000000005' || n)::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.t(), 'Taller Factura', 'factura@example.invalid', 'America/Santiago', true);
insert into public.companies (tenant_id, name, tax_id, is_default) values (pg_temp.t(), 'Taller Factura SpA', '77.111.222-3', true);
insert into public.suppliers (id, tenant_id, name, rut, is_active) values
  (pg_temp.s('01'), pg_temp.t(), 'Mayorista Uno', '76.000.111-K', true),
  (pg_temp.s('02'), pg_temp.t(), 'RepuestoSur', null, true),
  (pg_temp.s('03'), pg_temp.t(), 'Otra Firma', null, true);
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('fac70000-0000-4000-8000-0000000000a1', pg_temp.t(), 'gmail', 'taller@factura.example', true),
  ('fac70000-0000-4000-8000-0000000000a2', pg_temp.t(), 'zoho', 'apagada@factura.example', false);
insert into public.mail_senders (tenant_id, match_type, match_value, party_type, party_id, label, source)
select pg_temp.t(), 'address', 'dte' || n || '@emisor.example', 'supplier', pg_temp.s(n), 'Emisor ' || n, 'supplier' from unnest(array['01', '02', '03']) n;
create function pg_temp.correo(p_id text, p_hace interval, p_from text, p_files jsonb, p_box text default 'a1')
returns void language sql as $$
  insert into public.mail_messages (id, tenant_id, mailbox_id, provider_message_id, direction, kind, from_address, subject, received_at, has_attachments, attachments)
  values (pg_temp.m(p_id), pg_temp.t(), ('fac70000-0000-4000-8000-0000000000' || p_box)::uuid, 'factura-' || p_id, 'in', 'supplier_invoice',
    'dte' || p_from || '@emisor.example', 'Envío de Documento Electrónico', now() - p_hace, jsonb_array_length(p_files) > 0, p_files)
$$;

create function pg_temp.detalle(p_n integer, p_code text, p_name text, p_qty text, p_price text, p_amount text, p_more text default '') returns text
language sql immutable as $$
  select '<Detalle><NroLinDet>' || p_n || '</NroLinDet><CdgItem><TpoCodigo>EAN13</TpoCodigo><VlrCodigo>78000' || p_n || '</VlrCodigo></CdgItem>'
      || '<CdgItem><TpoCodigo>INT1</TpoCodigo><VlrCodigo>' || p_code || '</VlrCodigo></CdgItem><NmbItem>' || p_name || '</NmbItem>'
      || '<QtyItem>' || p_qty || '</QtyItem><UnmdItem>UN</UnmdItem><PrcItem>' || p_price || '</PrcItem>' || p_more || '<MontoItem>' || p_amount || '</MontoItem></Detalle>' $$;
create function pg_temp.documento(p_type text, p_folio text, p_rut text, p_name text, p_to text, p_net text, p_tax text, p_total text, p_lines text, p_more text default '')
returns text language sql immutable as $$
  select '<DTE version="1.0"><Documento ID="F' || p_folio || 'T' || p_type || '"><Encabezado><IdDoc><TipoDTE>' || p_type || '</TipoDTE><Folio>' || p_folio
      || '</Folio><FchEmis>2026-11-26</FchEmis><FmaPago>2</FmaPago><FchVenc>2026-12-26</FchVenc></IdDoc><Emisor><RUTEmisor>' || p_rut || '</RUTEmisor><RznSoc>' || p_name
      || '</RznSoc><GiroEmis>VENTA</GiroEmis></Emisor><Receptor><RUTRecep>' || p_to || '</RUTRecep><RznSocRecep>TALLER</RznSocRecep></Receptor><Totales><MntNeto>'
      || p_net || '</MntNeto><TasaIVA>19</TasaIVA><IVA>' || p_tax || '</IVA><MntTotal>' || p_total || '</MntTotal></Totales></Encabezado>' || p_lines || p_more
      || '<TED version="1.0"><DD><RE>1-9</RE><TD>' || p_type || '</TD><F>1</F><MNT>1</MNT></DD></TED></Documento>'
      || '<Signature xmlns="http://www.w3.org/2000/09/xmldsig#"><SignedInfo/></Signature></DTE>' $$;
create function pg_temp.envio(p_docs text) returns text language sql immutable as $$
  select '<?xml version="1.0" encoding="ISO-8859-1"?>' || chr(10)
      || '<EnvioDTE xmlns="http://www.sii.cl/SiiDte" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.sii.cl/SiiDte EnvioDTE_v10.xsd" version="1.0">'
      || '<SetDTE ID="SetDoc"><Caratula version="1.0"><RutEmisor>1-9</RutEmisor></Caratula>' || p_docs || '</SetDTE></EnvioDTE>' $$;

-- 1. Leerla ------------------------------------------------------------------------

select is(public.tax_documents_read_internal(pg_temp.envio(pg_temp.documento('33', '146853', '76000111-K', 'MAYORISTA UNO &amp; CIA. LTDA.', '77111222-3', '27000', '5130', '32130',
  pg_temp.detalle(1, 'CB-01', 'CÁMARA  29 x 2.1 &quot;AUTO&quot;', '10.000000', '1500', '15000')
  || pg_temp.detalle(2, 'PT-7', 'PASTILLAS', '4', '4000', '15000', '<DescuentoMonto>1000</DescuentoMonto>'),
  '<DscRcgGlobal><NroLinDR>1</NroLinDR><TpoMov>D</TpoMov><GlosaDR>Convenio</GlosaDR><TpoValor>%</TpoValor><ValorDR>10</ValorDR></DscRcgGlobal>'
  || '<Referencia><NroLinRef>1</NroLinRef><TpoDocRef>801</TpoDocRef><FolioRef>33434</FolioRef><FchRef>2026-11-20</FchRef></Referencia>'))),
  '[{"type":"33","folio":"146853","issued_on":"2026-11-26","due_on":"2026-12-26","payment":"2","issuer_rut":"76000111K","issuer_name":"MAYORISTA UNO & CIA. LTDA.",
     "receiver_rut":"771112223","net":27000,"tax":5130,"total":32130,
     "lines":[{"n":1,"code":"CB-01","codes":["780001","CB-01"],"name":"CÁMARA 29 x 2.1 \"AUTO\"","quantity":10.000000,"measure":"UN","price":1500,"amount":15000},
              {"n":2,"code":"PT-7","codes":["780002","PT-7"],"name":"PASTILLAS","quantity":4,"measure":"UN","price":4000,"discount":1000,"amount":15000}],
     "adjustments":[{"kind":"D","unit":"%","value":10,"reason":"Convenio"}],
     "references":[{"type":"801","folio":"33434","on":"2026-11-20"}]}]'::jsonb, 'el documento queda entero, con lo que dice y no lo que dice su timbre');
select is(jsonb_array_length(public.tax_documents_read_internal(pg_temp.envio(
    pg_temp.documento('33', '1', '76000111-K', 'UNO', '77111222-3', '1', '0', '1', pg_temp.detalle(1, 'A', 'A', '1', '1', '1'))
    || pg_temp.documento('61', '2', '76000111-K', 'UNO', '77111222-3', '1', '0', '1', '')))), 2, 'un envío trae los que traiga');
select is(public.tax_documents_read_internal(replace(pg_temp.envio(pg_temp.documento('33', '7', '76000111-K', 'UNO', '77111222-3', '1,5', '0', '1', pg_temp.detalle(1, 'A', 'A', '2,5', '1', '1'))), 'INT1', 'Interno')) #>> '{0,lines,0,quantity}',
  '2.5', 'la coma decimal también se entiende');
select is(public.tax_documents_read_internal('<?xml version="1.0"?><!DOCTYPE a [<!ENTITY b "c">]><a>&b;</a>'), null, 'nada con entidades propias');
select is(public.tax_documents_read_internal('<a><b></a>'), null, 'un XML roto no detiene la lectura');
select is(public.tax_documents_read_internal('<rss><item>hola</item></rss>'), null, 'uno que no es factura, tampoco');
select is(public.tax_documents_read_internal('no soy un xml'), null, 'ni un texto cualquiera');
select is(public.tax_documents_read_internal(null), null, 'ni nada');

-- 2. Pedirla -----------------------------------------------------------------------

select is(public.claim_mail_tax_file_v1(), null, 'sin correos no hay qué bajar');
select pg_temp.correo('11', interval '2 days', '01', '[{"part_id":"1","filename":"DTE_33_52947.XML","mime_type":"text/xml","size":5000,"attachment_id":"g1"},{"part_id":"2","filename":"factura.pdf","mime_type":"application/pdf","size":5000,"attachment_id":"g2"}]');
select pg_temp.correo('12', interval '1 day', '02', '[{"filename":"dte1.xml","mime_type":"application/octet-stream","size":5000,"attachment_id":"g3"}]');
select pg_temp.correo('13', interval '1 hour', '02', '[{"part_id":"1","filename":"dte9.xml","size":5000}]', 'a2');
select pg_temp.correo('14', interval '500 days', '02', '[{"part_id":"1","filename":"viejo.xml","size":5000}]');
select pg_temp.correo('15', interval '1 hour', '02', '[{"part_id":"1","filename":"enorme.xml","size":9000000}]');
select is(public.claim_mail_tax_file_v1(), jsonb_build_object('tenant_id', pg_temp.t(), 'message_id', pg_temp.m('12'), 'part', 'g3'), 'primero la última que llegó');
select is(public.claim_mail_tax_file_v1(), jsonb_build_object('tenant_id', pg_temp.t(), 'message_id', pg_temp.m('11'), 'part', '1'), 'después la anterior; el PDF, la casilla apagada, la vieja y la enorme no van');
select is(public.claim_mail_tax_file_v1(), null, 'la que se está bajando no se pide de nuevo');
select is(public.save_mail_tax_file_v1(pg_temp.m('12'), 'g3', null, 'Gmail 503'), '{"read":false}'::jsonb, 'una que no se pudo bajar queda anotada');
select is((select count(*) from public.mail_tax_files where error = 'Gmail 503' and read_at is null), 1::bigint, 'con su motivo');
update public.mail_tax_files set asked_at = now() - interval '11 minutes';
select is(public.claim_mail_tax_file_v1() ->> 'part', 'g3', 'y se intenta de nuevo');
update public.mail_tax_files set tries = 5, asked_at = now() - interval '1 day' where part = 'g3';
update public.mail_tax_files set asked_at = now() where part = '1';
select is(public.claim_mail_tax_file_v1(), null, 'hasta cinco veces');

-- 3. Guardarla ---------------------------------------------------------------------

select is(public.save_mail_tax_file_v1(pg_temp.m('11'), '1', pg_temp.envio(pg_temp.documento('33', '52947', '76000111-K', 'MAYORISTA UNO LTDA', '77111222-3', '15000', '2850', '17850',
  pg_temp.detalle(1, 'CB-01', 'CAMARA', '10', '1500', '15000'))), null), '{"read":true,"saved":1}'::jsonb, 'la del proveedor con su RUT queda guardada');
select results_eq($$ select supplier_id, document_type_code, normalized_folio, issued_on, net_amount::integer, tax_amount::integer, total_amount::integer, status, source, metadata #>> '{lines,0,code}'
    from public.received_tax_documents where tenant_id = pg_temp.t() $$,
  $$ values (pg_temp.s('01'), '33', '52947', '2026-11-26'::date, 15000, 2850, 17850, 'captured', 'integration', 'CB-01') $$, 'con su folio, su fecha y sus líneas');
select is(public.save_mail_tax_file_v1(pg_temp.m('11'), '1', pg_temp.envio(pg_temp.documento('33', '52947', '76000111-K', 'MAYORISTA UNO LTDA', '77111222-3', '15000', '2850', '17850', '')), null),
  '{"read":true,"saved":0}'::jsonb, 'la misma no entra dos veces');
select is(public.save_mail_tax_file_v1(pg_temp.m('12'), 'g3', pg_temp.envio(pg_temp.documento('33', '900', '78000222-1', 'COMERCIAL REPUESTO SUR SPA', '77111222-3', '100', '19', '119', '')), null),
  '{"read":true,"saved":1}'::jsonb, 'sin RUT en la ficha se reconoce por quien mandó y su nombre');
select is((select rut from public.suppliers where id = pg_temp.s('02')), '78000222-1', 'y la ficha queda con su RUT');
select pg_temp.correo('16', interval '3 hours', '02', '[{"part_id":"1","filename":"a.xml","size":900}]');
select pg_temp.correo('17', interval '2 hours', '03', '[{"part_id":"1","filename":"b.xml","size":900}]');
select pg_temp.correo('18', interval '1 hours', '99', '[{"part_id":"1","filename":"c.xml","size":900}]');
insert into public.mail_tax_files (tenant_id, message_id, part, received_at) select pg_temp.t(), pg_temp.m(n), '1', now() from unnest(array['16', '17', '18']) n;
select is(public.save_mail_tax_file_v1(pg_temp.m('16'), '1', pg_temp.envio(pg_temp.documento('33', '901', '79000333-2', 'TERCERO SA', '77111222-3', '100', '19', '119', '')), null) ->> 'saved', '0',
  'el mismo correo con la factura de otra firma no se le carga a ese proveedor');
select is(public.save_mail_tax_file_v1(pg_temp.m('17'), '1', pg_temp.envio(pg_temp.documento('33', '902', '79000333-2', 'TERCERO SA', '77111222-3', '100', '19', '119', '')), null) ->> 'saved', '0',
  'ni a uno sin RUT cuyo nombre no se parece');
select is((select rut from public.suppliers where id = pg_temp.s('03')), null, 'que sigue sin RUT');
select is(public.save_mail_tax_file_v1(pg_temp.m('18'), '1', pg_temp.envio(pg_temp.documento('33', '903', '76000111-K', 'MAYORISTA UNO LTDA', '99999999-9', '100', '19', '119', '')), null) ->> 'saved', '0',
  'la que no viene a nombre del taller tampoco');
select is(public.save_mail_tax_file_v1(pg_temp.m('18'), '1', '<a>otra cosa</a>', null), '{"read":false,"saved":0}'::jsonb, 'y lo que no es factura queda anotado');
select throws_ok($$ select public.save_mail_tax_file_v1(pg_temp.m('11'), 'nadie', 'x', null) $$, 'P0002', 'mail_tax_file_unknown', 'sólo se guarda lo que se pidió');

-- 4. Quién puede -------------------------------------------------------------------

select is((select count(*) from unnest(array['anon', 'authenticated']) r, unnest(array['public.claim_mail_tax_file_v1()', 'public.save_mail_tax_file_v1(uuid,text,text,text)',
    'public.mail_tax_file_apply_internal(uuid)', 'public.tax_document_supplier_internal(uuid,text,text,uuid)', 'public.tax_documents_read_internal(text)']) f
  where has_function_privilege(r, f, 'execute')), 0::bigint, 'sólo el servidor');
select ok(not has_table_privilege('authenticated', 'public.mail_tax_files', 'select'), 'el archivo no se lee desde la app');
select ok(exists (select 1 from public.workshop_backup_policy_internal() where table_name = 'mail_tax_files'), 'la recuperación del taller sabe de la tabla');

select * from finish();
rollback;
