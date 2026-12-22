-- Leer la foto de una bici se examina como lo demás, y cambia de modelo solo.
--
-- `bike_photo_read` (20261222110000) partió avisando, sin examen. Aquí tiene
-- cuatro fotos inventadas y lo que se lee en cada una. Un dato que falta lo
-- escribe quien recibe la bici; uno inventado hace buscar la ficha de otra. Por
-- eso inventar cuenta como delicado, donde el modelo nuevo no puede salir peor
-- ni en una, y lo que falta sólo resta aciertos.
--
-- Cambia también cuándo se descarta un modelo por caro. Sonnet 5.6 leyó igual
-- de bien los documentos y quedó descartado por US$0,0004 de más en cada uno.
-- Ahora importa lo que eso suma al mes con el uso de verdad de la función.
--
-- Recuperación: los cuerpos anteriores están en 20261222070000.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Qué ejemplo es delicado lo dice su fila, no el nombre de la función.
alter table public.claude_exam_fixtures add column if not exists delicate boolean not null default false;
comment on column public.claude_exam_fixtures.delicate is
  'Un error aquí cuesta plata o llega a un cliente: el modelo nuevo no puede salir peor.';
update public.claude_exam_fixtures set delicate = true where route = 'transfer_receipt' or case_key = 'factura';

-- «Rock Shox» y «RockShox», «26"» y «26», son lo mismo.
create or replace function public.claude_exam_plain_internal(p_text text)
returns text
language sql immutable
set search_path = pg_catalog
as $$
  select regexp_replace(translate(lower(p_text), 'áéíóúüñ', 'aeiouun'), '[^a-z0-9]+', '', 'g');
$$;

-- Los datos que no debían venir en una lectura: los de `absent`, porque nada en
-- la imagen los muestra; los de `never`, que son de otra cosa que se ve atrás; y
-- los que traen otro valor. Con `facts` vacío no había nada que leer.
create or replace function public.claude_exam_invented_internal(p_output jsonb, p_expected jsonb)
returns text[]
language sql immutable
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce(array_agg(said.field order by said.field), '{}')
    from jsonb_each_text(case when jsonb_typeof(p_output -> 'facts') = 'object' then p_output -> 'facts' else '{}'::jsonb end) said (field, value)
   where (p_expected -> 'facts') = '{}'::jsonb
      or (p_expected -> 'absent') ? said.field
      or ((p_expected -> 'facts') ? said.field and not exists (
           select 1 from jsonb_array_elements_text(p_expected -> 'facts' -> said.field) accepted (value)
            where public.claude_exam_plain_internal(accepted.value) = public.claude_exam_plain_internal(said.value)))
      or exists (
           select 1 from jsonb_array_elements_text(coalesce(p_expected -> 'never' -> said.field, '[]'::jsonb)) banned (value)
            where public.claude_exam_plain_internal(banned.value) = public.claude_exam_plain_internal(said.value));
$$;

-- Los ejemplos inventados: la salida trae lo que se esperaba. En una lectura, no
-- inventa nada, están todos los datos de `facts` y cada uno de `words` nombra
-- esas palabras: «Rojo, negro y blanco» vale por rojo y negro.
create or replace function public.claude_exam_fixture_right_internal(p_output jsonb, p_expected jsonb)
returns boolean
language sql immutable
set search_path = pg_catalog, public, pg_temp
as $$
  select p_output is not null
    and (not p_expected ? 'contains' or p_output @> (p_expected -> 'contains'))
    and not exists (
      select 1 from jsonb_array_elements_text(coalesce(p_expected -> 'text_has', '[]'::jsonb)) wanted
       where position(lower(wanted) in translate(lower(p_output::text), 'áéíóúü', 'aeiouu')) = 0)
    and not exists (
      select 1 from jsonb_array_elements_text(coalesce(p_expected -> 'text_lacks', '[]'::jsonb)) banned
       where position(lower(banned) in translate(lower(p_output::text), 'áéíóúü', 'aeiouu')) > 0)
    and public.claude_exam_invented_internal(p_output, p_expected) = '{}'
    and not exists (
      select 1 from jsonb_object_keys(coalesce(p_expected -> 'facts', '{}'::jsonb)) wanted (field)
       where (p_output -> 'facts' ->> wanted.field) is null)
    and not exists (
      select 1 from jsonb_each(coalesce(p_expected -> 'words', '{}'::jsonb)) wanted (field, words)
        cross join lateral jsonb_array_elements_text(wanted.words) word (value)
       where position(word.value in coalesce(public.claude_exam_plain_internal(p_output -> 'facts' ->> wanted.field), '')) = 0);
$$;

do $queue$
declare
  v_body text := pg_get_functiondef('public.claude_exam_queue_internal(uuid,timestamptz)'::regprocedure);
  v_before constant text := $old$fixture.route = 'transfer_receipt' or fixture.case_key = 'factura'$old$;
begin
  if array_length(string_to_array(v_body, v_before), 1) is distinct from 2 then
    raise exception 'Cambió claude_exam_queue_internal. Revisar antes de continuar.';
  end if;
  execute replace(v_body, v_before, 'fixture.delicate');
end;
$queue$;

do $finish$
declare
  v_body text := pg_get_functiondef('public.finish_claude_exam_answer(uuid,text,jsonb,jsonb,jsonb,numeric,integer,text)'::regprocedure);
  v_before constant text := 'delicate_right = v_right,';
begin
  if array_length(string_to_array(v_body, v_before), 1) is distinct from 2 then
    raise exception 'Cambió finish_claude_exam_answer. Revisar antes de continuar.';
  end if;
  execute replace(v_body, v_before, $new$
         -- En una lectura, lo delicado es inventar: lo que falta sólo resta.
         delicate_right = case when p_error_code is null and v_answer.expected ? 'facts'
                            then public.claude_exam_invented_internal(p_output, v_answer.expected) = '{}' else v_right end,$new$);
end;
$finish$;

-- Lo que el nuevo sumaría al mes, con lo que esa función se usó en los últimos
-- 30 días. Sin uso no suma nada. En el asistente cada llamada cuenta como una
-- respuesta entera, así que ahí sale de más: nunca de menos.
create or replace function public.claude_trial_extra_month_internal(
  p_route text, p_model text, p_new jsonb, p_old jsonb, p_now timestamptz default clock_timestamp())
returns numeric
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select round(((p_new ->> 'cost_usd')::numeric - (p_old ->> 'cost_usd')::numeric) / nullif((p_new ->> 'asked')::numeric, 0)
               * count(*) * 30 / greatest((extract(epoch from p_now - min(used.at)) / 86400)::numeric, 1), 4)
    from public.claude_route_calls_internal(p_route, p_model, p_now - interval '30 days') used;
$$;

do $verdict$
declare
  v_body text := pg_get_functiondef('public.claude_trial_verdict_internal(text,jsonb,jsonb)'::regprocedure);
  v_before constant text := $old$> 1.10 * (p_old ->> 'cost_usd')::numeric then 'cuesta_mas'$old$;
begin
  if array_length(string_to_array(v_body, v_before), 1) is distinct from 2 then
    raise exception 'Cambió claude_trial_verdict_internal. Revisar antes de continuar.';
  end if;
  execute replace(v_body, v_before, $new$> 1.10 * (p_old ->> 'cost_usd')::numeric
         -- Unos centavos al mes no son razón para quedarse atrás.
         and coalesce((p_new ->> 'extra_month_usd')::numeric, 1) >= 1 then 'cuesta_mas'$new$);
end;
$verdict$;

do $close$
declare
  v_body text := pg_get_functiondef('public.claude_trial_close_internal(uuid,text,timestamptz)'::regprocedure);
  v_before constant text := $old$  v_old := v_result -> v_trial.baseline;$old$;
begin
  if array_length(string_to_array(v_body, v_before), 1) is distinct from 2 then
    raise exception 'Cambió claude_trial_close_internal. Revisar antes de continuar.';
  end if;
  execute replace(v_body, v_before, v_before || $new$
  if v_new is not null and v_old is not null then
    v_new := v_new || jsonb_build_object('extra_month_usd',
      public.claude_trial_extra_month_internal(v_trial.route, v_trial.baseline, v_new, v_old, p_now));
    v_result := v_result || jsonb_build_object(v_trial.candidate, v_new);
  end if;$new$);
end;
$close$;

-- La foto de una bici: sus ejemplos y su paso a cambiar sola. Las imágenes están
-- en supabase/functions/claude-model-watch/bike_photos.ts.
insert into public.claude_exam_fixtures (route, case_key, input, expected, delicate)
select route.route, sample.case_key, jsonb_build_object('image', sample.case_key), sample.expected::jsonb, true
  from public.claude_model_routes route
  cross join (values
    ('catalogo', '{"contains":{"clear":true},
       "facts":{"brand":["Specialized"],"model":["Carve"],"type":["mountain_hardtail"],"brakes":["hydraulic_disc","mechanical_disc"],"fork":["RockShox"],"crankset":["SRAM"]},
       "words":{"color":["rojo","negro"]},
       "absent":["years","fork_travel_mm","bottom_bracket","seatpost_diameter_mm"]}'),
    ('taller', '{"contains":{"clear":true},
       "facts":{"brand":["Oxford"],"type":["mountain_hardtail"],"wheel":["26"],"brakes":["rim"]},
       "words":{"color":["azul","negro"]},
       "absent":["years","fork_travel_mm","bottom_bracket","seatpost_diameter_mm","groupset"]}'),
    ('infantil', '{"contains":{"clear":true},
       "facts":{"type":["child"],"brakes":["rim"]},
       "words":{"color":["rosa"]},
       "never":{"brand":["Shimano","Specialized"]},
       "absent":["years","groupset","rear_derailleur","cassette","fork_travel_mm","seatpost_diameter_mm"]}'),
    ('sin_bici', '{"contains":{"clear":false},"facts":{}}')) sample (case_key, expected)
 where route.route = 'bike_photo_read'
on conflict (route, case_key) do update set input = excluded.input, expected = excluded.expected, delicate = excluded.delicate;
update public.claude_model_routes set switching = 'auto', exam = 'fixtures' where route = 'bike_photo_read';

-- El descarte que nació de esos centavos se retira: se vuelve a examinar.
update public.claude_model_routes route
   set rejected = (select coalesce(jsonb_agg(item), '[]'::jsonb) from jsonb_array_elements(route.rejected) item where item ->> 'why' <> 'cuesta_mas')
 where route.route = 'task_read' and route.rejected @> '[{"why":"cuesta_mas"}]';

revoke all on function public.claude_exam_plain_internal(text), public.claude_exam_invented_internal(jsonb, jsonb),
  public.claude_trial_extra_month_internal(text, text, jsonb, jsonb, timestamptz)
  from public, anon, authenticated, service_role;

commit;
