-- Un trabajo pagado no pide aprobar lo que se agregó desde su factura.
--
-- El 2026-12-30 se cambiaron las pastillas de un trabajo desde la factura, al mismo precio, y se pagó entero. El trabajo quedó pidiendo «cambio por
-- aprobar» por $0, y el asistente lo contaba entre los que cambiaron sin decirle al cliente. Lo pagado se compara línea por línea por su id, y la
-- línea que nace en la factura no lleva id: el trabajo le pone uno propio. De 633 facturas de trabajos pagadas, 103 tienen alguna así.
--
-- Ahora esa línea se reconoce por su pieza y su nombre, una por una. Una pieza que la factura no tiene, o más cara, sigue pidiendo aprobación.
-- Las versiones y las aprobaciones siempre llevan id: para ellas no cambia nada.
--
-- No escribe datos. Prueba: supabase/tests/job_move.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231550000_a_line_added_on_the_invoice_is_paid.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.job_move_changed_internal_v1(jsonb, jsonb, boolean)', jsonb_build_array(
  jsonb_build_array($a$  delta numeric;
begin
$a$, $b$  delta numeric;
  loose jsonb;
  spot integer;
begin
$b$),
  jsonb_build_array($a$    from jsonb_array_elements(p_then) l where l ->> 'id' is not null;
$a$, $b$    from jsonb_array_elements(p_then) l where l ->> 'id' is not null;
  -- Lo que se agrega desde la factura queda ahí sin id; el trabajo le pone el suyo (20261231550000).
  select coalesce(jsonb_agg(l), '[]'::jsonb) into loose
    from jsonb_array_elements(p_then) l where l ->> 'id' is null;
$b$),
  jsonb_build_array($a$    if old_item is null then return true; end if;
$a$, $b$    if old_item is null then
      -- La misma pieza, con el mismo nombre; cada línea sin id vale por una sola. El precio, la cantidad y la bici se miran abajo.
      select (n - 1)::integer, l into spot, old_item
        from jsonb_array_elements(loose) with ordinality x(l, n)
       where coalesce(nullif(l->>'service_product_id',''), nullif(l->>'product_id',''))
             is not distinct from coalesce(nullif(item->>'service_product_id',''), nullif(item->>'product_id',''))
         and l->>'product_name' is not distinct from item->>'product_name'
       order by (l->>'job_bike_id' is not distinct from item->>'job_bike_id') desc,
                ((l->>'quantity')::numeric is not distinct from (item->>'quantity')::numeric) desc,
                ((l->>'unit_price')::numeric is not distinct from (item->>'unit_price')::numeric) desc, n
       limit 1;
      if old_item is null then return true; end if;
      loose := loose - spot;
    end if;
$b$)));

commit;
