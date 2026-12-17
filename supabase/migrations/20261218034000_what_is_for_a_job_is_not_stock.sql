-- Lo que es de un trabajo no es stock para vender (2026-12-18).
--
-- «Lo que no puede faltar» decía cuánto queda «sin lo apartado en trabajos», y restaba
-- sólo lo apartado a mano, que nadie usa. Con una cadena en el estante y un trabajo
-- aprobado que la lleva, decía que quedaba una: se pedía de menos. Ahora descuenta lo que
-- llevan los trabajos que siguen adelante (`job_parts_lines_internal`): primero del
-- estante, después de la caja que llegó y al final de lo que viene.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $patch$
declare
  v_def text := pg_get_functiondef('public.stock_needs_now_internal(uuid)'::regprocedure);
  v_cte_old constant text := $old$  ), buying as ($old$;
  v_cte_new constant text := $new$  ), jobs as (
    -- Lo que ya es de un trabajo que sigue adelante (20261218034000).
    select member.need_key, sum(line.wanted) as units
      from public.job_parts_lines_internal(p_tenant_id) line
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = line.product_id
     group by member.need_key
  ), buying as ($new$;
  v_have_old constant text := $old$           coalesce(shelf.have, 0) as have, coalesce(shelf.negatives, 0) as negatives,
           coalesce(incoming.on_site, 0) as on_site, coalesce(incoming.coming, 0) as coming,$old$;
  v_have_new constant text := $new$           greatest(coalesce(shelf.have, 0) - coalesce(jobs.units, 0), 0)::integer as have, coalesce(shelf.negatives, 0) as negatives,
           greatest(coalesce(incoming.on_site, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0), 0), 0) as on_site,
           greatest(coalesce(incoming.coming, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0) - coalesce(incoming.on_site, 0), 0), 0) as coming,$new$;
  v_join_old constant text := $old$      left join incoming on incoming.need_key = need.need_key$old$;
  v_join_new constant text := $new$      left join incoming on incoming.need_key = need.need_key
      left join jobs on jobs.need_key = need.need_key$new$;
begin
  if position('job_parts_lines_internal' in v_def) = 0 then
    if position(v_cte_old in v_def) = 0 or position(v_have_old in v_def) = 0 or position(v_join_old in v_def) = 0 then
      raise exception 'stock_needs_now_internal cambió: revisar el parche';
    end if;
    execute replace(replace(replace(v_def, v_cte_old, v_cte_new), v_have_old, v_have_new), v_join_old, v_join_new);
  end if;
end;
$patch$;

commit;
