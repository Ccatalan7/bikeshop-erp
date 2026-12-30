-- La historia no repite: un aviso que salió por WhatsApp y por correo es uno, y dice por dónde.
--
-- Al leerla con 262 cosas reales (29-12-2026), 37 avisos se leían dos veces seguidas, iguales, porque cada vía es una
-- fila; en 219 de 550 facturas «Creada» quedaba encima del pago hecho en el mismo guardado; y un pedido con dos
-- facturas decía dos veces lo mismo, sin el monto que las distingue.
--
-- Cambia lecturas; no toca ninguna tabla. Contrato: docs/architecture/quien-hizo-cada-cambio.md.
-- Prueba: supabase/tests/one_story_per_thing.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231191000_a_notice_is_told_once.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.change_events_job_internal(uuid,uuid[])', jsonb_build_array(
  jsonb_build_array($a$  select j.id::text, 'notice:' || n.id, n.sent_at, 'notice', n.kind, null, null, null, null, n.channel, null,
         '{"kind": "system", "source": "rule"}'::jsonb, null, false, true
    from jobs j
    join public.workshop_customer_notices n on n.tenant_id = p_tenant_id and n.job_id = j.id
   where n.state = 'sent' and n.sent_at is not null
$a$,
$b$  -- Por WhatsApp y por correo es un aviso, a la hora del primero que salió.
  select j.id::text, 'notice:' || (array_agg(n.id order by n.sent_at, n.id))[1], min(n.sent_at), 'notice', n.kind, null, null, null,
         null, string_agg(distinct n.channel, ',' order by n.channel desc), null,
         '{"kind": "system", "source": "rule"}'::jsonb, null, false, true
    from jobs j
    join public.workshop_customer_notices n on n.tenant_id = p_tenant_id and n.job_id = j.id
   where n.state = 'sent' and n.sent_at is not null
   group by j.id, n.kind, n.occurrence
$b$)));

select pg_temp.patch_function('public.change_events_invoice_internal(uuid,uuid[])', jsonb_build_array(
  jsonb_build_array($a$  select o.document_id::text, 'invoice:' || o.id, o.started_at, 'created', null, null, o.new_status,
$a$,
$b$  -- La hora de la factura: la de su anotación termina hasta un segundo después del pago hecho en el mismo guardado.
  select o.document_id::text, 'invoice:' || o.id,
         coalesce((select i.created_at from public.sales_invoices i where i.id = o.document_id and i.tenant_id = p_tenant_id), o.started_at),
         'created', null, null, o.new_status,
$b$)));

select pg_temp.patch_function('public.change_events_order_internal(uuid,uuid[])', jsonb_build_array(
  jsonb_build_array($a$         e.kind, null, null, null::numeric, null, null, null::integer,
$a$,
$b$         e.kind, null, null,
         -- Dos facturas de un mismo pedido se distinguen por su monto.
         case when e.source_type = 'purchase_invoice' and e.source_id ~ '^[0-9a-f-]{36}$' then
           (select i.total from public.purchase_invoices i where i.id = e.source_id::uuid and i.tenant_id = p_tenant_id) end,
         null, null, null::integer,
$b$)));

-- Lo que se guardó junto tiene la misma hora: crearlo fue lo primero.
select pg_temp.patch_function('public.change_history_v1(text,text,timestamptz,integer)', jsonb_build_array(
  jsonb_build_array($a$     order by f.at desc, f.event_id desc
$a$,
$b$     order by f.at desc, (f.aspect = 'created'), f.event_id desc
$b$),
  jsonb_build_array($a$           order by p.at desc, p.event_id desc)
$a$,
$b$           order by p.at desc, (p.aspect = 'created'), p.event_id desc)
$b$)));

commit;
