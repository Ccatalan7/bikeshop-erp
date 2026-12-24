-- Las palabras del taller, en Chile (dueño, 2026-12-23: «tiene que utilizar lenguaje que se ocupa en Chile»).
--
-- Quedaban a la vista en el diagnóstico que lee el asistente, en el aviso del tee que no calza, en lo que pidió
-- el cliente, en lo que falta en la bodega y en la lista de temas de un trabajo. Lo que reconoce las palabras de
-- un cliente («pedalier», «zapata», «sillín») no se toca: tiene que seguir entendiéndolas.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

do $patch$
declare
  source text;
  function_name text;
  before_text text;
  after_text text;
begin
  for function_name, before_text, after_text in values
    ('public.assistant_diagnosis_field_registry_internal_v1()', '''Estado rodamientos pedalier''', '''Estado rodamientos del motor'''),
    ('public.assistant_diagnosis_field_registry_internal_v1()', '''Estado general pedalier''', '''Estado general del motor'''),
    ('public.assistant_diagnosis_field_registry_internal_v1()', '''Notas pedalier''', '''Notas del motor'''),
    ('public.assistant_diagnosis_field_registry_internal_v1()', '''Ruidos o juego pedalier''', '''Ruidos o juego del motor'''),
    ('public.bike_fact_requirement_advice(text)', '''Una potencia aprieta el manubrio', '''Un tee aprieta el manubrio'),
    ('public.bike_fact_requirement_advice(text)', 'un manubrio más delgado en una potencia ''', 'un manubrio más delgado en un tee '''),
    ('public.job_request_asks_internal(text)', '''saddle'', ''cockpit'', ''Sillín''', '''saddle'', ''cockpit'', ''Asiento'''),
    ('public.stock_need_internal(text,text,jsonb)', 'label := ''Sillín''', 'label := ''Asiento'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Aro (Rim)''', '''Llanta'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Cubierta / Neumático''', '''Neumático'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Cámara de neumático''', '''Cámara'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Desviador trasero''', '''Cambio trasero'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Maneta de cambio''', '''Manilla de cambio'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Pedalier / Bottom Bracket''', '''Motor'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Disco / Rotor de freno''', '''Disco de freno'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Maneta de freno''', '''Manilla de freno'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Cable de freno''', '''Piola de freno'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Manillar / Guidón''', '''Manubrio'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Potencia (stem)''', '''Tee'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Tija de sillín''', '''Poste de asiento'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Sillín''', '''Asiento'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Cuadro / Frame''', '''Cuadro'''),
    ('public.seed_job_subjects_for_tenant(uuid)', '''Componente / Pieza suelta''', '''Pieza suelta''')
  loop
    source := pg_get_functiondef(function_name::regprocedure);
    if position(before_text in source) = 0 and position(after_text in source) > 0 then continue; end if;
    if cardinality(string_to_array(source, before_text)) <> 2 then
      raise exception 'Revisar %: %', function_name, before_text;
    end if;
    execute replace(source, before_text, after_text);
  end loop;
end
$patch$;

update public.job_subjects s set name = w.now_name, updated_at = now()
  from (values ('Aro (Rim)', 'Llanta'), ('Cubierta / Neumático', 'Neumático'), ('Cámara de neumático', 'Cámara'),
    ('Desviador trasero', 'Cambio trasero'), ('Maneta de cambio', 'Manilla de cambio'), ('Pedalier / Bottom Bracket', 'Motor'),
    ('Disco / Rotor de freno', 'Disco de freno'), ('Maneta de freno', 'Manilla de freno'), ('Cable de freno', 'Piola de freno'),
    ('Manillar / Guidón', 'Manubrio'), ('Potencia (stem)', 'Tee'), ('Tija de sillín', 'Poste de asiento'), ('Sillín', 'Asiento'),
    ('Cuadro / Frame', 'Cuadro'), ('Componente / Pieza suelta', 'Pieza suelta')) w(old_name, now_name)
 where s.name = w.old_name
   and not exists (select from public.job_subjects other where other.tenant_id = s.tenant_id and other.name = w.now_name);

commit;
