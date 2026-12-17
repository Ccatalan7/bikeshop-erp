-- El manual no queda «hecho» porque se fue quien sabe (2026-12-17).
--
-- «Así se hace aquí» (20261217233000) depende de quién mira: sale cuando está en el local
-- quien más sabe. `agent_today_v1` da por hecho lo que deja de estar en la lista, así que al
-- irse esa persona aparecía en «Hecho hoy» sin que nadie hubiera contestado nada (visto en la
-- app el mismo día). No es una cosa por hacer: ya no se sigue en `agent_today_items`.
--
-- Y «cuánto se demora una mantención» encuentra primero el plazo, no el de los proveedores:
-- la cifra lleva las palabras con que se pregunta.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217235000_the_manual_is_not_done_by_leaving.sql

begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
  v_old constant text := $old$where n.grp <> 'coming' and n.kind <> 'source_down'$old$;
  v_new constant text := $new$where n.grp <> 'coming' and n.kind not in ('source_down', 'questions')$new$;
begin
  if position(v_new in v_def) > 0 then
    return;
  end if;
  if position(v_old in v_def) = 0 then
    raise exception 'agent_today_v1 no tiene la parte de lo que se vio hoy';
  end if;
  execute replace(v_def, v_old, v_new);
end;
$patch$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.shop_manual_facts_internal(uuid,timestamptz)'::regprocedure);
  v_old constant text := $old$array['demora', 'plazo', 'fecha', 'cuánto se demora',$old$;
  v_new constant text := $new$array['demora', 'mantención', 'arreglo', 'reparación', 'plazo', 'fecha', 'cuánto se demora',$new$;
begin
  if position(v_new in v_def) > 0 then
    return;
  end if;
  if position(v_old in v_def) = 0 then
    raise exception 'shop_manual_facts_internal no tiene las palabras del plazo';
  end if;
  execute replace(v_def, v_old, v_new);
end;
$patch$;
select public.refresh_shop_manual_facts_all_internal() as cifras_al_dia;

-- Lo que ya quedó como hecho sin serlo. `moved` es «dejó de ser de hoy sin que nadie lo hiciera».
update public.agent_today_items item
   set outcome = 'moved', gone_at = coalesce(item.gone_at, clock_timestamp())
 where item.kind = 'questions' and item.outcome is distinct from 'moved';

commit;
