-- Vuelta atrás de 20261217100000: vuelven a salir en la lista los grupos y los
-- documentos en cero. Nada se guarda ni se borra.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  v_name constant text := 'public.business_cut_internal(uuid,text,text,text,date,date,jsonb,text,integer,timestamptz)';
  v_def text := pg_get_functiondef(v_name::regprocedure);
begin
  v_def := replace(v_def, $a$(grouped.value <> 0 or grouped.before <> 0)$a$, $b$(grouped.many > 0 or grouped.before <> 0)$b$);
  v_def := replace(v_def, $a$ group by fact.kind, fact.id having v_counts or sum(fact.amount) <> 0$a$, $b$ group by fact.kind, fact.id$b$);
  execute v_def;
  if (select md5(p.prosrc) from pg_proc p where p.oid = v_name::regprocedure) is distinct from '872d2698132a24ad0807f84f84337d74' then
    raise exception 'business_cut_internal no quedó como antes';
  end if;
end;
$patch$;
commit;
