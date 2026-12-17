-- Lo que no tuvo nada no sale en la lista (2026-12-16).
--
-- Al abrir la mercadería de un mes salían también los servicios, todos en $0:
-- la fila «19 más» sumaba casi sólo ceros. Un grupo entraba por tener ventas,
-- aunque lo que se está midiendo fuera nada. Ahora entra si tiene valor ahora o
-- lo tenía antes, y de los documentos, los que suman algo. Contar ventas o
-- trabajos sigue igual: ahí cada uno vale.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217100000_an_empty_group_is_not_in_the_cut.sql.

begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_name constant text := 'public.business_cut_internal(uuid,text,text,text,date,date,jsonb,text,integer,timestamptz)';
  v_def text := pg_get_functiondef(v_name::regprocedure);
  v_step record;
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = v_name::regprocedure) is distinct from '872d2698132a24ad0807f84f84337d74' then
    raise exception 'business_cut_internal no es la que se revisó';
  end if;
  for v_step in
    select * from (values
      (1, $a$from grouped where not v_ordered and (grouped.many > 0 or grouped.before <> 0)$a$,
          $b$from grouped where not v_ordered and (grouped.value <> 0 or grouped.before <> 0)$b$),
      (2, $a$from fact where v_by = 'record' and fact.is_now group by fact.kind, fact.id$a$,
          $b$from fact where v_by = 'record' and fact.is_now group by fact.kind, fact.id having v_counts or sum(fact.amount) <> 0$b$)
    ) step(n, before_text, after_text) order by n
  loop
    if length(v_def) - length(replace(v_def, v_step.before_text, '')) <> length(v_step.before_text) then
      raise exception 'business_cut_internal no tiene una sola vez el tramo %', v_step.n;
    end if;
    v_def := replace(v_def, v_step.before_text, v_step.after_text);
  end loop;
  execute v_def;
end;
$patch$;

commit;
