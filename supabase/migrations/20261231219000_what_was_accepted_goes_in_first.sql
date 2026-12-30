-- Al terminar una bici se avisa si el cliente aceptó algo más y nadie lo agregó.
--
-- Claude lo lee en el chat y lo deja propuesto («Agregar pastillas y disco»), pero ni el paso de la app ni el del servidor lo miraban: la bici se
-- terminaba, la factura salía sin eso y el trabajo quedaba hecho gratis. El 30-dic-2026 había uno así, por terminar.
--
-- El plan de cada trabajo trae ahora `accepted`: qué aceptó, cuánto es y con qué se agrega. La app lo pregunta antes de terminar o entregar; no
-- detiene a nadie: «Terminar sin agregarlo» sigue igual y la propuesta queda en «Hoy».
--
-- Interruptor: `company_settings.job_accepted_mode` = `on`; sin fila, apagado. La app de prueba lo ve igual (20261231209000).
--
-- Contrato: docs/architecture/claude-en-los-chats.md. Prueba: supabase/tests/what_was_accepted_goes_in_first.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231219000_what_was_accepted_goes_in_first.sql.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

-- Lo que aceptó por el chat y sigue propuesto, por trabajo. Lo último que dijo manda.
create function public.job_accepted_extras_internal(p_tenant_id uuid, p_job_ids uuid[])
returns jsonb
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select coalesce(jsonb_object_agg(extra.job_id, jsonb_strip_nulls(jsonb_build_object(
           'id', extra.id, 'names', extra.names, 'amount', nullif(extra.amount, 0)))), '{}'::jsonb)
    from (
      select distinct on (action.job_id) action.job_id, action.id, said.names, said.amount
        from public.chat_review_actions action
        cross join lateral (
          select jsonb_agg(line.name order by line.n) as names, round(sum(line.amount)) as amount
            from (
              -- Algo que se agrega, o una línea que cambia de precio.
              select part.n, left(btrim(part.item->>'nombre'), 80) as name,
                     (coalesce(number.price, 0) - coalesce(number.before, 0)) * coalesce(number.quantity, 1) as amount
                from jsonb_array_elements(
                       case when jsonb_typeof(action.payload->'lineas') = 'array' then action.payload->'lineas' else '[]'::jsonb end
                    || case when jsonb_typeof(action.payload->'cambios') = 'array' then action.payload->'cambios' else '[]'::jsonb end) with ordinality part(item, n)
                cross join lateral (
                  select case when jsonb_typeof(part.item->'precio') = 'number' then (part.item->>'precio')::numeric end as price,
                         case when jsonb_typeof(part.item->'antes') = 'number' then (part.item->>'antes')::numeric end as before,
                         case when jsonb_typeof(part.item->'cantidad') = 'number' then (part.item->>'cantidad')::numeric end as quantity) number
            ) line where nullif(line.name, '') is not null) said
       where action.tenant_id = p_tenant_id and action.job_id = any (p_job_ids) and action.kind = 'task' and action.state = 'proposed'
         and said.names is not null
       order by action.job_id, action.created_at desc, action.id
    ) extra
   where public.trying_new_things_internal(p_tenant_id)
      or exists (select 1 from public.company_settings setting
                  where setting.tenant_id = p_tenant_id and setting.key = 'job_accepted_mode' and lower(btrim(setting.value)) = 'on')
$$;
comment on function public.job_accepted_extras_internal(uuid, uuid[]) is
  'Lo que el cliente aceptó por el chat y nadie agregó al trabajo, por trabajo: con qué propuesta se agrega, qué es y cuánto suma.';
revoke all on function public.job_accepted_extras_internal(uuid, uuid[]) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.job_move_plans_internal_v1(uuid, uuid[])', jsonb_build_array(
  jsonb_build_array(E'  notices boolean;\n', E'  notices boolean;\n  accepted jsonb;\n'),
  jsonb_build_array(E'\n  for j in\n    with jobs as materialized (', E'\n  -- Lo que aceptó y falta agregar (20261231219000).\n  accepted := public.job_accepted_extras_internal(p_tenant_id, p_job_ids);\n\n  for j in\n    with jobs as materialized ('),
  jsonb_build_array(E'              else \'{}\'::jsonb end;\n    return next;', E'              else \'{}\'::jsonb end\n      || case when accepted ? j.job_id::text then jsonb_build_object(\'accepted\', accepted -> j.job_id::text) else \'{}\'::jsonb end;\n    return next;')));

commit;
