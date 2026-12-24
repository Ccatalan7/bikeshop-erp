-- «Para apernar» es el cambio que va directo a la postiza (2026-12-23).
--
-- El vocabulario lo leía al revés, como el que trae su propia uña. Lo dicen el código de Shimano (ERDTZ500GSD es
-- «P/APERNAR» en un proveedor y «DIRECT ATTACHMENT» en otro) y las fotos de tres cambios de la bodega. Un cambio
-- con uña en una bici con postiza no calza, y al revés tampoco.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

update public.spec_definition_values v
   set reading_terms = case v.code
         when 'con_una_claw' then array(select t from unnest(v.reading_terms) t where t not in ('apernado', 'apernar') order by t)
         else array(select distinct t from unnest(v.reading_terms || array['apernado', 'apernar']) t order by t) end,
       updated_at = now()
  from public.spec_definitions d
 where d.id = v.spec_definition_id and d.key = 'rear_derailleur_mount_type' and d.tenant_id is null and v.tenant_id is null
   and v.code in ('con_una_claw', 'pata_postiza_estandar');

-- Lo que esa lectura dejó mal se archiva; la lectura de la ficha lo vuelve a llenar.
select public.spec_archive_facts_internal_v1(array_agg(f.id), 'Se leyó «apernar» como «con uña»')
  from public.spec_facts f
  join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'rear_derailleur_mount_type' and d.tenant_id is null
  join public.spec_fact_values fv on fv.fact_id = f.id
  join public.spec_definition_values v on v.id = fv.value_id and v.code = 'con_una_claw'
  join public.products p on p.id = f.subject_id and p.tenant_id = f.tenant_id
 where f.subject_type = 'product' and not f.confirmed and f.source <> 'mechanic' and p.name ~* 'apern'
having count(*) > 0;

commit;
