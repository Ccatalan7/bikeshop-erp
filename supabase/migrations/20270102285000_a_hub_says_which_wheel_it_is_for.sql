-- Una maza que dice «Trasera» se compara con la rueda de atrás aunque la línea del trabajo no diga el lado. Se comparaba con las dos, y si
-- de la de atrás no se sabía nada, con la de adelante sola: una de 135 «no coincidía» con los 100 de la otra rueda.
--
-- Cuando de un lado no se sabe, lo que se sabe del otro puede darle la razón a la pieza, no quitársela.
begin;
set local lock_timeout = '4s';

create function pg_temp.patch_function(p_function regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare v_source text := pg_get_functiondef(p_function);
begin
  if (length(v_source) - length(replace(v_source, p_old, ''))) / length(p_old) <> 1 then raise exception '% no es la esperada: %', p_function, left(p_old, 60); end if;
  execute replace(v_source, p_old, p_new);
end $$;

select pg_temp.patch_function('public.fit_both_internal(jsonb,jsonb)'::regprocedure,
  $old$  if a = b then return p_front; end if;
$old$, $new$  if a = b then return p_front; end if;
  if a is null or b is null then
    return jsonb_build_array((coalesce(a, b) - 'options') || jsonb_build_object('partial', true));
  end if;
$new$);

select pg_temp.patch_function('public.fit_by_union_internal(jsonb)'::regprocedure,
  $old$    ask := '¿Es para adelante o para atrás?';
    best := 0;
  end if;
  for u in select$old$, $new$    ask := '¿Es para adelante o para atrás?';
    best := 0;
  end if;
  -- Sin lado pedido, la pieza que dice para qué rueda es lo dice por los dos.
  side := coalesce(side, case when position_fact->>'v' in ('Delantera','Delantero') then 'front' when position_fact->>'v' in ('Trasera','Trasero') then 'rear' end);
  for u in select$new$);

select pg_temp.patch_function('public.fit_by_union_internal(jsonb)'::regprocedure,
  $old$      if said = 'no' and u->>'weight' is distinct from 'stops' then sure := least(sure,2); end if;
    end if;$old$, $new$      if said = 'no' and u->>'weight' is distinct from 'stops' then sure := least(sure,2); end if;
      if said = 'no' and known->>'partial' = 'true' then said := 'missing'; who := 'bike'; sure := null; end if;
    end if;$new$);

-- Una herradura de ruta toma el patín con perno y el de espárrago con tuerca: no hay uno normal que excluya al otro.
update public.bike_norms set is_active = false where id = 'patin-herradura';

commit;
