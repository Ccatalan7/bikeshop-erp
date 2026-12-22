-- Sólo al tocar «Pasar al presupuesto» se vincula la bici. La vinculación
-- es privada: una línea importada con el mismo JSON nunca autoriza borrarla.
begin;
set local lock_timeout = '5s';

-- En el orden del guardado de un trabajo: líneas y después bicis. La llave
-- foránea de abajo toma la bici primero, y el 2026-12-21 se trabó con alguien
-- que guardaba: la base la rechazó entera.
lock table public.mechanic_job_items in access exclusive mode;
lock table public.mechanic_job_bikes in share row exclusive mode;

create table public.quick_review_quotes (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_bike_id uuid primary key,
  foreign key (tenant_id, job_bike_id) references public.mechanic_job_bikes(tenant_id,id) on delete cascade,
  linked_at timestamptz not null default clock_timestamp(),
  linked_by uuid not null,
  removed text[] not null default '{}',
  managed jsonb not null default '{}'
);
alter table public.quick_review_quotes enable row level security;
revoke all on public.quick_review_quotes from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Se recuperan líneas y origen, sin reactivar la edición automática del borrador.',
       array['quick_review_quotes']),$more$);
end
$policy$;

-- Comparar el contenido que se escribió, sin usar la hora del dispositivo.
-- Si alguien cambió o configuró la línea, pasa a sus manos.
create function public.quick_review_line_internal(p_line public.mechanic_job_items)
returns jsonb language sql stable set search_path = pg_catalog, pg_temp as $$
  select to_jsonb(p_line) - array['created_at','updated_at']
$$;
revoke all on function public.quick_review_line_internal(public.mechanic_job_items)
  from public, anon, authenticated, service_role;

-- Lo que otra línea del trabajo ya resuelve: el mismo servicio puesto o
-- cambiado a mano, un pack, o el repuesto que pide la hoja (con la regla de
-- vacíos de «Hoy»). Una línea anterior sin bici cuenta en un trabajo de una
-- sola bici. p_own son las líneas que todavía lleva la revisión.
create function public.quick_review_covered_internal(
  p_tenant uuid, p_job_id uuid, p_job_bike_id uuid, p_items jsonb, p_sheet jsonb, p_rim boolean, p_own uuid[]
) returns text[] language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with lines as (
    select i.product_id, i.service_product_id, i.item_type, i.system_key, i.product_name as name,
           i.location_key as side
      from public.mechanic_job_items i
     where i.tenant_id = p_tenant and i.job_id = p_job_id and not (i.id = any(p_own))
       and (i.job_bike_id = p_job_bike_id or (i.job_bike_id is null and not exists (
         select from public.mechanic_job_bikes b
          where b.tenant_id = p_tenant and b.job_id = p_job_id and b.id <> p_job_bike_id)))
  ), kinds as (
    select lines.*, k.is_service, k.path, k.part, k.whole
      from lines cross join lateral public.job_line_kind_internal(p_tenant,
             coalesce(lines.product_id,lines.service_product_id),lines.item_type,lines.system_key,lines.name) k
  ), gaps as (
    select g.key || ':' || s.side as slot
      from public.job_sheet_gaps_internal(coalesce(p_sheet,'{}'),p_rim,public.job_gap_lines_internal(p_tenant,
             (select jsonb_agg(jsonb_build_object('product_id',coalesce(product_id,service_product_id),
                'item_type',item_type,'system_key',system_key,'name',name,'side',side)) from lines))) g
      cross join lateral unnest(case when g.quantity = 2 then array['front','rear'] else array[g.side] end) s(side)
  )
  select coalesce(array_agg(item->>'slot'),'{}')
    from jsonb_array_elements(p_items) item
   where item->>'source' = 'sheet'
     and case when (item->>'service')::boolean then exists (
           select from kinds where public.job_line_same_work_internal((item->>'service_product_id')::uuid,true,null,
             item->>'part',item->>'side',coalesce(kinds.service_product_id,kinds.product_id),
             kinds.is_service,kinds.path,kinds.part,kinds.side,kinds.whole))
         else not exists (select from gaps where gaps.slot = item->>'slot') end
$$;
revoke all on function public.quick_review_covered_internal(uuid,uuid,uuid,jsonb,jsonb,boolean,uuid[])
  from public, anon, authenticated, service_role;

-- p_write = false lee la propuesta. El envío usa el mismo candado sobre el
-- trabajo. Una versión, incluso histórica, cierra la sincronización para
-- todas sus bicis aunque vuelva a recepción o se apague la captura en sombra.
create function public.quick_review_quote_internal(
  p_tenant uuid, p_job_bike_id uuid, p_write boolean, p_remove text[], p_restore text[]
) returns jsonb language plpgsql set search_path = pg_catalog, public, pg_temp as $$
declare
  job public.mechanic_jobs%rowtype;
  bike public.mechanic_job_bikes%rowtype;
  link public.quick_review_quotes%rowtype;
  line public.mechanic_job_items%rowtype;
  request text;
  proposal jsonb;
  progress jsonb;
  refusal text;
  wanted jsonb;
  proposed_slots text[];
  previous record;
  entry record;
  managed jsonb := '{}';
  removed text[];
  rim boolean;
  origin jsonb;
  target uuid;
  job_id_to_read uuid;
begin
  if not public.quick_review_on_internal(p_tenant) then
    return jsonb_build_object('status','off');
  end if;

  select b.job_id into job_id_to_read from public.mechanic_job_bikes b
   where b.tenant_id = p_tenant and b.id = p_job_bike_id;
  if p_write then
    -- El orden de save_mechanic_job_lines_v1 es línea, trabajo, bici.
    -- Un cambio directo de hoja puede traer el último candado tomado.
    -- NOWAIT deja reintentar la transacción en lugar de cruzar las esperas.
    perform i.id from public.mechanic_job_items i
     where i.tenant_id = p_tenant and i.job_id = job_id_to_read
     order by i.id for update nowait;
    select j.* into job from public.mechanic_jobs j
     where j.id = job_id_to_read and j.tenant_id = p_tenant and j.deleted_at is null for update nowait;
    select * into bike from public.mechanic_job_bikes b
     where b.tenant_id = p_tenant and b.job_id = job.id and b.id = p_job_bike_id for update nowait;
  else
    select j.* into job from public.mechanic_jobs j
     where j.id = job_id_to_read and j.tenant_id = p_tenant and j.deleted_at is null;
    select * into bike from public.mechanic_job_bikes b
     where b.tenant_id = p_tenant and b.job_id = job.id and b.id = p_job_bike_id;
  end if;
  if not found or job.intake_kind is distinct from 'bike' then
    return jsonb_build_object('status','not_found');
  end if;

  request := coalesce(nullif(btrim(bike.work_requested),''),job.client_request);
  progress := public.quick_review_progress_internal(request,bike.diagnosis_sheet_data);
  proposal := public.job_quote_proposal_internal(p_tenant,bike.bike_id,request,bike.diagnosis_sheet_data);
  rim := (proposal->>'rim')::boolean;
  select * into link from public.quick_review_quotes q
   where q.tenant_id = p_tenant and q.job_bike_id = bike.id;

  refusal := case
    when public.quick_review_sent_internal(job) then 'sent'
    when job.invoice_id is not null or job.is_invoiced then 'invoiced'
    when bike.approved_by_customer or exists (
      select from public.mechanic_job_approvals a where a.tenant_id = p_tenant and a.job_id = job.id and a.undone_at is null)
      then 'approved'
    when coalesce((select s.stage from public.job_statuses s where s.tenant_id = p_tenant and s.id = job.status_id),
                  public.job_status_default_stage(job.status)) is distinct from 'recepcion' then 'outside_reception'
    when progress->>'total' = '0' then 'no_review'
    else public.job_quote_state_refusal_internal(job,clock_timestamp()) end;

  -- La identidad es la pregunta y su lado. Cambiar el síntoma de un mismo
  -- freno no lo repone si la persona ya lo quitó. Nunca se copia como línea
  -- un pedido textual, una decisión pendiente o un repuesto sin seleccionar.
  select coalesce(jsonb_object_agg(item->>'slot',item)
                    filter (where item->>'service_product_id' is not null),'{}'),
         coalesce(array_agg(item->>'slot'),'{}')
    into wanted,proposed_slots
    from jsonb_array_elements(proposal->'items') item
   where item->>'source' = 'sheet';
  proposal := proposal || jsonb_build_object('progress',progress,'linked',link.job_bike_id is not null,
    'job_id',job.id,'job_number',job.job_number,'job_bike_id',bike.id,'bike_id',bike.bike_id,
    'bike_name',(select btrim(concat_ws(' ',b.brand,b.model)) from public.bikes b
                  where b.id = bike.bike_id and b.tenant_id = p_tenant),
    'request',request,'arrived_at',coalesce(job.arrival_date,job.created_at),
    'diagnosis_sheet_data',bike.diagnosis_sheet_data,'diagnosis_sheet_key',bike.diagnosis_sheet_key,
    'diagnosis_sheet_updated_at',bike.diagnosis_sheet_updated_at,
    'lines',(select coalesce(jsonb_object_agg(m.key,m.value->'id'),'{}')
               from jsonb_each(link.managed) m
               join public.mechanic_job_items i on i.id = (m.value->>'id')::uuid
                and i.tenant_id = p_tenant and i.job_bike_id = bike.id and i.job_id = job.id
              where public.quick_review_line_internal(i) = m.value),
    'removed',coalesce(link.removed,'{}'),'status',coalesce(refusal,'preview'));
  proposal := proposal || jsonb_build_object('covered',public.quick_review_covered_internal(p_tenant,job.id,bike.id,
    proposal->'items',bike.diagnosis_sheet_data,rim,array(select l.value::uuid from jsonb_each_text(proposal->'lines') l)));
  if not p_write or refusal is not null then return proposal; end if;

  if p_remove is null or p_restore is null or p_remove && p_restore
     or exists (select from unnest(p_remove || p_restore) k
                  where k is null or not (k = any(proposed_slots) or coalesce(link.managed ? k,false)
                                         or k = any(coalesce(link.removed,'{}')))) then
    raise exception 'La propuesta cambió. Vuelve a abrirla.' using errcode = '22023';
  end if;
  removed := coalesce(link.removed,'{}') || p_remove;
  -- También se puede quitar desde el formulario de siempre. Se comprueba
  -- cada id dentro de la bici, nunca por nombre ni por el JSON del cliente.
  for previous in select * from jsonb_each(coalesce(link.managed,'{}')) loop
    select * into line from public.mechanic_job_items i
     where i.tenant_id = p_tenant and i.job_id = job.id and i.job_bike_id = bike.id
       and i.id = (previous.value->>'id')::uuid for update;
    if not found or public.quick_review_line_internal(line) is distinct from previous.value then
      removed := array_append(removed,previous.key);
      continue;
    end if;
    if previous.key = any(removed) or not (wanted ? previous.key)
       or line.service_product_id is distinct from (wanted->previous.key->>'service_product_id')::uuid then
      delete from public.mechanic_job_items i where i.id = line.id and i.tenant_id = p_tenant;
      -- Una observación corregida no es un trabajo pendiente del cliente.
      if not (previous.key = any(removed)) then
        update public.mechanic_job_declined_items d set dismissed_at = clock_timestamp()
         where d.tenant_id = p_tenant and d.job_id = job.id and d.item_id = line.id
           and d.origin = 'left' and d.restored_at is null and d.dismissed_at is null;
      end if;
    else
      managed := managed || jsonb_build_object(previous.key,previous.value);
    end if;
  end loop;
  removed := array(select distinct k from unnest(removed) k where not (k = any(p_restore)) order by k);

  for entry in select * from jsonb_each(wanted) order by key loop
    continue when entry.key = any(removed);
    target := (entry.value->>'service_product_id')::uuid;
    origin := jsonb_build_object('key',entry.value->>'key','side',entry.value->>'side',
      'answer',entry.value->'answer','reason',entry.value->>'reason','intervention',entry.value->>'intervention',
      'rules',proposal->>'rules');
    if managed ? entry.key then
      -- El mismo servicio conserva id, tareas y posición. No se dispara un
      -- guardado de líneas por repetir «Pasar» con los mismos datos.
      update public.mechanic_job_items i
         set product_name = entry.value->>'service_name', product_sku = entry.value->>'sku',
             unit_price = (entry.value->>'unit_price')::numeric, total_price = (entry.value->>'unit_price')::numeric,
             quick_review_origin = origin
       where i.tenant_id = p_tenant and i.job_id = job.id and i.job_bike_id = bike.id
         and i.id = (managed->entry.key->>'id')::uuid
         and (i.product_name, i.product_sku, i.unit_price, i.quick_review_origin) is distinct from
             (entry.value->>'service_name', entry.value->>'sku', (entry.value->>'unit_price')::numeric, origin)
       returning * into line;
      if not found then continue; end if;
    else
      -- Nunca una línea doble: lo que ya hace otra línea no se agrega.
      continue when cardinality(public.quick_review_covered_internal(p_tenant,job.id,bike.id,
        jsonb_build_array(entry.value),bike.diagnosis_sheet_data,rim,'{}')) > 0;
      insert into public.mechanic_job_items
        (tenant_id,job_id,job_bike_id,product_id,service_product_id,product_name,product_sku,
         item_type,location_key,quantity,unit_price,total_price,quick_review_origin)
      values (p_tenant,job.id,bike.id,target,target,entry.value->>'service_name',entry.value->>'sku',
        'service',entry.value->>'side',1,(entry.value->>'unit_price')::numeric,
        (entry.value->>'unit_price')::numeric,origin)
      returning * into line;
    end if;
    managed := managed || jsonb_build_object(entry.key,public.quick_review_line_internal(line));
  end loop;

  insert into public.quick_review_quotes as q (tenant_id,job_bike_id,linked_by,removed,managed)
  values (p_tenant,bike.id,coalesce(link.linked_by,auth.uid()),removed,managed)
  on conflict (job_bike_id) do update set removed = excluded.removed, managed = excluded.managed
   where q.tenant_id = excluded.tenant_id and (q.removed,q.managed) is distinct from (excluded.removed,excluded.managed);
  return proposal || jsonb_build_object('status','draft','linked',true,'removed',removed,
    'covered',public.quick_review_covered_internal(p_tenant,job.id,bike.id,proposal->'items',bike.diagnosis_sheet_data,rim,
      array(select (m.value->>'id')::uuid from jsonb_each(managed) m)),
    'lines',(select coalesce(jsonb_object_agg(key,value->'id'),'{}') from jsonb_each(managed)));
end
$$;
revoke all on function public.quick_review_quote_internal(uuid,uuid,boolean,text[],text[])
  from public, anon, authenticated, service_role;

create function public.quick_review_to_quote_v1(
  p_job_bike_id uuid, p_remove text[] default '{}', p_restore text[] default '{}', p_preview boolean default false
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or tenant is null or public.messaging_is_staff_in_tenant(tenant) is not true then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  return public.quick_review_quote_internal(tenant,p_job_bike_id,p_preview is false,p_remove,p_restore);
end
$$;
revoke all on function public.quick_review_to_quote_v1(uuid,text[],text[],boolean) from public, anon, service_role;
grant execute on function public.quick_review_to_quote_v1(uuid,text[],text[],boolean) to authenticated;

-- El formulario guarda la hoja antes de reconciliar sus líneas. Hacerlo al
-- final de la transacción respeta tanto esas bajas como el control de edición
-- concurrente del formulario. El recálculo de subtotales no toca la hoja.
create function public.quick_review_follow_sheet_internal()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if exists (select from public.quick_review_quotes q where q.tenant_id = new.tenant_id and q.job_bike_id = new.id) then
    perform public.quick_review_quote_internal(new.tenant_id,new.id,true,'{}','{}');
  end if;
  return null;
end
$$;
revoke all on function public.quick_review_follow_sheet_internal() from public, anon, authenticated, service_role;

alter table public.mechanic_job_items add column quick_review_origin jsonb;
create constraint trigger quick_review_follow_sheet
  after update of diagnosis_sheet_data,work_requested on public.mechanic_job_bikes
  deferrable initially deferred for each row
  when ((old.diagnosis_sheet_data is distinct from new.diagnosis_sheet_data or old.work_requested is distinct from new.work_requested)
        and not public.workshop_restore_effect_suppressed('public.mechanic_job_bikes'::regclass,'quick_review_follow_sheet'::name))
  execute function public.quick_review_follow_sheet_internal();
-- El comando del formulario escribe las bicis antes de las líneas. Vaciar
-- sólo esta cola después de las bajas y antes de fotografiar el resultado.
-- Un recibo recuperado indica que el editor debe releer las nuevas líneas.
do $save$
declare
  source text := pg_get_functiondef(
    'public.save_mechanic_job_lines_v1(text,uuid,jsonb,jsonb,jsonb,jsonb,jsonb,boolean)'::regprocedure);
  part record;
begin
  for part in select * from (values
    ('v_lines_result jsonb;', 'v_lines_result jsonb; v_review_sync boolean := false;'),
    ($a$return v_receipt.result_snapshot || jsonb_build_object('replayed', true);
  end if;$a$,
     $b$return v_receipt.result_snapshot || jsonb_build_object('replayed', true);
  end if;
  -- Una pantalla abierta o un envío pendiente en la bandeja pueden
  -- sobrevivir al apagado. El recibo de lo ya escrito sigue disponible.
  if starts_with(v_operation_key, 'quick-review:')
     and not public.quick_review_on_internal(v_tenant_id) then
    raise exception 'Diagnóstico rápido desactivado' using errcode = '42501';
  end if;$b$),
    ($a$    select coalesce(jsonb_agg(jsonb_build_object(
             'id', i.id,
             'client_key', v_line_keys$a$,
     $b$  end if;

  if p_job_bikes is not null and exists (
    select from jsonb_array_elements(p_job_bikes) edit
      join public.quick_review_quotes q on q.job_bike_id = nullif(edit->>'id','')::uuid and q.tenant_id = v_tenant_id
     where edit ?| array['diagnosis_sheet_data','work_requested']
  ) and public.quick_review_on_internal(v_tenant_id) then
    set constraints public.quick_review_follow_sheet immediate;
    set constraints public.quick_review_follow_sheet deferred;
    v_review_sync := true;
  end if;

  if p_lines is not null or v_review_sync then
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', i.id,
             'client_key', v_line_keys$b$),
    ('if jsonb_array_length(v_facts_skipped) > 0 then',
     $b$if v_review_sync then
    v_result := v_result || jsonb_build_object('quick_review_synced', true);
  end if;
  if jsonb_array_length(v_facts_skipped) > 0 then$b$)
  ) edits(anchor, replacement)
  loop
    if cardinality(string_to_array(source, part.anchor)) <> 2 then
      raise exception 'Revisar la versión del guardado de líneas del taller';
    end if;
    source := replace(source, part.anchor, part.replacement);
  end loop;
  execute source;
end
$save$;
commit;
