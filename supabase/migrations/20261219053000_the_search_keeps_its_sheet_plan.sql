-- R-136 · La búsqueda del inventario guarda el plan de la ficha (2026-12-19).
--
-- El asistente buscó «consumible de taller» y la búsqueda se cortó a los 4,5 s: el dueño leyó «el
-- inventario no respondió». Con palabras que no son de ningún producto, la búsqueda deduce filtros
-- técnicos y los prueba en las 1.815 fichas activas. Cada prueba pregunta qué definición usa ese
-- producto, y esa pregunta es `language sql` con `SET`: PostgreSQL 17 la vuelve a planificar cada
-- vez que otra función la llama. 3.718 preguntas a 1,9 ms: 6,9 de los 7,8 segundos. Es la causa de
-- R-132 a R-134, pagada por producto.
--
-- Las mismas dos preguntas, palabra por palabra, en plpgsql, que guarda el plan por conexión.
-- Medido en producción sin guardar nada: 7.754 → 1.255 ms, y las seis búsquedas comparadas
-- devuelven lo mismo.
-- Prueba: supabase/tests/the_search_keeps_its_sheet_plan.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219053000_the_search_keeps_its_sheet_plan.sql

begin;

set local lock_timeout = '5s';

-- La versión de hoy, o la que deja este archivo: así se puede completar un despliegue a medias.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.spec_product_field_definition_internal_v1(uuid,uuid,text)', 'f7d7d4125a940d2a0ff35d72be2782b7', '835777b58239a9e2d1c362074a32d857'),
      ('public.spec_product_field_is_active_internal_v1(uuid,uuid,text)', '2299a8e76393ad0b035d639ed6cc753c', '875819fbc316b2f2ad0814df0f078adb')
    ) expected(fn, body, left_by_this)
   where not exists (
     select 1 from pg_proc p
      where p.oid = expected.fn::regprocedure
        and md5(p.prosrc) in (expected.body, expected.left_by_this));
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

-- Lo que responde cada ficha que hoy tiene una definición, antes de cambiar nada.
create temp table answers_before on commit drop as
  select product.tenant_id, product.id, definition.key,
         public.spec_product_field_definition_internal_v1(product.tenant_id, product.id, definition.key) as answer
    from (select p.tenant_id, p.id from public.products p order by md5(p.id::text) limit 120) product
   cross join (select d.key from public.spec_definitions d group by d.key order by d.key limit 60) definition;

create or replace function public.spec_product_field_definition_internal_v1(
  p_tenant_id uuid, p_product_id uuid, p_field_key text)
returns uuid
language plpgsql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  return (
 select case when count(distinct d.id)=1 then (array_agg(distinct d.id))[1] end
 from public.product_spec_bindings_internal_v1 b
 join public.spec_templates t on t.id=b.template_id
 join public.spec_template_fields f on f.template_id=t.id
 join public.spec_definitions d on d.id=f.spec_definition_id
 where b.tenant_id=p_tenant_id and b.product_id=p_product_id and d.key=p_field_key
   and (d.tenant_id is null or d.tenant_id=b.tenant_id)
   and coalesce(t.form_contract->'roles'->>d.key,'primary')<>'legacy'
  );
end;
$function$;

create or replace function public.spec_product_field_is_active_internal_v1(
  p_tenant_id uuid, p_product_id uuid, p_field_key text)
returns boolean
language plpgsql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  return public.spec_product_field_definition_internal_v1(p_tenant_id,p_product_id,p_field_key) is not null;
end;
$function$;

do $same$
declare
  v_different integer;
begin
  select count(*) into v_different
    from answers_before before
   where before.answer is distinct from
           public.spec_product_field_definition_internal_v1(before.tenant_id, before.id, before.key)
      or (before.answer is not null) is distinct from
           public.spec_product_field_is_active_internal_v1(before.tenant_id, before.id, before.key);
  if v_different > 0 then
    raise exception 'The sheet answers differently in % cases', v_different;
  end if;
end;
$same$;

comment on function public.spec_product_field_definition_internal_v1(uuid,uuid,text) is
  'Qué definición de la ficha usa un producto para un campo. En plpgsql para que guarde su plan: la búsqueda del inventario la pregunta una vez por producto (R-136).';
comment on function public.spec_product_field_is_active_internal_v1(uuid,uuid,text) is
  'Si un producto tiene ese campo en su ficha. En plpgsql para que guarde su plan (R-136).';

commit;
