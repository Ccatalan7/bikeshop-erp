-- La lectura también anota el modelo (2026-12-23).
--
-- De los productos con stock que se leyeron, 201 de 220 no tenían modelo y a 70 se lo encontró el nombre o la
-- foto (RD-M310, MS-01B). El modelo ordena la búsqueda, sale en la ficha de la tienda y elige la referencia del
-- fabricante. Se escribe sólo donde nadie lo había escrito, y quien estaba editando no lo borra al guardar.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '2min';

do $patch$
declare
  source text;
  function_name text;
  before_text text;
  after_text text;
begin
  for function_name, before_text, after_text in values
    ('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)', '  v_pass integer;', '  v_pass integer;
  v_named integer := 0;'),
    ('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)',
     '  update public.product_sheet_reads
     set state = ''done'', model = p_model, found = (p_reading - ''facts'' - ''doubts'') || jsonb_build_object(''facts'', v_facts),',
     '  -- El modelo del producto, si nadie lo había escrito.
  if r.mode = ''fill'' and nullif(btrim(p_reading->>''model''), '''') is not null then
    begin
      update public.products p set model = left(btrim(p_reading->>''model''), 80), updated_at = clock_timestamp()
       where p.id = r.product_id and p.tenant_id = r.tenant_id and nullif(btrim(p.model), '''') is null;
      get diagnostics v_named = row_count;
    exception when others then
      raise warning ''product_sheet_read model: %'', sqlerrm;
    end;
    v_written := v_written + v_named;
  end if;

  update public.product_sheet_reads
     set state = ''done'', model = p_model, found = (p_reading - ''facts'' - ''doubts'') || jsonb_build_object(''facts'', v_facts,
           ''model_saved'', v_named > 0 or coalesce((r.found->>''model_saved'')::boolean, false)),'),
    ('public.spec_save_product_with_specs_internal_v2(jsonb,boolean,uuid,integer,jsonb,bigint,text,text,timestamptz,jsonb,jsonb,integer)',
     '    p_values := public.product_sheet_read_added_internal(v_id, p_template_id, p_values);
',
     '    p_values := public.product_sheet_read_added_internal(v_id, p_template_id, p_values);
    if p_product ? ''model'' and nullif(btrim(p_product->>''model''), '''') is null and exists (select from public.product_sheet_reads r
        where r.product_id = v_id and r.mode = ''fill'' and (r.found->>''model_saved'')::boolean) then
      p_product := p_product || jsonb_build_object(''model'', v_product.model);
    end if;
')
  loop
    source := pg_get_functiondef(function_name::regprocedure);
    if position(after_text in source) > 0 then continue; end if;
    if cardinality(string_to_array(source, before_text)) <> 2 then
      raise exception 'Revisar %: %', function_name, before_text;
    end if;
    execute replace(source, before_text, after_text);
  end loop;
end
$patch$;

create or replace function public.product_sheet_read_status_v1(p_product_id uuid)
returns jsonb
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object('state', r.state, 'written', coalesce(r.written, 0), 'readAt', r.read_at,
           'model', case when (r.found->>'model_saved')::boolean then p.model end,
           'doubts', case when r.doubts_seen_at is null then to_jsonb(coalesce(r.doubts, '{}')) else '[]'::jsonb end)
    from public.products p
    join public.product_spec_bindings_internal_v1 b on b.product_id = p.id and b.tenant_id = p.tenant_id and b.template_id is not null
    left join public.product_sheet_reads r on r.product_id = p.id and r.mode = 'fill'
   where p.id = p_product_id and p.tenant_id = (select public.user_tenant_id())
     and public.product_sheet_reader_mode_internal(p.tenant_id) = 'on'
$function$;

commit;
