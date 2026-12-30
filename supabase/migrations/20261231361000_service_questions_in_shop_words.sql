-- Lo que pregunta «Configurar» al agregar un servicio, con las palabras del taller.
--
-- «Familia pedalier / BB», «Diametro shell / bore», «Driver / freehub» o «¿Revisar derailleur?» son de catálogo traducido, y lo
-- contestado quedaba escrito con esa misma pregunta en la línea del trabajo, en el presupuesto y en la factura del cliente
-- (36 de 409 facturas de septiembre a diciembre de 2026). El texto de la línea lo arma ahora la app como un dato
-- (`lib/modules/bikeshop/config/service_answer_copy.dart`); esto corrige lo que se lee al preguntar.
--
-- Cambian sólo textos: ni una clave, ni un valor, ni qué se pregunta. Los perfiles son de todos los talleres (`tenant_id` nulo).
begin;

set local lock_timeout = '3s';

update public.service_profile_questions question
   set label = words.label
  from (values
    ('bottom_bracket_family', null, 'Tipo de motor'),
    ('bb_shell_width_mm', null, 'Ancho de la caja de motor'),
    ('bb_shell_diameter_mm', null, 'Diámetro de la caja de motor'),
    ('spindle_interface', null, 'Eje del motor'),
    ('replace_unit', null, '¿Cambiar el motor o los rodamientos?'),
    ('rotor_size', null, 'Tamaño del disco'),
    ('damage_level', null, 'Daño del disco'),
    ('rotor_condition', null, 'Estado del disco'),
    ('replace_seals', null, '¿Cambiar los sellos?'),
    ('include_pads', null, '¿Cambiar las pastillas?'),
    ('replace_pads', null, '¿Cambiar las pastillas?'),
    ('pad_contaminated', null, '¿Pastillas contaminadas con líquido?'),
    ('contamination_level', null, 'Suciedad de los pistones'),
    ('fluid_check', null, '¿Revisar el nivel del líquido?'),
    ('fluid_type', null, 'Líquido de freno'),
    ('replace_parts', null, '¿Cambiar piezas?'),
    ('piston_stuck', null, '¿Pistón pegado?'),
    ('seal_leak', null, '¿Pierde líquido?'),
    ('include_housing', null, '¿Cambiar también la funda?'),
    ('bearing_replacement_needed', null, '¿Cambiar los rodamientos?'),
    ('crown_race_condition', null, 'Estado de la pista de la horquilla'),
    ('rear_cog_count', null, 'Piñones traseros'),
    ('freehub_type', null, 'Núcleo'),
    ('cable_condition', null, 'Estado de piolas y fundas'),
    ('derailleur_check', null, '¿Revisar los desviadores?'),
    ('rim_tape_condition', null, 'Estado del cubre llanta'),
    ('rim_damage', null, 'Daño de la llanta'),
    ('rim_selected', null, 'Llanta'),
    ('hub_selected', null, 'Maza'),
    ('tire_tubeless_ready', null, '¿El neumático es tubeless?'),
    ('sealant_volume_ml', null, 'Líquido sellante'),
    ('freehub_service_needed', null, '¿Revisar el núcleo?'),
    ('brake_type', 'wheels', 'Tipo de freno')
  ) words(key, family, label), public.service_profiles profile
 where profile.id = question.service_profile_id
   and question.tenant_id is null
   and question.key = words.key
   and (words.family is null or words.family = profile.service_family)
   and question.label is distinct from words.label;

-- Las opciones: el mismo valor, con otro nombre.
with words(was, now) as (values
    ('One-piece', 'Americano, de una pieza'),
    ('One-piece / americano', 'Americano, de una pieza'),
    ('Leve - centrado posible', 'Leve, se puede centrar'),
    ('Severo - puede requerir reemplazo', 'Severo, puede que haya que cambiarlo'),
    ('Grave - puede requerir reemplazo', 'Grave, puede que haya que cambiarla'),
    ('Desgastadas - reemplazar', 'Gastadas - cambiar'),
    ('Crítico - cambio urgente', 'Muy gastadas - cambio urgente'),
    ('Combado / deformado', 'Doblado'),
    ('Desviado / roza', 'Doblado, roza'),
    ('Requiere reemplazo', 'Cambiar'),
    ('Reemplazar', 'Cambiar'),
    ('Falta / incorrecta', 'Falta o no corresponde'),
    ('Presta', 'Francesa (Presta)'),
    ('Schrader', 'Auto (Schrader)'),
    ('Maneta esponjosa', 'Manilla esponjosa'),
    ('Llanta (rim)', 'De llanta'),
    ('Caliper corto / short reach', 'De llanta, de ruta (corto)'),
    ('Caliper largo / long reach', 'De llanta, de ruta (largo)'),
    ('Roller brake', 'Roller'),
    ('Alta friccion / recorrido duro', 'Alta fricción / recorrido duro'),
    ('Corrosion visible', 'Corrosión visible'),
    ('Funda danada / colapsada', 'Funda dañada / colapsada'),
    ('Danio severo / recambio necesario', 'Daño severo / hay que cambiarlas'),
    ('OK (< 0.5%)', 'OK (menos de 0,5 %)'),
    ('Desgastada (0.5-0.75%) - reemplazar pronto', 'Gastada (0,5 a 0,75 %) - cambiar pronto'),
    ('Muy desgastada (> 0.75%) - cambiar ahora', 'Muy gastada (más de 0,75 %) - cambiar ahora'),
    ('Quick release', 'Cierre rápido (QR)'),
    ('Thru axle 12 mm', 'Eje pasante 12 mm'),
    ('Thru axle 15 mm', 'Eje pasante 15 mm'),
    ('BMX / bolt-on', 'BMX, con pernos'),
    ('Rodamiento sellado / cartridge', 'Rodamiento sellado'),
    ('Copa y cono', 'Bolas sueltas')
), renamed as (
  select question.id,
         jsonb_agg(case when words.now is not null then jsonb_set(option.item, '{label}', to_jsonb(words.now))
                        when option.item->>'label' ~ '\mpinon(es)?\M'
                          then jsonb_set(option.item, '{label}', to_jsonb(replace(replace(option.item->>'label', 'pinones', 'piñones'), 'pinon', 'piñón')))
                        else option.item end order by option.place) as options
    from public.service_profile_questions question
   cross join lateral jsonb_array_elements(question.options_json) with ordinality option(item, place)
    left join words on words.was = option.item->>'label'
   where question.tenant_id is null and jsonb_typeof(question.options_json) = 'array'
   group by question.id
)
update public.service_profile_questions question
   set options_json = renamed.options
  from renamed
 where renamed.id = question.id and question.options_json is distinct from renamed.options;

update public.service_profiles profile
   set name = words.name, description = words.description
  from (values
    ('bottom_bracket_adjustment', 'Ajuste de Motor', 'Ajuste de juego, carga y suavidad del motor'),
    ('bottom_bracket_service', 'Mantención de Motor', 'Limpieza, engrase y mantención del motor'),
    ('rotor_truing', 'Centrado de Disco', 'Centrado y ajuste del disco de freno'),
    ('brake_cable_replace_adjust', 'Cambio de Piolas y Fundas + Regulación', 'Cambio de piola y funda de freno, con su regulación'),
    ('hydraulic_brake_bleed', 'Sangrado de Freno Hidráulico', 'Purga y relleno del freno hidráulico'),
    ('caliper_service', 'Servicio de Cáliper', 'Desmontaje, limpieza y ajuste del cáliper'),
    ('headset_service', 'Mantención de Dirección', 'Limpieza, engrase y ajuste de la dirección'),
    ('derailleur_adjustment', 'Ajuste de Cambios', 'Ajuste de los desviadores delantero y trasero'),
    ('tube_replacement', 'Cambio de Cámara', 'Cambio de cámara'),
    ('wheel_truing', 'Centrado de Rueda', 'Centrado de la rueda y tensión de los rayos'),
    ('wheel_build_and_true', 'Enrayado y Centrado', 'Armado, enrayado y centrado completo de la rueda')
  ) words(key, name, description)
 where profile.tenant_id is null and profile.key = words.key
   and (profile.name, profile.description) is distinct from (words.name, words.description);

commit;
