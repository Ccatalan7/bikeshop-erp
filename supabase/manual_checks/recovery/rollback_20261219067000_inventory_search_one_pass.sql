-- Primero volver al gateway que llama a v9. Esa función sigue intacta.
-- Retirar exclusivamente lo instalado por 067000, sin arrastrar dependencias.
begin;
set local lock_timeout='5s';
set local statement_timeout='60s';

do $guard$
begin
  if not has_function_privilege('authenticated',
    'public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)', 'execute') then
    raise exception 'Falta la búsqueda anterior para el gateway';
  end if;
  if exists (
    select 1 from (values
    ('assistant_runtime.inventory_catalog_v10(uuid,text)','795c80457060a2da136bdf270487127e'),
    ('assistant_runtime.inventory_infer_v10(uuid,text[],jsonb)','c0e3412160604e98b26c9f66c96d673b'),
    ('assistant_runtime.inventory_part_v10(uuid,text,text,text)','db4fe4253392a8918acca6b3d45ca599'),
    ('assistant_runtime.inventory_number_v10(numeric,text,jsonb)','a2a43dd7fb5eb3f7138ea09704b60f08'),
    ('assistant_runtime.inventory_definitions_v10(uuid)','e154971962a540939fcf40acbf2e2a43'),
    ('assistant_runtime.inventory_source_v10(uuid,uuid,uuid,text,jsonb,text,text,text)','647a2ac8e9c4a5d7c31c8f73bc72b01f'),
    ('assistant_runtime.inventory_dimensions_v10(uuid,uuid[],jsonb,jsonb,jsonb)','2d476dbd0c6f5b24b35be7988b0b4201'),
    ('assistant_runtime.inventory_text_v10(text,text,text,text,text,text)','2b4e18223b3c1c82a61d70c9d54f995e'),
    ('assistant_runtime.inventory_validate_v10(uuid,jsonb,jsonb)','e83928c8aaf5d41f7efde21b0fb61484'),
    ('assistant_runtime.inventory_plan_v10(uuid,text,text,text,assistant_runtime.inventory_product_v10[],jsonb,boolean,text[],integer,jsonb)','e5647e1a4cb2182b8e3ab89f02431548'),
    ('public.assistant_search_inventory_v10(text,text,text,jsonb,jsonb,text,text,integer,text,text)','a23c1ae3e496a6eeb0a640f9969e806e')
    ) expected(signature,digest)
    join pg_proc p on p.oid=to_regprocedure(expected.signature)
    where md5(p.prosrc)<>expected.digest
  ) then
    raise exception 'La búsqueda de inventario cambió después de 067000';
  end if;
end
$guard$;

drop function if exists public.assistant_search_inventory_v10(text,text,text,jsonb,jsonb,text,text,integer,text,text);
drop function if exists assistant_runtime.inventory_plan_v10(uuid,text,text,text,assistant_runtime.inventory_product_v10[],jsonb,boolean,text[],integer,jsonb);
drop function if exists assistant_runtime.inventory_validate_v10(uuid,jsonb,jsonb);
drop function if exists assistant_runtime.inventory_text_v10(text,text,text,text,text,text);
drop function if exists assistant_runtime.inventory_dimensions_v10(uuid,uuid[],jsonb,jsonb,jsonb);
drop function if exists assistant_runtime.inventory_source_v10(uuid,uuid,uuid,text,jsonb,text,text,text);
drop function if exists assistant_runtime.inventory_definitions_v10(uuid);
drop function if exists assistant_runtime.inventory_number_v10(numeric,text,jsonb);
drop function if exists assistant_runtime.inventory_part_v10(uuid,text,text,text);
drop function if exists assistant_runtime.inventory_infer_v10(uuid,text[],jsonb);
drop function if exists assistant_runtime.inventory_catalog_v10(uuid,text);
drop type if exists assistant_runtime.inventory_product_v10;
commit;
