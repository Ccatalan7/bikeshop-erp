-- Vuelve atrás 20261230120000: cada envío abre su cotización.
begin;
set local lock_timeout = '3s';
do $undo$
declare
  v_def text := pg_get_functiondef('public.request_public_customer_quote_v1(uuid, jsonb)'::regprocedure);
  v_from integer := position(E'  -- Lo mismo otra vez, para agregar algo que no dijo' in v_def);
  v_to integer := position(E'  -- Freno a una cuenta que manda de más:' in v_def);
begin
  if v_from = 0 or v_to <= v_from then
    raise exception 'request_public_customer_quote_v1 no trae lo de 20261230120000';
  end if;
  v_def := left(v_def, v_from - 1) || substr(v_def, v_to);
  v_def := replace(v_def, E'  v_same uuid;\n  v_said boolean;\n', '');
  execute v_def;
  if (select md5(prosrc) from pg_proc where oid = 'public.request_public_customer_quote_v1(uuid,jsonb)'::regprocedure)
     <> '89c55c57f71868c5be69c50936e7eb12' then
    raise exception 'La función no volvió a la de antes';
  end if;
end;
$undo$;
drop function public.customer_quote_waiting_same_internal(uuid, uuid, jsonb);
commit;
