-- «¿Le pido a X?» se contestaba sumando lo que falta, y el carro que ve el equipo trae
-- además lo que cambió una persona, lo que espera un trabajo y lo que va de paso. El
-- 2026-12-29 «Hoy» presentaba un pedido y el asistente decía que faltaba poco más de la
-- mitad. Con la cabecera nueva, la lectura trae cada carro como sale en Compras.
begin;

set local lock_timeout = '4s';

create or replace function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $patch$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez en %', left(v_edit->>0, 80), p_function;
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$patch$;

create or replace function public.assistant_supplier_carts_internal(p_tenant_id uuid)
returns jsonb
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- Lo mismo que Compras y «Hoy» (`stock_orders_internal`), con a quién le toca.
  with carts as materialized (
    select o.*, row_number() over (order by coalesce(t.due, false) desc, o.loses desc, o.supplier) as ord,
           coalesce(t.due, false) as due, coalesce(t.waits, false) as waits
      from public.stock_orders_internal(p_tenant_id) o
      left join public.stock_supplier_turns_internal(p_tenant_id, statement_timestamp()) t on t.supplier_id = o.supplier_id
  )
  select jsonb_build_object(
    'cartCount', (select count(*) from carts),
    'carts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'supplier', left(c.supplier, 80), 'things', c.things, 'units', c.units,
               -- Sin el costo de algo, el total no se dice.
               'total', c.payable, 'soldOut', c.gone, 'forJobs', c.jobs, 'due', c.due, 'waitsForSale', c.waits,
               'lines', (select coalesce(string_agg((n.value->>'label') || ' × ' || (n.value->>'suggest'), '; ' order by n.ord), '')
                           from jsonb_array_elements(c.needs) with ordinality n(value, ord) where n.ord <= 15)
                        || case when c.things > 15 then '; y ' || (c.things - 15) || ' más' else '' end) order by c.ord)
        from carts c where c.ord <= 10), '[]'::jsonb));
$function$;
revoke all on function public.assistant_supplier_carts_internal(uuid) from public, anon, authenticated;

select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$if v_headers is not null and v_headers ->> 'x-vinabike-stock-calendar' is distinct from '1' then$old$,
    $new$if v_headers is not null and coalesce(v_headers ->> 'x-vinabike-stock-calendar', '') not in ('1', '2') then$new$),
  jsonb_build_array(
    $old$  ) into v_calendar;
  return public.assistant_tool_envelope_internal_v1$old$,
    $new$  ) into v_calendar;
  -- El gateway que ya los entiende los pide con «2».
  if v_headers is null or v_headers ->> 'x-vinabike-stock-calendar' = '2' then
    v_calendar := v_calendar || public.assistant_supplier_carts_internal(v_tenant);
  end if;
  return public.assistant_tool_envelope_internal_v1$new$)));

commit;
