-- El manual del taller sabe con qué condiciones se deja una bici y qué garantía tiene lo que
-- se hace. De ahí contesta el asistente, y son los mismos ajustes que imprimen los documentos
-- (docs/architecture/documentos-para-el-cliente.md): escritos a mano dirían los plazos de
-- antes apenas alguien los cambie en Taller › Avisos y garantía.
--
-- Va aparte de las cifras de `shop_manual_facts_internal`, que esperan historia: esto se sabe
-- desde el primer día y cuesta leer cinco ajustes.

begin;

set local lock_timeout = '5s';

create or replace function public.shop_manual_terms_internal(p_tenant_id uuid)
returns table (fact_key text, area text, title text, body text, why text, keywords text[], note text)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with said as (
    select (terms->>'free_days')::integer as free, (terms->>'daily_amount')::integer as daily, (terms->>'cap_amount')::integer as cap,
           (terms->>'service_warranty_days')::integer as service, (terms->>'parts_warranty_months')::integer as parts
      from public.workshop_reception_terms_internal(p_tenant_id) terms
  ), words as (
    select said.*,
           case said.service when 1 then '1 día' else said.service || ' días' end as service_words,
           case said.parts when 1 then '1 mes' else said.parts || ' meses' end as parts_words,
           -- Los plazos en una frase, como en el documento.
           'retirarla es sin costo hasta ' || case said.free when 1 then '1 día' else said.free || ' días' end
             || ' después del aviso de que está lista'
             || case when said.daily > 0 then '; después, ' || public.workshop_notice_money_internal(said.daily) || ' por día'
                  || case when said.cap > 0 then ', con tope de ' || public.workshop_notice_money_internal(said.cap) else '' end
                else '' end as pickup,
           (select lower(btrim(setting.value)) = 'on' from public.company_settings setting
             where setting.tenant_id = p_tenant_id and setting.key = 'workshop_reception_mode') as is_on
      from said
  )
  select 'garantia', 'clientes', 'Qué garantía tiene lo que hace el taller',
         case when words.service > 0 or words.parts > 0 then concat_ws(E'\n',
           concat_ws(' y ', case when words.service > 0 then words.service_words || ' por el trabajo' end,
                            case when words.parts > 0 then words.parts_words || ' por los repuestos nuevos que puso el taller' end)
             || ', desde el día en que se entrega. Es sin perjuicio de la garantía legal.',
           'Cada entrega conserva la garantía con que salió: hasta cuándo dura lo dice su comprobante.') end,
         'Los plazos se cambian en Taller › Avisos y garantía.',
         array['garantía', 'cuánto dura', 'volvió', 'reclamo', 'falló', 'salió malo', 'repuesto malo', 'comprobante'],
         'los plazos de Avisos y garantía'
    from words
  union all
  select 'condiciones_recepcion', 'recepcion', 'Con qué condiciones se deja una bici',
         case when words.is_on then concat_ws(E'\n',
           'Al dejarla, el cliente acepta el retiro, el bodegaje y la garantía: ' || words.pickup || '.',
           'Le llega el documento por WhatsApp con el botón «Acepto las condiciones». En el mesón también puede firmar en el celular, en «Condiciones y firma».',
           'Si no quiere firmar, la bici se recibe igual y el trabajo sigue. Puede aceptar después, al aprobar el presupuesto.',
           case when words.daily > 0 then 'El bodegaje no se cobra solo: en la entrega se ven los días y el monto, y quien entrega decide si lo agrega a la factura. A quien no aceptó no se le cobra.' end,
           'Las bicis que ya estaban en el taller cuando se encendió no entran.',
           'El documento se ve y se manda de nuevo desde el trabajo: Estado › «Pasos del trabajo» › «Recepción».')
         else concat_ws(E'\n',
           'Los documentos con condiciones y firma están hechos y todavía apagados: se encienden en Taller › Avisos y garantía, «Recepción con condiciones». Mientras tanto nadie firma ni se cobra bodegaje.',
           'Cuando se enciendan, el cliente las acepta por WhatsApp o con su firma en el celular: ' || words.pickup || '.') end,
         'Los plazos se cambian en Taller › Avisos y garantía. Un cobro que nadie aceptó antes no se puede hacer.',
         array['condiciones', 'firma', 'firmar', 'no quiere firmar', 'aceptar', 'recepción', 'bodegaje', 'guardar', 'retirar', 'hasta cuándo', 'plazo', 'documento', 'dejar la bici', 'abandonada'],
         'los plazos de Avisos y garantía'
    from words;
$function$;

comment on function public.shop_manual_terms_internal(uuid) is
  'La garantía y las condiciones de recepción como dos fichas del manual, escritas desde los ajustes que usan los documentos del cliente (20261224040000).';

create or replace function public.refresh_shop_manual_terms_internal(p_tenant_id uuid)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_done integer;
begin
  -- Sólo quien lleva un manual.
  if not exists (select 1 from public.shop_manual_entries entry where entry.tenant_id = p_tenant_id) then
    return 0;
  end if;
  insert into public.shop_manual_entries as entry (
    tenant_id, area, title, body, why, keywords, source_kind, source_note, said_on, fact_key, refreshed_at)
  select p_tenant_id, term.area, term.title, term.body, term.why, term.keywords, 'records', term.note,
         public.tenant_business_date(p_tenant_id), term.fact_key, clock_timestamp()
    from public.shop_manual_terms_internal(p_tenant_id) term
   where term.body is not null
  on conflict (tenant_id, fact_key) where fact_key is not null do update
     set area = excluded.area, title = excluded.title, body = excluded.body, why = excluded.why, keywords = excluded.keywords,
         source_note = excluded.source_note, said_on = excluded.said_on, refreshed_at = excluded.refreshed_at
   -- Lo que una persona corrigió o retiró no vuelve; lo que dice lo mismo no se toca.
   where entry.retired_at is null
     and (entry.body, entry.title, entry.why, entry.keywords) is distinct from (excluded.body, excluded.title, excluded.why, excluded.keywords);
  get diagnostics v_done = row_count;
  return v_done;
end;
$function$;

-- La pasada de cada semana las lleva también: un ajuste borrado vuelve a su valor de partida.
create or replace function public.refresh_shop_manual_facts_all_internal()
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid;
  v_done integer := 0;
begin
  -- Sólo quien lleva un manual.
  for v_tenant in
    select t.id from public.tenants t
     where t.is_active and exists (select 1 from public.shop_manual_entries e where e.tenant_id = t.id)
  loop
    begin
      v_done := v_done + public.refresh_shop_manual_facts_internal(v_tenant);
    exception when others then
      raise warning 'shop_manual_facts: % %', v_tenant, sqlstate;
    end;
    begin
      v_done := v_done + public.refresh_shop_manual_terms_internal(v_tenant);
    exception when others then
      raise warning 'shop_manual_terms: % %', v_tenant, sqlstate;
    end;
  end loop;
  return v_done;
end;
$function$;

-- Quien cambia un plazo o enciende la recepción cambia también lo que el manual dice. Si algo
-- falla aquí, el ajuste queda guardado igual.
create or replace function public.shop_manual_follows_terms_internal()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  perform public.refresh_shop_manual_terms_internal(new.tenant_id);
  return null;
exception when others then
  raise warning 'shop_manual_terms: % %', new.tenant_id, sqlstate;
  return null;
end;
$function$;

create or replace trigger shop_manual_follows_terms
  after insert or update of value on public.company_settings
  for each row
  when (new.key in ('workshop_service_warranty_days', 'workshop_parts_warranty_months', 'workshop_pickup_free_days',
                    'workshop_storage_daily_amount', 'workshop_storage_cap_amount', 'workshop_reception_mode'))
  execute function public.shop_manual_follows_terms_internal();

revoke all on function
  public.shop_manual_terms_internal(uuid),
  public.refresh_shop_manual_terms_internal(uuid),
  public.refresh_shop_manual_facts_all_internal(),
  public.shop_manual_follows_terms_internal()
  from public, anon, authenticated, service_role;

select tenant.id as taller, public.refresh_shop_manual_terms_internal(tenant.id) as fichas
  from public.tenants tenant
 where tenant.is_active and exists (select 1 from public.shop_manual_entries entry where entry.tenant_id = tenant.id);

commit;
