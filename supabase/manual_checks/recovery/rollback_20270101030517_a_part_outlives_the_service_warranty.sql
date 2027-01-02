-- Vuelta atrás de 20270101030517: la vista deja la columna en nulo (la app instalada la pide) y la ficha del chat vuelve a decir «vencida».
-- No toca datos.
begin;

set local lock_timeout = '3s';

do $$
declare
  v_body text := rtrim(pg_get_viewdef('public.mechanic_job_service_warranty_view'::regclass, true), E'; \n');
  v_old constant text := 'parts.open_until AS parts_warranty_open_until';
begin
  if (length(v_body) - length(replace(v_body, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'mechanic_job_service_warranty_view no es la esperada';
  end if;
  execute 'create or replace view public.mechanic_job_service_warranty_view with (security_invoker = true) as '
    || replace(v_body, v_old, 'NULL::timestamp with time zone AS parts_warranty_open_until');
end;
$$;

do $$
declare
  v_source text := pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure);
  v_old constant text := $a$then case when warranty.parts_warranty_open_until is null then 'vencida'
                   else 'vencida por el trabajo, vigente por los repuestos que puso el taller' end$a$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'chat_review_job_card_internal no es la esperada';
  end if;
  execute replace(v_source, v_old, $b$then 'vencida'$b$);
end;
$$;

commit;
