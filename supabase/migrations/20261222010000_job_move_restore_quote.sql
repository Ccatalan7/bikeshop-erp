-- Al abrir el cobro, la factura puede convertir el presupuesto aun sin
-- cambio de estado. Deshacer necesita los identificadores originales, no
-- la versión normalizada que vuelve de la factura ni la foto del último sí.
begin;
set local lock_timeout = '5s';

-- Sólo se llama tras comprobar el recibo privado, las filas bloqueadas,
-- la huella y la vigencia en job_move_revert_internal_v1.
create or replace function public.job_move_restore_source_internal_v1(
  p_tenant_id uuid, p_job_id uuid, p_source jsonb
) returns void language plpgsql security invoker
set search_path = pg_catalog, public, pg_temp
as $$
declare
  prior public.mechanic_jobs%rowtype;
  current_job public.mechanic_jobs%rowtype;
  old_mode text := current_setting('app.mechanic_job_mode_rpc',true);
  old_sync text := current_setting('app.syncing_invoice_status_to_job',true);
  received_link uuid;
  dependency record;
  in_use boolean;
  rows_before jsonb := p_source->'items';
begin
  select * into strict prior from jsonb_populate_record(null::public.mechanic_jobs,p_source->'job');
  select * into strict current_job from public.mechanic_jobs
   where tenant_id=p_tenant_id and id=p_job_id and deleted_at is null for update;
  if prior.id is distinct from p_job_id or prior.tenant_id is distinct from p_tenant_id
     or jsonb_typeof(rows_before) is distinct from 'array' then
    raise exception 'job_status_undo_expired';
  end if;

  if prior.workflow_kind='quotation' and current_job.workflow_kind='service' then
    -- Una cotización no admite vínculo a factura. V2 o la inversa del
    -- sí tardío ya devolvieron asiento y stock. Conservar el documento
    -- sin dejar un borrador cobrable. Jamás tocar un documento previo.
    if prior.invoice_id is not null or current_job.is_paid then
      raise exception 'job_status_undo_expired';
    end if;
    if current_job.invoice_id is not null then
      update public.sales_invoices i set status='cancelled', updated_at=clock_timestamp()
       where i.tenant_id=p_tenant_id and i.id=current_job.invoice_id and i.status='draft'
         and coalesce(i.paid_amount,0)=0
         and not exists (select from public.sales_payments p
                          where p.tenant_id=i.tenant_id and p.invoice_id=i.id and p.deleted_at is null)
         and not exists (select from public.mechanic_jobs j
                          where j.tenant_id=i.tenant_id and j.invoice_id=i.id and j.id<>p_job_id);
      if not found then raise exception 'job_status_undo_expired'; end if;
    end if;
    if prior.intake_kind in ('none','unspecified') and current_job.intake_kind='bike' then
      select id into strict received_link from public.mechanic_job_bikes
       where tenant_id=p_tenant_id and job_id=p_job_id and bike_id=current_job.bike_id for update;
    end if;
    perform set_config('app.mechanic_job_mode_rpc','true',true);
    perform set_config('app.syncing_invoice_status_to_job','true',true);
    update public.mechanic_jobs set
      job_type=prior.job_type, workflow_kind=prior.workflow_kind, intake_kind=prior.intake_kind,
      bike_id=prior.bike_id, subject_id=prior.subject_id, subject_notes=prior.subject_notes,
      arrival_date=prior.arrival_date,
      quotation_status=prior.quotation_status, quotation_valid_until=prior.quotation_valid_until,
      approved_by_customer=prior.approved_by_customer, approved_at=prior.approved_at,
      requires_approval=prior.requires_approval, converted_at=prior.converted_at,
      is_warranty_job=prior.is_warranty_job, warranty_outcome=prior.warranty_outcome,
      mode_needs_review=prior.mode_needs_review, mode_review_reason=prior.mode_review_reason,
      invoice_id=null, is_invoiced=prior.is_invoiced, is_paid=prior.is_paid,
      tax_treatment=prior.tax_treatment, tax_amount=prior.tax_amount, total_cost=prior.total_cost
     where tenant_id=p_tenant_id and id=p_job_id;
    perform set_config('app.syncing_invoice_status_to_job',coalesce(old_sync,''),true);
    perform set_config('app.mechanic_job_mode_rpc',coalesce(old_mode,''),true);
  end if;

  -- Una garantía pasa antes por decide_mechanic_job_warranty_claim.
  -- Conservar filas, vínculos y disparadores. Sólo cambia la fecha de edición.
  update public.mechanic_job_items l set
    product_id=o.product_id, service_product_id=o.service_product_id, job_bike_id=o.job_bike_id,
    item_type=o.item_type, product_name=o.product_name, product_sku=o.product_sku,
    quantity=o.quantity, unit_price=o.unit_price, total_price=o.total_price,
    notes=o.notes, description=o.description, system_key=o.system_key,
    component_slot_key=o.component_slot_key, location_key=o.location_key,
    intervention_type=o.intervention_type, creates_lifecycle=o.creates_lifecycle,
    service_configuration_data=o.service_configuration_data
  from jsonb_populate_recordset(null::public.mechanic_job_items,rows_before) o
  where l.tenant_id=p_tenant_id and l.job_id=p_job_id
    and o.tenant_id=l.tenant_id and o.job_id=l.job_id and o.id=l.id
    and (to_jsonb(l)-'updated_at'-'created_at') is distinct from (to_jsonb(o)-'updated_at'-'created_at');

  -- La oferta no tenía bici vinculada. Nunca dejar que una cascada
  -- borre una tarea o un diagnóstico creado después de la recepción.
  if received_link is not null then
    -- El vínculo sigue bloqueado FOR UPDATE. Revisar también las claves
    -- compuestas (taller, vínculo) de módulos instalados con posterioridad.
    for dependency in
      select ns.nspname, rel.relname, col.attname
        from pg_constraint fk
        join pg_class rel on rel.oid=fk.conrelid
        join pg_namespace ns on ns.oid=rel.relnamespace
        cross join lateral unnest(fk.conkey,fk.confkey) k(child_no,parent_no)
        join pg_attribute col on col.attrelid=fk.conrelid and col.attnum=k.child_no
        join pg_attribute parent on parent.attrelid=fk.confrelid and parent.attnum=k.parent_no
       where fk.contype='f' and fk.confrelid='public.mechanic_job_bikes'::regclass
         and parent.attname='id'
    loop
      if dependency.nspname<>'public' then raise exception 'job_status_undo_expired'; end if;
      execute format('select exists (select from public.%I where %I = $1)',
                     dependency.relname,dependency.attname) into in_use using received_link;
      if in_use then raise exception 'job_status_undo_expired'; end if;
    end loop;
    delete from public.mechanic_job_bikes where id=received_link and tenant_id=p_tenant_id and job_id=p_job_id;
  end if;
  if not exists (select from public.mechanic_jobs j where j.tenant_id=p_tenant_id and j.id=p_job_id
          and j.workflow_kind=prior.workflow_kind
          and j.quotation_status is not distinct from prior.quotation_status
          and j.warranty_outcome is not distinct from prior.warranty_outcome)
     or rows_before is distinct from (select coalesce(jsonb_agg(to_jsonb(l)-'updated_at'-'created_at' order by l.id),'[]')
          from public.mechanic_job_items l where l.tenant_id=p_tenant_id and l.job_id=p_job_id) then
    raise exception 'job_status_undo_expired';
  end if;
end
$$;
revoke all on function public.job_move_restore_source_internal_v1(uuid,uuid,jsonb)
  from public,anon,authenticated,service_role;

-- Mantener las firmas y permisos de las dos funciones instaladas.
do $patch$
declare
  decisions regprocedure := 'public.job_move_decisions_internal_v1(uuid,uuid,text,text,jsonb)'::regprocedure;
  command regprocedure := 'public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)'::regprocedure;
  inverse regprocedure := 'public.job_move_revert_internal_v1(uuid,uuid,uuid,uuid,uuid,text,text)'::regprocedure;
  body text;
  start_at int;
  end_at int;
begin
  select pg_get_functiondef(decisions) into body from pg_proc
   where oid=decisions and md5(prosrc)='b70da44c14bf55e8e28d048edf4b38b5';
  if body is null then raise exception 'Revisar la versión de job_move_decisions_internal_v1'; end if;
  execute replace(body,$old$    -- No hay orden inversa para convertir un servicio o una venta en oferta.
    irreversible := true;$old$,$new$    -- La venta mantiene su propio circuito. Recibir sólo crea el vínculo inicial.
    irreversible := irreversible or kind = 'sale';$new$);

  select pg_get_functiondef(command) into body from pg_proc
   where oid=command and md5(prosrc)='2a84365907acd9c070b11fbd96684f96';
  if body is null then raise exception 'Revisar la versión de transition_mechanic_job_status_v3'; end if;
  body := replace(body,'  v_lines jsonb;', E'  v_lines jsonb;\n  v_before_items jsonb;');
  body := replace(body,'    v_bike := (v_a->>',$new$    if v_prev.workflow_kind in ('quotation','warranty','service') then
      select coalesce(jsonb_agg(to_jsonb(l)-'updated_at'-'created_at' order by l.id),'[]')
        into v_before_items from public.mechanic_job_items l
       where l.tenant_id=v_tenant and l.job_id=p_job_id;
    end if;
    v_bike := (v_a->>$new$);
  body := replace(body,'    insert into public.job_move_undo_internal',$new$    v_decisions := v_decisions || '{"undo_version":2}';
    if (v_prev.workflow_kind='quotation' and v_final_job.workflow_kind='service')
       or v_decisions ? 'warranty_event_id'
       or (v_prev.workflow_kind='service' and v_final_job.invoice_id is not null and
           v_before_items is distinct from (select coalesce(jsonb_agg(to_jsonb(l)-'updated_at'-'created_at' order by l.id),'[]')
             from public.mechanic_job_items l where l.tenant_id=v_tenant and l.job_id=p_job_id)) then
      if v_a ? 'intake' then
        -- La foto del sí se ajustó a la primera bici. Ese sí es anterior a la recepción.
        v_decisions := v_decisions - 'approval_id';
      end if;
      v_decisions := v_decisions || jsonb_build_object('source_before',jsonb_build_object(
        'items',v_before_items,'job',jsonb_build_object(
          'id',v_prev.id,'tenant_id',v_prev.tenant_id,'job_type',v_prev.job_type,
          'workflow_kind',v_prev.workflow_kind,'intake_kind',v_prev.intake_kind,
          'bike_id',v_prev.bike_id,'subject_id',v_prev.subject_id,'subject_notes',v_prev.subject_notes,
          'arrival_date',v_prev.arrival_date,
          'quotation_status',v_prev.quotation_status,'quotation_valid_until',v_prev.quotation_valid_until,
          'approved_by_customer',v_prev.approved_by_customer,'approved_at',v_prev.approved_at,
          'requires_approval',v_prev.requires_approval,'converted_at',v_prev.converted_at,
          'is_warranty_job',v_prev.is_warranty_job,'warranty_outcome',v_prev.warranty_outcome,
          'mode_needs_review',v_prev.mode_needs_review,'mode_review_reason',v_prev.mode_review_reason,
          'invoice_id',v_prev.invoice_id,'is_invoiced',v_prev.is_invoiced,'is_paid',v_prev.is_paid,
          'tax_treatment',v_prev.tax_treatment,'tax_amount',v_prev.tax_amount,'total_cost',v_prev.total_cost)));
    end if;
    insert into public.job_move_undo_internal$new$);
  execute body;

  select pg_get_functiondef(inverse) into body from pg_proc
   where oid=inverse and md5(prosrc)='c2cf3e7c1af7c88dbd69c3468d69d903';
  if body is null then raise exception 'Revisar la versión de job_move_revert_internal_v1'; end if;
  -- Los recibos antiguos no tienen foto. No adivinar la identidad de
  -- una línea ni ofrecer una inversa parcial durante esos diez minutos.
  body := replace(body,'if u.event_id is null or', $new$if u.decisions->>'undo_version' is distinct from '2'
     or u.event_id is null or$new$);
  start_at := strpos(body,'  -- La conversión a servicio');
  end_at := strpos(body,'  update public.mechanic_job_bikes b');
  if start_at=0 or end_at<=start_at then raise exception 'Revisar la inversa de Sigue'; end if;
  execute left(body,start_at-1) || $new$  restored_facts := u.facts_before;
  if u.decisions ? 'source_before' then
    perform public.job_move_restore_source_internal_v1(p_tenant_id,p_job_id,u.decisions->'source_before');
  end if;
$new$ || substr(body,end_at);
end
$patch$;
commit;
