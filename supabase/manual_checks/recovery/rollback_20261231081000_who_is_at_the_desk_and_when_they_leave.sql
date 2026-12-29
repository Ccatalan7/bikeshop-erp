-- Vuelta atrás de 20261231081000: `team` deja de decir quién está frente al computador y a qué hora suele irse.
begin;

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

select pg_temp.patch_function('public.agent_today_team_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$
           case when marks.inside_since is not null then leaves.at end as leaves_at,$b$, ''),
  jsonb_build_array($b$ 'leaves', free.leaves_at,$b$, ''),
  jsonb_build_array($b$  select jsonb_build_object('day', (select clock.today from clock),
           -- Sin nadie en `employee_id`: hay varias personas y ninguna es la de la cuenta. No se adivina.
           'person', (select jsonb_strip_nulls(jsonb_build_object('employee_id', at_desk.who#>'{person,employee_id}', 'sure', at_desk.who->'sure', 'away', at_desk.who->'away'))
                        from (select public.shop_person_at_internal(p_tenant_id, p_actor, p_now, false) as who) at_desk),
           'people',$b$, $a$  select jsonb_build_object('day', (select clock.today from clock), 'people',$a$)));

commit;
