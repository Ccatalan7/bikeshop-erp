-- Revisión rápida. El instrumento de diciembre sigue tomando fotos privadas.
-- Sólo el interruptor nuevo habilita la lectura del taller y el paso al borrador.
begin;
set local lock_timeout = '5s';

create function public.quick_review_on_internal(p_tenant_id uuid)
returns boolean language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select exists (select from public.company_settings
                  where tenant_id = p_tenant_id and key = 'quick_review' and value = 'on')
$$;
revoke all on function public.quick_review_on_internal(uuid) from public, anon, authenticated, service_role;

-- La decisión distingue trabajos que comparten perfil. El precio, el nombre y
-- la ficha de preguntas siguen al producto. Sin fila también queda por cotizar.
create table public.quick_review_interventions (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  intervention text not null check (intervention in (
    'adjust_brake', 'adjust_shifting', 'true_wheel', 'adjust_hub', 'service_hub',
    'clean_drivetrain', 'stiff_shift_cable', 'frayed_shift_cable')),
  service_product_id uuid,
  primary key (tenant_id, intervention),
  foreign key (tenant_id, service_product_id) references public.products(tenant_id, id)
    on delete set null (service_product_id)
);
alter table public.quick_review_interventions enable row level security;
revoke all on public.quick_review_interventions from public, anon, authenticated, service_role;
grant select, insert, update, delete on public.quick_review_interventions to authenticated;
create policy edit_review_services on public.quick_review_interventions for all to authenticated
  using (tenant_id = (select public.user_tenant_id())
    and coalesce(tenant_id = any ((select public.rls_settings_tenant_ids())::uuid[]), false))
  with check (tenant_id = (select public.user_tenant_id())
    and coalesce(tenant_id = any ((select public.rls_settings_tenant_ids())::uuid[]), false));

create function public.quick_review_check_service_internal()
returns trigger language plpgsql set search_path = pg_catalog, public, pg_temp as $$
begin
  if new.service_product_id is not null and not exists (
    select from public.products p where p.tenant_id = new.tenant_id and p.id = new.service_product_id
      and p.is_active and (p.is_service or p.product_type = 'service')
  ) then
    raise exception 'Elige un servicio activo de este taller.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke all on function public.quick_review_check_service_internal() from public, anon, authenticated, service_role;
create trigger quick_review_check_service before insert or update on public.quick_review_interventions
  for each row execute function public.quick_review_check_service_internal();

-- Sin duplicar la lista de piezas. «Sin síntomas» es ['none'], una lista
-- no vacía que la hoja ya entiende como vista y sin motivo de intervención.
do $patch$
declare
  source text;
  change record;
begin
  for change in select * from (values
    ('public.job_sheet_asks_internal(jsonb,boolean)',
     $a$array['chain_wear_percent']$a$, $b$array['chain_wear_percent', 'chain_wear_band']$b$),
    ('public.job_sheet_asks_internal(jsonb,boolean)',
     $a$array['cable_condition', 'rear_derailleur_condition']$a$,
     $b$array['cable_condition', 'rear_derailleur_condition', 'shifting_condition']$b$),
    ('public.job_sheet_asks_internal(jsonb,boolean)',
     $a$coalesce(p_sheet->p.seat->>key.name, '') as value$a$,
     $b$case key.name
                when 'chain_wear_band' then case when p_sheet->p.seat->>key.name = 'below_50' then 'ok' else '' end
                when 'shifting_condition' then case when p_sheet->p.seat->>key.name = 'ok' then 'ok' else '' end
                else coalesce(p_sheet->p.seat->>key.name, '') end as value$b$),
    ('public.workshop_backup_policy_internal()',
     $a$excluded(why, names) as (values$a$, $b$excluded(why, names) as (values
    ('El servicio elegido sigue al catálogo vigente de cada taller.', array['quick_review_interventions']),$b$)
  ) as changes(fn, anchor, replacement)
  loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %', change.fn;
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;

-- Conservar una respuesta por lado hasta elegir el servicio. Una rueda
-- trizada no se resuelve con un centrado aunque también tenga rayos sueltos.
-- El desajuste sólo se agrega en esta lectura privada. Los avisos de la hoja
-- y los motivos de los documentos actuales no cambian con el interruptor apagado.
create function public.quick_review_sheet_internal(p_sheet jsonb, p_rim boolean)
returns table (ord integer, key text, part text, side text, service boolean, name text,
               search text, reason text, seen boolean, intervention text, answer jsonb)
language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  with pieces as (
    select a.*, case a.key
        when 'brake:brakes' then a.side || '_brake'
        when 'wheel:truing' then a.side || '_wheel'
        when 'bearing:hubs' then a.side || '_wheel'
        else 'drivetrain' end as seat
      from public.job_sheet_asks_internal(p_sheet, p_rim) a
  ), marks as (
    select p.*, p_sheet->p.seat as data,
           case when p.key = 'cables:shifting' and p.reason is null
                  and p_sheet#>>'{drivetrain,rear_derailleur_condition}' = 'attention'
                then 'Cambio trasero desajustado' else p.reason end as finding
      from pieces p
  )
  select m.ord, m.key, m.part, m.side, m.service, m.name, m.search, m.finding, m.seen,
         case when m.finding is not null then case m.key
           when 'brake:brakes' then case when m.data->'symptom_keys' ?| array['low_power','rubbing','noise']
             and not (m.data->'symptom_keys' ?| array['spongy_lever','intermittent','vibration']) then 'adjust_brake' end
           when 'wheel:truing' then case when m.data->>'spoke_condition' in ('uneven','loose')
             and coalesce(m.data->>'rim_condition','') not in ('cracked','replace','bent') then 'true_wheel' end
           when 'bearing:hubs' then case m.data->>'hub_bearing_condition'
             when 'play' then 'adjust_hub' when 'rough' then 'service_hub' end
           when 'dirt:cleaning' then case when m.data->>'chain_lubrication_status' in ('dirty','dry')
             then 'clean_drivetrain' end
           -- La piola más regulación es un solo trabajo. Una pata doblada
           -- o para cambiar nunca se convierte en una regulación por defecto.
           when 'cables:shifting' then case
             when m.data->>'rear_derailleur_condition' in ('bent','replace') then null
             when m.data->>'cable_condition' = 'frayed' then 'frayed_shift_cable'
             when m.data->>'cable_condition' = 'high_friction' then 'stiff_shift_cable'
             when m.reason is null then 'adjust_shifting' end
         end end,
         case when m.key in ('brake:brakes','wheel:truing','bearing:hubs','dirt:cleaning',
                             'cables:shifting','chain:chain','sprockets:sprockets') then
           jsonb_build_object('seat', m.seat, 'values', jsonb_strip_nulls(case m.key
           when 'brake:brakes' then jsonb_build_object('symptom_keys',m.data->'symptom_keys')
           when 'wheel:truing' then jsonb_build_object('rim_condition',m.data->'rim_condition','spoke_condition',m.data->'spoke_condition')
           when 'bearing:hubs' then jsonb_build_object('hub_bearing_condition',m.data->'hub_bearing_condition')
           when 'dirt:cleaning' then jsonb_build_object('chain_lubrication_status',m.data->'chain_lubrication_status')
           when 'cables:shifting' then jsonb_build_object('cable_condition',m.data->'cable_condition',
             'rear_derailleur_condition',m.data->'rear_derailleur_condition','shifting_condition',m.data->'shifting_condition')
           when 'chain:chain' then jsonb_build_object('chain_wear_percent',m.data->'chain_wear_percent',
             'chain_wear_band',m.data->'chain_wear_band')
           when 'sprockets:sprockets' then jsonb_build_object('cassette_condition',m.data->'cassette_condition')
         end)) end
    from marks m
$$;
revoke all on function public.quick_review_sheet_internal(jsonb,boolean) from public, anon, authenticated, service_role;

create or replace function public.job_quote_proposal_internal(
  p_tenant_id uuid, p_bike_id uuid, p_request text, p_sheet jsonb
)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with base as (
    select coalesce(p_sheet, '{}'::jsonb) as sheet, coalesce(p_request, '') as request,
           public.job_bike_has_rim_brakes_internal(p_tenant_id, p_bike_id, '[]', coalesce(p_sheet, '{}')) as rim
  ), asks as (
    select a.* from base cross join lateral public.job_request_asks_internal(base.request) a
  ), observed as (
    select a.* from base cross join lateral public.quick_review_sheet_internal(base.sheet, base.rim) a
  ), gaps as (
    select 'sheet' as source, o.ord, o.key, o.part, o.side, o.service, o.name, o.search, o.reason,
           1 as quantity, o.intervention, o.answer, null::text as kind
      from observed o where o.reason is not null
    union all
    select 'asked', g.ord, g.key, g.part, coalesce(g.side,'none'), g.service, g.name, g.search, g.reason,
           g.quantity, null, null, (select a.kind from asks a where a.key = g.key order by a.ord limit 1)
      from base cross join lateral public.job_request_gaps_internal(base.request, base.sheet, base.rim, '[]') g
     where not (g.key = 'cables:shifting' and exists (
       select from observed o where o.key = g.key and o.intervention = 'adjust_shifting'))
  ), priced as (
    select g.*, coalesce(g.kind in ('review','full'),false) as decision,
           p.id as service_product_id, p.name as service_name, p.sku, p.price
      from gaps g
      left join public.quick_review_interventions i
        on i.tenant_id = p_tenant_id and i.intervention = g.intervention
      left join public.products p on p.id = i.service_product_id and p.tenant_id = p_tenant_id
        and p.is_active and (p.is_service or p.product_type = 'service') and p.price > 0
  )
  select jsonb_build_object(
    'rules','20261221082000', 'rim',(select rim from base),
    'asks',coalesce((select jsonb_agg(jsonb_build_object('key',a.key,'part',a.part,'side',a.side,'kind',a.kind)
                          order by a.ord) from asks a),'[]'),
    'items',coalesce((select jsonb_agg(jsonb_build_object(
      'slot',case when g.source = 'sheet' then g.key || ':' || g.side end,
      'source',g.source,'key',g.key,'part',g.part,'side',g.side,'service',g.service,'quantity',g.quantity,
      'reason',g.reason,'decision',g.decision,
      'action',case when g.decision then 'review' when not g.service then 'change'
                    when g.kind = 'service' then 'service' when g.key like 'dirt:%' then 'clean'
                    when g.key like 'wheel:%' then 'true'
                    when g.intervention in ('adjust_shifting','adjust_brake','adjust_hub') then 'adjust'
                    when g.intervention is not null then 'service' else 'undetermined' end,
      'intervention',g.intervention,'answer',g.answer,'service_product_id',g.service_product_id,
      'service_name',g.service_name,'sku',g.sku,'unit_price',g.price,
      'needs_quote',not g.decision and g.service_product_id is null,
      'required_part',case when not g.service then jsonb_build_object('name',g.name,'search',g.search,'key',g.key) end,
      'labor_required',g.key in ('chain:chain','sprockets:sprockets') and not g.service)
      order by g.source desc,g.ord) from priced g),'[]'),
    'observed',coalesce((select jsonb_agg(jsonb_build_object('key',o.key,'part',o.part,'side',o.side,
                  'seen',o.seen,'reason',o.reason) order by o.ord) from observed o),'[]'))
$$;

-- Las fotos antiguas contaban dos lados juntos. Para las nuevas, un vacío
-- agrupado de cantidad dos deja ambos lados pendientes. Sin esta adaptación
-- la comparación semanal daría los dos por resueltos aun sin ninguna línea.
do $score$
declare
  source text := pg_get_functiondef(
    'public.job_quote_shadow_score_internal(uuid,uuid,text,jsonb,jsonb,jsonb)'::regprocedure);
  anchor text := $a$from list cross join lateral public.job_sheet_gaps_internal(coalesce(p_sheet, '{}'::jsonb), list.rim, list.list) gap$a$;
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la comparación semanal del presupuesto';
  end if;
  execute replace(source, anchor, $b$from list cross join lateral (
        select g.key, s.side
          from public.job_sheet_gaps_internal(coalesce(p_sheet, '{}'::jsonb), list.rim, list.list) g
          cross join lateral unnest(case when p_proposal->>'rules' = '20261221082000' and g.quantity = 2
            then array['front','rear'] else array[g.side] end) s(side)
        union all
        select 'cables:shifting', 'none'
         where p_proposal->'items' @> '[{"intervention":"adjust_shifting"}]'
           and not exists (select from jsonb_to_recordset(list.list) l(part text, whole boolean)
                            where l.part = 'shifting' or l.whole)
      ) gap$b$);
end
$score$;
commit;
