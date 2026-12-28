-- Lectura después de aplicar 20261229000000_the_electronic_invoice_is_read.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.claim_mail_tax_file_v1()', 'public.save_mail_tax_file_v1(uuid,text,text,text)', 'public.mail_tax_file_apply_internal(uuid)',
      'public.tax_document_supplier_internal(uuid,text,text,uuid)', 'public.tax_documents_read_internal(text)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and not has_table_privilege('authenticated', 'public.mail_tax_files', 'select') and not has_table_privilege('anon', 'public.mail_tax_files', 'select')
  and has_function_privilege('service_role', 'public.claim_mail_tax_file_v1()', 'execute')
  and has_function_privilege('service_role', 'public.save_mail_tax_file_v1(uuid,text,text,text)', 'execute')
  then 1 else 0 end) as solo_el_servidor;
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.mail_tax_files'::regclass)
  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%mail_tax_files%'
  then 1 else 0 end) as cerrada_y_con_politica;
-- Una factura chica, con la norma en la raíz y una firma al lado, se lee.
select 1/(case when public.tax_documents_read_internal('<?xml version="1.0" encoding="ISO-8859-1"?><EnvioDTE xmlns="http://www.sii.cl/SiiDte" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.sii.cl/SiiDte EnvioDTE_v10.xsd"><SetDTE><DTE><Documento><Encabezado><IdDoc><TipoDTE>33</TipoDTE><Folio>15</Folio><FchEmis>2026-12-01</FchEmis></IdDoc><Emisor><RUTEmisor>1-9</RUTEmisor><RznSoc>A &amp; B</RznSoc></Emisor><Receptor><RUTRecep>2-7</RUTRecep></Receptor><Totales><MntNeto>100</MntNeto><IVA>19</IVA><MntTotal>119</MntTotal></Totales></Encabezado><Detalle><NmbItem>CADENA</NmbItem><QtyItem>2</QtyItem><PrcItem>50</PrcItem><MontoItem>100</MontoItem></Detalle></Documento><Signature xmlns="http://www.w3.org/2000/09/xmldsig#"/></DTE></SetDTE></EnvioDTE>')
    = '[{"type":"33","folio":"15","issued_on":"2026-12-01","issuer_rut":"19","issuer_name":"A & B","receiver_rut":"27","net":100,"tax":19,"total":119,"lines":[{"n":1,"name":"CADENA","quantity":2,"price":50,"amount":100}]}]'::jsonb
  then 1 else 0 end) as se_lee;
select 1/(case when public.tax_documents_read_internal('<a><b></a>') is null and public.tax_documents_read_internal('hola') is null then 1 else 0 end) as lo_demas_no;
