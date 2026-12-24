-- Disco y núcleo, como se dice en el taller (2026-12-23).
--
-- En lo que piden los clientes «disco» sale 20 veces y «rotor» ninguna; «núcleo» 3 y «driver» ninguna. Las frases
-- de la ficha de la bici las arma la base, y la app repite las mismas (lib/modules/bikeshop/services/
-- part_bike_fact_change.dart). Las claves (`freehubType`, `rotor_*`) no cambian. «Driver BMX» sí se dice.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

update public.bike_fact_spec_links
   set component_label = replace(replace(component_label, 'rotor', 'disco'), 'driver', 'núcleo')
 where component_label ~ '\m(rotor|driver)\M';

do $words$
declare
  function_name text;
  before_text text;
  after_text text;
  source text;
begin
  for function_name, before_text, after_text in values
    ('public.bike_fact_pending_text(text)', 'el driver lo dice', 'el núcleo lo dice'),
    ('public.bike_fact_requirement_advice(text)', 'corrige el driver en ', 'corrígelo en '),
    ('public.bike_fact_requirement_advice(text)', 'Un rotor Center Lock', 'Un disco Center Lock'),
    ('public.bike_fact_requirement_advice(text)', 'no se puede rayar', 'no se puede enrayar'),
    ('public.bike_fact_requirement_advice(text)', 'Una llanta se raya', 'Una llanta se enraya'),
    ('public.bike_fact_requirement_text(text,text)', 'el driver trasero es', 'el núcleo trasero es'),
    ('public.bike_fact_requirement_text(text,text)', 'el anclaje del rotor ', 'el anclaje del disco '),
    ('public.installed_bike_fact_label(text,jsonb)', ' en el driver trasero', ' en el núcleo trasero'),
    ('public.installed_bike_fact_label(text,jsonb)', ' en el anclaje del rotor ', ' en el anclaje del disco '),
    ('public.assistant_diagnosis_field_registry_internal_v1()', '''Espesor rotor ', '''Espesor del disco '),
    ('public.assistant_diagnosis_field_registry_internal_v1()', '''Alineación rotor ', '''Centrado del disco '),
    ('public.assistant_diagnosis_field_registry_internal_v1()', '''Contaminación rotor ', '''Contaminación del disco ')
  loop
    source := pg_get_functiondef(function_name::regprocedure);
    if position(after_text in source) > 0 and position(before_text in source) = 0 then continue; end if;
    if position(before_text in source) = 0 then raise exception 'Revisar %: %', function_name, before_text; end if;
    execute replace(source, before_text, after_text);
  end loop;
end
$words$;

commit;
