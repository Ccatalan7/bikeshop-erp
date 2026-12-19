-- El papel y la tabla usan las mismas líneas del presupuesto (20261219070000).
-- La tabla sólo compara líneas, descuento y total. Si la huella cambió, la versión
-- anterior armaba el papel completo, incluida la historia de la bicicleta y los
-- datos de la tienda. La comparación ya tiene el descuento y el total. Ahora pide
-- las mismas líneas que el papel, con sus nombres, orden y redondeo de impresión.
-- El papel sigue incluyendo todo y los documentos guardados quedan intactos.
-- PostgreSQL 17 conserva el plan de la suma por trabajo en PL/pgSQL.
-- Como en R-134, el filtro resuelve el taller una vez por consulta.
--
-- Prueba: supabase/tests/job_quote_versions_skip_unrelated_history.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219070000_job_quote_versions_skip_unrelated_history.sql

begin;
set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- Sólo se admiten la versión anterior y la de esta migración.
do $guard$
declare
  changed text;
begin
  select string_agg(e.fn, ', ') into changed
    from (values
      ('public.workshop_notice_quote_total_internal(public.mechanic_jobs)', 'dfcd569ef057abf224b4445e4e6df5e6', 'a08f018f6ea12bb41baa07a0f1c25a0a', 'plpgsql'),
      ('public.job_quote_paper_lines_json_internal(uuid,uuid)', null, 'ed0f9628e0c4b3eac46041683e8d4254', 'plpgsql'),
      ('public.job_quote_document_projection_internal(uuid,uuid)', 'f479c5e8dffbd8ef21a25d77d7913db2', 'f5d2a5b7edc1000a4a53f746d80b001b', 'sql'),
      ('public.mechanic_job_quote_versions_v1(uuid[])', '05fd2f1eaf60d191cc26db39514ddf5e', '8754d7427f7f38b7892becdc4724c882', 'sql')
    ) e(fn, previous, installed, language)
    left join pg_proc p on p.oid = to_regprocedure(e.fn)
    left join pg_language l on l.oid = p.prolang
   where not (
       (e.previous is null and p.oid is null)
       or (p.oid is not null and (
           (e.previous is not null and l.lanname = 'sql' and md5(p.prosrc) = e.previous)
        or (l.lanname = e.language and md5(p.prosrc) = e.installed))));
  if changed is not null then
    raise exception 'Cambió la definición de %', changed;
  end if;
end;
$guard$;

CREATE OR REPLACE FUNCTION public.workshop_notice_quote_total_internal(p_job public.mechanic_jobs)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select round(greatest(coalesce(sum(item.total_price), 0) - coalesce(p_job.discount_amount, 0), 0))
      from public.mechanic_job_items item
     where item.job_id = p_job.id
       and item.tenant_id = p_job.tenant_id
  );
end;
$function$;

create or replace function public.job_quote_paper_lines_json_internal(p_tenant_id uuid, p_job_id uuid)
returns jsonb
language plpgsql stable security invoker
set search_path to 'public', 'pg_temp'
as $function$
begin
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
        'kind', line.kind,
        'name', line.name,
        'detail', line.detail,
        'quantity', line.quantity,
        'unit_price', line.unit_price,
        'total', line.amount,
        -- `5 × $500`, sólo cuando son varias iguales.
        'each_one', line.each_one,
        'reason', line.reason,
        'safety', nullif(line.safety, false),
        'catalog_name', line.catalog_name,
        'position', line.ord)) order by line.rank, line.ord)
      from public.job_paper_lines_internal(p_tenant_id, p_job_id) line
  ), '[]'::jsonb);
end;
$function$;
revoke all on function public.job_quote_paper_lines_json_internal(uuid,uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.job_quote_document_projection_internal(p_job_id uuid, p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'job_id', job.id,
    'job_number', job.job_number,
    'valid_until', job.quotation_valid_until,
    'customer', jsonb_build_object('name', nullif(btrim(customer.name), '')),
    'item', public.workshop_notice_item_internal(job),
    'lines', public.job_quote_paper_lines_json_internal(job.tenant_id, job.id),
    'later', public.job_paper_later_internal(job.tenant_id, job.id),
    'subtotal', (
      select round(coalesce(sum(item.total_price), 0))
        from public.mechanic_job_items item
       where item.job_id = job.id
         and item.tenant_id = job.tenant_id
    ),
    'discount', round(coalesce(job.discount_amount, 0)),
    'total', public.workshop_notice_quote_total_internal(job),
    'storefront', public.storefront_identity_internal(job.tenant_id)
  )
    from public.mechanic_jobs job
    left join public.customers customer
      on customer.id = job.customer_id
     and customer.tenant_id = job.tenant_id
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id
     and job.deleted_at is null;
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_quote_versions_v1(p_job_ids uuid[])
 RETURNS TABLE(job_id uuid, versions jsonb, pending jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with jobs as (
    select job.*
      from public.mechanic_jobs job
     where job.tenant_id = (select public.user_tenant_id())
       and job.id = any (coalesce(p_job_ids, '{}'::uuid[]))
       and job.deleted_at is null
  ), versions as (
    select version.*,
           lag(version.document) over (partition by version.job_id order by version.version) as before_document,
           lag(version.total) over (partition by version.job_id order by version.version) as before_total,
           row_number() over (partition by version.job_id order by version.version desc) as from_last
      from public.mechanic_job_quote_versions version
      join jobs job on job.id = version.job_id and job.tenant_id = version.tenant_id
  ), now_is as materialized (
    -- El total y el descuento ya están aquí. Sólo si cambió se necesitan las líneas impresas.
    select sent.job_id, public.job_quote_compare_internal(sent.tenant_id, sent.job_id) as document
      from versions sent
     where sent.from_last = 1
  )
  select job.id,
         coalesce((
           select jsonb_agg(jsonb_build_object(
               'id', version.id,
               'version', version.version,
               'total', version.total,
               'first_sent_at', version.first_sent_at,
               'last_sent_at', version.last_sent_at,
               'sends', version.sends,
               'source', version.source,
               'has_lines', version.document is not null,
               'approved', exists (
                 select 1 from public.mechanic_job_approvals approval
                  where approval.tenant_id = job.tenant_id
                    and approval.job_id = job.id
                    and approval.quote_version_id = version.id
                    and approval.undone_at is null),
               'changes', case
                 when version.version = 1 then null
                 when version.document is not null and version.before_document is not null
                   then public.mechanic_job_quote_diff_internal(version.before_document, version.document)
                 else jsonb_build_object('lines', '[]'::jsonb, 'discount', 0,
                   'amount', version.total - coalesce(version.before_total, 0))
               end)
             order by version.version desc)
             from versions version
            where version.job_id = job.id
         ), '[]'::jsonb),
         (
           select case
             when current_doc.document is null then null
             when last_version.content_hash = public.mechanic_job_quote_content_hash_internal(current_doc.document) then null
             when last_version.document is null
               and round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)) = last_version.total
               then null
             else jsonb_build_object(
               'total', round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)),
               'changes', case
                 when last_version.document is not null
                   then public.mechanic_job_quote_diff_internal(last_version.document,
                          jsonb_set(current_doc.document, '{lines}',
                            public.job_quote_paper_lines_json_internal(job.tenant_id, job.id)))
                 else jsonb_build_object('lines', '[]'::jsonb, 'discount', 0,
                   'amount', round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)) - last_version.total)
               end)
           end
             from versions last_version
             join now_is current_doc on current_doc.job_id = last_version.job_id
            where last_version.job_id = job.id
              and last_version.from_last = 1
         )
    from jobs job;
$function$;

commit;
