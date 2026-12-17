-- Vuelta atrás de 20261217235000: lo del manual vuelve a seguirse como una cosa por hacer, y
-- la cifra del plazo pierde las palabras que se le sumaron.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
begin
  execute replace(v_def, $new$where n.grp <> 'coming' and n.kind not in ('source_down', 'questions')$new$,
                         $old$where n.grp <> 'coming' and n.kind <> 'source_down'$old$);
end;
$patch$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.shop_manual_facts_internal(uuid,timestamptz)'::regprocedure);
begin
  execute replace(v_def, $new$array['demora', 'mantención', 'arreglo', 'reparación', 'plazo',$new$, $old$array['demora', 'plazo',$old$);
end;
$patch$;

commit;
