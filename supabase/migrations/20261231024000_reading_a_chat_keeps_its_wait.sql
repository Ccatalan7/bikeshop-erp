-- Que Claude lea un chat no le quita a la fila lo que alguien lleva esperando.
--
-- El 2026-12-29 un cliente preguntó por su bici a las 17:58. En «Hoy» iba segundo; a las 18:10 Claude leyó el chat, propuso otra cosa del
-- mismo trabajo, y la pregunta bajó al sexto lugar mientras seguía sin respuesta. `agent_today_points_internal` miraba primero si había una
-- lectura (`said`), le ponía un peso fijo de 38 y se saltaba la espera.
--
-- Ahora la fila pesa por lo que es, y la lectura vale sólo si pesa más. Siguen pesando por la lectura las filas que son lo que Claude leyó
-- («ya está lista» en el chat y falta en la tabla), y un «está caro» que el taller ya contestó.
--
-- No cambia qué filas salen ni qué dicen; sólo el orden, con `agent_today_weight_mode`.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Qué pesa». Prueba: supabase/tests/reading_a_chat_keeps_its_wait.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231024000_reading_a_chat_keeps_its_wait.sql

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
  jsonb_build_array($a$  v_said text := p_data#>>'{said,step}';
$a$,
$b$  v_said text := p_data#>>'{said,step}';
  v_read numeric := case when p_data#>>'{said,step}' = 'adjust_quote' then 42 when p_data#>>'{said,step}' is not null then 38 end;
$b$),
  jsonb_build_array($a$  if v_said = 'adjust_quote' then
    v_why := v_why || jsonb_build_object('c', 'hesitates', 'p', 42, 'at', p_data#>>'{said,at}');
    v_money := v_total;
  elsif v_said is not null then
    v_why := v_why || jsonb_build_object('c', 'said', 'p', 38, 'at', p_data#>>'{said,at}');
    v_money := coalesce((p_data#>>'{job,balance}')::numeric, 0);
  elsif p_kind in ('job_reply', 'chat_reply') then
    v_at := (p_data#>>'{chat,at}')::timestamptz;
    v_level := public.agent_today_asks_internal(p_data#>>'{chat,text}');
$a$,
$b$  if v_said is not null and p_kind <> 'job_reply' and p_key = 'ask:' || (p_data#>>'{said,ask_id}') then
    -- La fila es lo que Claude leyó: el taller ya lo dijo en el chat y falta en la tabla.
    v_why := v_why || jsonb_build_object('c', 'said', 'p', v_read, 'at', p_data#>>'{said,at}');
    v_money := coalesce((p_data#>>'{job,balance}')::numeric, 0);
    v_read := null;
  elsif p_kind in ('job_reply', 'chat_reply') then
    v_at := (p_data#>>'{chat,at}')::timestamptz;
    -- Si lo último lo escribió el taller, nadie espera.
    v_level := case when p_data#>>'{chat,from_customer}' = 'false' then 0 else public.agent_today_asks_internal(p_data#>>'{chat,text}') end;
$b$),
  jsonb_build_array($a$  -- Un compromiso con hora: lo que falta de trabajo se descuenta del tiempo que queda. Con la bici lista no hay
  -- nada que apurar.
$a$,
$b$  -- Claude leyó el chat de una fila que es por otra cosa. Manda lo que más pese: leerlo no le quita a nadie lo que lleva esperando
  -- (20261231024000).
  if v_read is not null and v_read > v_factor * coalesce((select sum((r.value->>'p')::numeric) from jsonb_array_elements(v_why) r), 0) then
    v_why := jsonb_build_array(jsonb_build_object('c', case when v_said = 'adjust_quote' then 'hesitates' else 'said' end, 'p', v_read, 'at', p_data#>>'{said,at}'));
    v_money := case when v_said = 'adjust_quote' then v_total else coalesce((p_data#>>'{job,balance}')::numeric, 0) end;
    v_owed := true;
    v_unsure := false;
    v_factor := 1;
  end if;

  -- Un compromiso con hora: lo que falta de trabajo se descuenta del tiempo que queda. Con la bici lista no hay
  -- nada que apurar.
$b$)));

commit;
