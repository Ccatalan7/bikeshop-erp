-- Una tarea por bici. La hoja sigue siendo la fuente de verdad: deshacer
-- la última marca recupera la espera desde la recepción, sin crear tareas.
-- Prueba: supabase/tests/quick_review_tasks.sql
begin;
set local lock_timeout = '5s';

create or replace function public.quick_review_progress_internal(p_request text, p_sheet jsonb)
returns jsonb
language plpgsql immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_request text := btrim(regexp_replace(coalesce(p_request, ''), '\s+', ' ', 'g'));
  v_check constant text := '\m(diagnost(ic(o|ar)|iqu(e|en))|revis(ion|ar|e|en)|cheque(o|ar))\M';
  v_kind text;
  v_parts text[];
begin
  -- El intérprete llama «review» también a un sustantivo sin verbo («una
  -- cadena») y «full» a una mantención general. Aquí debe pedir diagnóstico.
  if v_request = '' then
    v_kind := 'routine';
  else
    -- «Sin revisión» sigue siendo un pedido anotado, jamás una rutina.
    -- Conservar los cortes entre pedidos antes de normalizar espacios.
    -- «Una cadena + revisar frenos» sólo abre frenos. «Revisar frenos
    -- y ruedas» conserva las dos partes bajo el mismo verbo.
    v_request := regexp_replace(translate(lower(p_request), 'áéíóú', 'aeiou'),
                                 E'[+.;\\n\\r]+', '+', 'g');
    v_request := regexp_replace(regexp_replace(v_request, '\s+', ' ', 'g'),
        '\m(sin|no( (requiere|pide|necesita|quiere))?)( una?)? ' || v_check, '', 'g');
    if v_request !~ v_check then
      return '{"kind":"direct","total":0,"missing":0,"parts":[]}'::jsonb;
    end if;
    v_request := regexp_replace(v_request, '(,| y | mas ) *(?=' || v_check || ')', '+', 'g');
    select array_agg(distinct a.part) into v_parts
      from string_to_table(v_request, '+') piece(request)
      cross join lateral public.job_request_asks_internal(piece.request) a
     where piece.request ~ v_check and a.kind in ('review', 'full');
    v_kind := case when v_parts is null or 'all' = any(v_parts) then 'full' else 'specific' end;
  end if;

  return (
    with questions(ord, key, piece, part, paired) as (values
      (1, 'drive', 'dirt:cleaning', 'drivetrain', false),
      (2, 'brake', 'brake:brakes', 'brakes', true),
      (3, 'wheel', 'wheel:truing', 'truing', true),
      (4, 'chain', 'chain:chain', 'chain', false),
      (5, 'gears', 'sprockets:sprockets', 'sprockets', false),
      (6, 'shift', 'cables:shifting', 'shifting', false),
      (7, 'hub', 'bearing:hubs', 'hubs', true)
    ), seen as materialized (
      select a.key, a.side
        from public.job_sheet_asks_internal(p_sheet, null) a
       where a.seen and case a.key
         when 'brake:brakes' then a.reason is not null
           or p_sheet -> (a.side || '_brake') -> 'symptom_keys' = '["none"]'::jsonb
         -- Una piola buena por sí sola no dice que los cambios pasen bien.
         when 'cables:shifting' then p_sheet #>> '{drivetrain,shifting_condition}' = 'ok'
           or p_sheet #>> '{drivetrain,rear_derailleur_condition}' in ('attention', 'bent', 'replace')
           or a.reason is not null
         else true end
    ), checked as (
      select q.ord, q.key,
             (exists (select 1 from seen s where s.key = q.piece and s.side = 'none')) as single_done,
             array(select x.side from unnest(array['front','rear']) x(side)
                    where q.paired and not exists (
                      select 1 from seen s where s.key = q.piece and s.side = x.side)) as missing_sides,
             q.paired
        from questions q
       where (v_kind = 'routine' and q.ord <= 3)
          or (v_kind = 'full' and q.ord <= 6)
          or (v_kind = 'specific' and q.part = any(v_parts))
    ), progress as (
      select c.*, case when c.paired then cardinality(c.missing_sides) = 0 else c.single_done end as done
        from checked c
    )
    select jsonb_build_object(
      'kind', v_kind, 'total', count(*), 'missing', count(*) filter (where not p.done),
      'parts', coalesce(jsonb_agg(jsonb_build_object(
        'key', p.key, 'done', p.done, 'missing_sides', p.missing_sides) order by p.ord), '[]'::jsonb))
      from progress p
  );
end;
$$;
revoke all on function public.quick_review_progress_internal(text, jsonb) from public, anon, authenticated, service_role;

-- Envíos actuales y anteriores al registro de versiones. La lectura de Hoy
-- y la escritura del borrador comparten este corte, independiente de la sombra.
create function public.quick_review_sent_internal(p_job public.mechanic_jobs)
returns boolean language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select p_job.diagnostic_sent_at is not null or exists (
    select from public.mechanic_job_quote_versions v
     where v.tenant_id = p_job.tenant_id and v.job_id = p_job.id and v.first_sent_at is not null)
    or exists (select from public.workshop_customer_notices n where n.tenant_id = p_job.tenant_id
                 and n.job_id = p_job.id and n.kind = 'quote_ready' and (n.sent_at is not null or n.state = 'sent'))
$$;
revoke all on function public.quick_review_sent_internal(public.mechanic_jobs)
  from public, anon, authenticated, service_role;

-- Lectura independiente de Hoy. Sin precios, ni efectos en el historial de
-- la agenda. La ficha de quien revisa no requiere una cuenta del ERP.
create or replace function public.quick_review_today_v1()
returns table (
  job_id uuid, job_number text, job_bike_id uuid, bike_id uuid, bike_name text,
  arrived_at timestamptz, reviewer_id uuid, reviewer_name text, progress jsonb
)
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or auth.uid() is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  if public.quick_review_on_internal(v_tenant) is not true then return; end if;

  return query
  with reviewer as (
    select e.id, nullif(btrim(e.first_name), '') as name
      from public.company_settings s
      join public.employees e on e.tenant_id = s.tenant_id and e.id::text = btrim(s.value, '" ')
     where s.tenant_id = v_tenant and s.key = 'shop_quick_reviewer' and e.status = 'active'
  ), tasks as materialized (
    select j.id, j.job_number::text, link.id as link_id, b.id as bike_id,
           btrim(concat_ws(' ', b.brand, b.model)) as bike_name, coalesce(j.arrival_date, j.created_at) as since,
           public.quick_review_progress_internal(
             coalesce(nullif(btrim(link.work_requested), ''), j.client_request), link.diagnosis_sheet_data) as progress
      from public.workshop_active_jobs_internal_v1(v_tenant) a
      join public.mechanic_jobs j on j.tenant_id = v_tenant and j.id = a.job_id
      left join public.job_statuses s on s.tenant_id = j.tenant_id and s.id = j.status_id
      join public.mechanic_job_bikes link on link.tenant_id = j.tenant_id and link.job_id = j.id
      join public.bikes b on b.tenant_id = link.tenant_id and b.id = link.bike_id
     where j.intake_kind = 'bike' and j.workflow_kind in ('quotation', 'service')
       and coalesce(s.stage, public.job_status_default_stage(coalesce(s.code, j.status))) = 'recepcion'
       and coalesce(j.quotation_status, 'pending') = 'pending'
       and j.approved_by_customer is not true and link.approved_by_customer is not true
       and j.invoice_id is null and j.is_invoiced is not true
       and not public.quick_review_sent_internal(j)
       and not exists (select from public.mechanic_job_approvals ap
                        where ap.tenant_id = v_tenant and ap.job_id = j.id and ap.undone_at is null)
  )
  select t.id, t.job_number, t.link_id, t.bike_id, t.bike_name, t.since, r.id, r.name, t.progress
    from tasks t
    left join reviewer r on true
   where (t.progress->>'missing')::integer > 0
   order by t.since, t.link_id;
end;
$$;
revoke all on function public.quick_review_today_v1() from public, anon, service_role;
grant execute on function public.quick_review_today_v1() to authenticated;
commit;
