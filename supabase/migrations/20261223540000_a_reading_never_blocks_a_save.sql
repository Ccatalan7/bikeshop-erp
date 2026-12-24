-- La lectura de una ficha nunca frena un guardado (2026-12-23).
--
-- El guardado de un producto se niega si alguien lo cambió desde que se abrió. La lectura automática
-- (20261223530000) también lo cambia: quien estaba editando perdía su trabajo por algo que no hizo nadie.
-- Cada lectura anota desde qué versión partió y en cuál dejó el producto; si entre lo que la persona abrió
-- y lo que hay sólo hubo lecturas, se guarda igual: lo leído se suma y lo que escribió la persona manda.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '2min';

alter table public.product_sheet_reads
  add column if not exists before_it jsonb not null default '[]',
  add column if not exists after_it jsonb;
comment on column public.product_sheet_reads.before_it is
  'Versiones del producto que sólo se diferencian de la actual por lecturas de su ficha.';

create or replace function public.product_version_internal(p_revision bigint, p_updated_at timestamptz)
returns jsonb
language sql immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object('r', p_revision, 'u', extract(epoch from p_updated_at)::text)
$function$;

create or replace function public.product_sheet_only_read_since_internal(
  p_product_id uuid, p_opened jsonb, p_now jsonb)
returns boolean
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select exists (select from public.product_sheet_reads r
    where r.product_id = p_product_id and r.mode = 'fill' and r.after_it = p_now and r.before_it @> jsonb_build_array(p_opened))
$function$;

create or replace function public.product_sheet_read_added_internal(p_product_id uuid, p_template_id uuid, p_values jsonb)
returns jsonb
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_both jsonb;
begin
  select coalesce(jsonb_object_agg(e.key, e.value), '{}') || p_values into v_both
    from jsonb_each(public.spec_product_payload_internal_v1(p_product_id)) e
    join public.spec_facts f on f.subject_type = 'product' and f.subject_id = p_product_id and f.subject_scope is null
      and f.spec_definition_id::text = e.key and f.source = 'inferred' and not f.confirmed
    join public.spec_fact_expert_fills l on l.fact_id = f.id and l.batch = 'lectura'
    join public.spec_template_fields tf on tf.template_id = p_template_id and tf.spec_definition_id = f.spec_definition_id;
  -- Si lo leído choca con lo que escribió la persona, manda la persona.
  if exists (select from jsonb_array_elements(public.spec_validate_draft_internal_v1(p_template_id, public.spec_payload_display_internal_v1(v_both))) i
              where coalesce((i->>'blocking')::boolean, true)) then
    return p_values;
  end if;
  return v_both;
end
$function$;

revoke all on function public.product_version_internal(bigint, timestamptz) from public, anon, authenticated;
revoke all on function public.product_sheet_only_read_since_internal(uuid, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.product_sheet_read_added_internal(uuid, uuid, jsonb) from public, anon, authenticated;

do $patch$
declare
  source text;
  function_name text;
  before_text text;
  after_text text;
begin
  for function_name, before_text, after_text in values
    ('public.spec_save_product_with_specs_internal_v2(jsonb,boolean,uuid,integer,jsonb,bigint,text,text,timestamptz,jsonb,jsonb,integer)',
     'or v_product.updated_at is distinct from p_expected_updated_at) then',
     'or v_product.updated_at is distinct from p_expected_updated_at)
    and not public.product_sheet_only_read_since_internal(v_id, public.product_version_internal(p_expected_revision, p_expected_updated_at),
      public.product_version_internal(v_product.spec_revision, v_product.updated_at)) then'),
    ('public.spec_save_product_with_specs_internal_v2(jsonb,boolean,uuid,integer,jsonb,bigint,text,text,timestamptz,jsonb,jsonb,integer)',
     'raise exception ''Una ficha necesita su plantilla'' using errcode = ''23514'';
  end if;',
     'raise exception ''Una ficha necesita su plantilla'' using errcode = ''23514'';
  end if;
  -- Lo que se leyó mientras alguien editaba se suma a lo suyo.
  if p_template_id is not null and not p_is_new and (v_product.spec_revision is distinct from p_expected_revision
    or v_product.updated_at is distinct from p_expected_updated_at) then
    p_values := public.product_sheet_read_added_internal(v_id, p_template_id, p_values);
  end if;'),
    ('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)', '  v_pass integer;', '  v_pass integer;
  v_from jsonb;'),
    ('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)',
     '  -- Dos vueltas: el dato del que depende otro puede venir después en la lista.',
     '  -- De qué versión parte: quien tenía el producto abierto guarda igual (20261223540000).
  select public.product_version_internal(p.spec_revision, p.updated_at) into v_from from public.products p where p.id = r.product_id for update;
  -- Dos vueltas: el dato del que depende otro puede venir después en la lista.'),
    ('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)',
     '         written = v_written, doubts = v_doubts,',
     '         written = v_written, doubts = v_doubts,
         before_it = case when v_written = 0 then before_it when after_it = v_from then before_it || jsonb_build_array(v_from) else jsonb_build_array(v_from) end,
         after_it = case when v_written = 0 then after_it else
           (select public.product_version_internal(p.spec_revision, p.updated_at) from public.products p where p.id = r.product_id) end,')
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

commit;
