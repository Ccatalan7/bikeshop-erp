-- Los puntos de «Hoy», corregidos con la crítica de lo que ya estaba construido (GPT, 2026-12-29) y medidos con los
-- días reales del 16 al 28 de diciembre antes de tocarlos:
--
-- 1. Una respuesta prometida, o de quien tiene su bici aquí, no pierde fuerza a los tres días. Las demás sí.
-- 2. La plata sólo desempata: de 12 puntos a 4. Las cinco primeras aciertan lo mismo (34,8 % contra 34,5 %).
-- 3. Un IVA atrasado no pesa menos que el que vence hoy.
-- 4. Que alguien la haya dejado no la hace urgente: de 20 puntos a 8. El responsable de siempre de una tarea no es alguien
--    a quien se la dejaron hoy. Lo que quedó de un turno anterior sin hacer suma lo mismo.
-- 5. A quien manda y no trabaja en el local, lo que se hace con las manos le pesa la mitad.
--
-- Reservar un lugar para la pregunta que más espera se midió y no se hizo: ninguna de las que quedaban abajo subía. Eran
-- preguntas vencidas («¿están abiertos hoy?» de otro día) o de hace cinco días.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Qué pesa».
-- Prueba: supabase/tests/the_weight_keeps_its_promises.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231008000_the_weight_keeps_its_promises.sql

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

select pg_temp.patch_function('public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($a$    -- Pasados tres días, contestar ya no es lo mismo.
    if v_hours > 72 then v_factor := 0.4; end if;$a$,
$b$    -- Pasados tres días, contestar ya no es lo mismo. Lo prometido, y lo de quien tiene su bici aquí, se debe igual.
    v_owed := v_level = 1 and ((p_data#>>'{chat,promised}')::boolean is true or p_data ? 'job');
    if v_hours > 72 and not v_owed then v_factor := 0.4; end if;$b$),
  jsonb_build_array($a$      when p_data#>>'{bill,kind}' = 'vat' then case when (p_data#>>'{bill,on}')::date between v_day and v_day + 1 then 45
                                                    when (p_data#>>'{bill,on}')::date < v_day then 30 else 18 end$a$,
$b$      when p_data#>>'{bill,kind}' = 'vat' then case when (p_data#>>'{bill,on}')::date <= v_day + 1 then 45 else 18 end$b$),
  jsonb_build_array($a$  -- Repartida: a quien la tiene le va primero.
  if p_data#>>'{assignee,user_id}' = p_ctx->>'actor' then
    v_why := v_why || jsonb_build_object('c', 'assigned', 'p', 20);
  end if;$a$,
$b$  -- Repartida: a quien la tiene le sube un poco; dejársela no la hace urgente. El responsable de siempre no cuenta.
  if p_data#>>'{assignee,user_id}' = p_ctx->>'actor' and p_data#>'{assignee,always}' is null then
    v_why := v_why || jsonb_build_object('c', 'assigned', 'p', 8);
  end if;
  -- Alguien la dejó para un turno que ya pasó, y no se alcanzó.
  if p_data ? 'left' then
    v_why := v_why || jsonb_build_object('c', 'left', 'p', 8, 'on', p_data#>>'{left,for_day}');
  end if;$b$),
  jsonb_build_array($a$'p', round(least(12, 5.7 * log(v_money / 1000)), 1), 'n', round(v_money));$a$,
$b$'p', round(least(4, 1.9 * log(v_money / 1000)), 1), 'n', round(v_money));$b$)));

select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  v_bench boolean;
$a$, $b$  v_bench boolean;
  v_far boolean;
$b$),
  jsonb_build_array($a$    into v_people, v_bench
    from here;
$a$,
$b$    into v_people, v_bench
    from here;
  -- Manda y no trabaja en el local: en el último mes otros marcaron su entrada y esa persona nunca.
  v_far := v_owner = p_actor
    and exists (select 1 from public.attendances shift where shift.tenant_id = p_tenant_id and shift.check_in between p_now - interval '30 days' and p_now)
    and not exists (select 1 from public.attendances shift
                      join public.user_profiles profile on profile.employee_id = shift.employee_id and profile.tenant_id = p_tenant_id
                     where shift.tenant_id = p_tenant_id and profile.user_id = p_actor and shift.check_in between p_now - interval '30 days' and p_now);
$b$),
  jsonb_build_array($a$                           when v_owner = p_actor then (weighed.w->>'score')::numeric * 0.8$a$,
$b$                           when v_owner = p_actor then (weighed.w->>'score')::numeric * case when v_far and weighed.is_bench then 0.5 else 0.8 end$b$)));

commit;
