-- El presupuesto dice también lo que puede esperar (2026-12-22, R-179).
--
-- Contrato: BIKE_WORKSHOP_MASTER_SCHEMA.md §7.6. Cuando se elige el esencial o el recomendado, el
-- cliente recibía un presupuesto corto sin saber que se le encontró algo más. El papel ya tenía su
-- «Para más adelante» para lo que él dejó; ahora trae además lo que el taller dejó para después, con
-- cómo está y cuánto cuesta. Un repuesto sin elegir va sin precio.
--
-- El comprobante de entrega sigue diciendo sólo lo que el cliente ya sabía: de esto, lo que iba en un
-- presupuesto que se le envió. Lo demás se le dice en el mesón («Hoy» lo avisa al retirar).
--
-- Depende del mismo interruptor: `company_settings` `quote_kinds` = `on`.
-- Ver supabase/tests/the_quote_says_what_can_wait.sql.
begin;
set local lock_timeout = '5s';

-- Lo que se dejó para después al elegir el presupuesto, como se le dice al cliente. Los dos lados de
-- lo mismo son una fila. Lo que otra línea ya hace o alguien quitó a mano no espera.
create function public.quote_waiting_paper_internal(p_tenant_id uuid, p_job_id uuid)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with proposals as materialized (
    select public.quick_review_quote_internal(p_tenant_id, link.job_bike_id, false, '{}', '{}', '{}', null) as proposal
      from public.quick_review_quotes link
      join public.mechanic_job_bikes bike on bike.id = link.job_bike_id and bike.tenant_id = p_tenant_id and bike.job_id = p_job_id
     where link.tenant_id = p_tenant_id and link.waits <> '{}' and public.quote_kinds_on_internal(p_tenant_id)
  ), waiting as (
    select case when item->>'service_name' <> '' then public.job_line_short_name_internal(true, null, item->>'service_name')
                when item->>'key' = 'pads:brakes' then case when (proposal->>'rim')::boolean then 'Patines de freno' else 'Pastillas de freno' end
                -- Sin servicio ni repuesto todavía se dice la pieza y cómo está.
                else coalesce(item#>>'{required_part,name}', case item->>'part' when 'hubs' then 'Maza' when 'truing' then 'Rueda' when 'headset' then 'Dirección'
                       when 'bottom_bracket' then 'Motor' when 'suspension' then 'Horquilla' when 'brakes' then 'Freno' when 'shifting' then 'Cambios' end) end as name,
           item->>'part' as part, item->>'side' as side,
           -- El piñón gastado se cambia si salta con la cadena nueva.
           concat_ws(', ', case when item->>'key' = 'pads:brakes' and (proposal->>'rim')::boolean then replace(item->>'reason', 'adas', 'ados') else item->>'reason' end,
             case when item->>'only_if' = 'skips' then 'sólo si salta' end) as reason,
           item ? 'safety' as safety, array_position(array['vital', 'soon', 'later'], item->>'need') as need, (item->>'unit_price')::numeric as price
      from proposals cross join lateral jsonb_array_elements(proposal->'items') item
     where item ? 'out' and not (proposal->'covered' ? (item->>'slot')) and not (proposal->'removed' ? (item->>'slot'))
  ), told as (
    select name, part, nullif(reason, '') as reason, bool_or(safety) as safety, min(need) as need,
           case when count(distinct side) = 2 then 'both' else min(side) end as side,
           case when count(price) = count(*) then sum(price) end as amount
      from waiting where name is not null group by name, part, reason
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', told.name, 'detail', upper(left(place.text, 1)) || substr(place.text, 2),
           'reason', told.reason, 'safety', nullif(told.safety, false), 'amount', round(told.amount)))
         order by told.safety desc, told.need, told.amount desc nulls last, told.name), '[]')
    from told cross join lateral (select public.job_side_for_customer_internal(told.name, told.part, nullif(told.side, 'none')) as text) place
$$;

-- «Para más adelante» de un papel: lo que el cliente dejó y lo que el taller dejó para después. Con
-- `p_known`, de esto último sólo lo que iba en un presupuesto enviado.
create function public.job_paper_all_later_internal(p_tenant_id uuid, p_job_id uuid, p_known boolean)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with said as materialized (select public.job_paper_later_internal(p_tenant_id, p_job_id) as list)
  select said.list || coalesce((
           select jsonb_agg(one order by n)
             from jsonb_array_elements(public.quote_waiting_paper_internal(p_tenant_id, p_job_id)) with ordinality x(one, n)
            where not exists (select from jsonb_array_elements(said.list) already where already->>'name' = one->>'name')
              and (not p_known or exists (
                select from public.mechanic_job_quote_versions version
                  cross join lateral jsonb_array_elements(case when jsonb_typeof(version.document->'later') = 'array' then version.document->'later' else '[]' end) told
                 where version.tenant_id = p_tenant_id and version.job_id = p_job_id and version.last_sent_at is not null and told->>'name' = one->>'name'))), '[]')
    from said
$$;

do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.job_quote_document_projection_internal(uuid,uuid)', 'false'),
    ('public.job_delivery_document_snapshot_internal(uuid,uuid)', 'true')) as changes(fn, known) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, 'public.job_paper_later_internal(job.tenant_id, job.id)')) <> 2 then
      raise exception 'Revisar la definición actual de %', change.fn;
    end if;
    execute replace(source, 'public.job_paper_later_internal(job.tenant_id, job.id)', format('public.job_paper_all_later_internal(job.tenant_id, job.id, %s)', change.known));
  end loop;
end
$patch$;

revoke all on function public.quote_waiting_paper_internal(uuid, uuid), public.job_paper_all_later_internal(uuid, uuid, boolean)
  from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';
commit;
