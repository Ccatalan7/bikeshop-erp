-- Cómo le ha ido a una marca en el taller, al lado de su nota.
--
-- La nota es criterio (20261230010000). Esto es lo único que el ERP sabe por sí
-- solo: en cuántos trabajos entregados se puso una pieza de esa marca y en
-- cuántas de esas bicicletas hubo que poner otra del mismo tipo antes de cuatro
-- meses. No dice por qué —una cámara se pincha igual— y con pocos casos no
-- prueba nada: por eso se muestra la cuenta y no un porcentaje ni otra nota.
-- Nadie tiene que anotar nada para que exista.

begin;
set local lock_timeout = '3s';

create or replace function public.part_grade_record_v1(p_kind text, p_brand_id uuid, p_product_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'part_grade_forbidden' using errcode = '42501';
  end if;
  return (
    with kind as materialized (
      -- Las fichas de ese tipo; una unida cuenta por la que quedó.
      select product.id, coalesce(kept.brand_id, product.brand_id) as brand_id, member.product_id as kept_id
        from public.stock_need_products member
        join public.products product on product.tenant_id = member.tenant_id
         and (product.id = member.product_id or product.merged_into_product_id = member.product_id)
        left join public.products kept on kept.id = member.product_id and kept.tenant_id = member.tenant_id
       where member.tenant_id = v_tenant and split_part(member.need_key, ':', 1) = p_kind
    ), put as materialized (
      select distinct job.id as job_id, coalesce(link.bike_id, job.bike_id) as bike_id, job.arrival_date, job.delivered_at,
             kind.brand_id, kind.kept_id
        from kind
        join public.mechanic_job_items item on item.product_id = kind.id and item.tenant_id = v_tenant
        join public.mechanic_jobs job on job.id = item.job_id and job.tenant_id = v_tenant and job.deleted_at is null
        left join public.mechanic_job_bikes link on link.id = item.job_bike_id and link.tenant_id = v_tenant
       where coalesce(link.bike_id, job.bike_id) is not null
    ), mine as (
      select put.job_id, put.bike_id, put.delivered_at,
             exists (select 1 from put later
                      where later.bike_id = put.bike_id and later.job_id <> put.job_id
                        and coalesce(later.arrival_date, later.delivered_at) > put.delivered_at
                        and coalesce(later.arrival_date, later.delivered_at) <= put.delivered_at + interval '4 months') as again
        from put
       where put.delivered_at is not null
         and case when p_product_id is not null then put.kept_id = p_product_id else put.brand_id = p_brand_id end
    )
    select jsonb_build_object('put', count(distinct job_id), 'again', count(distinct job_id) filter (where again)) from mine
  );
end;
$function$;

revoke all on function public.part_grade_record_v1(text, uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function public.part_grade_record_v1(text, uuid, uuid) to authenticated;

comment on function public.part_grade_record_v1(text, uuid, uuid) is
  'En cuántos trabajos entregados se puso esa marca en ese tipo de pieza (o esa ficha) y en cuántos hubo que poner otra del mismo tipo antes de cuatro meses (20261230011000). Es una cuenta, no una nota.';

commit;
