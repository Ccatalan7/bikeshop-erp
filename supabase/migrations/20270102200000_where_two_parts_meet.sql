-- Dónde se toca cada pieza con la bici, y qué tiene que coincidir ahí.
--
-- Una tabla de uniones en vez de una función por repuesto: 82 uniones de 33 tipos de pieza, cada una con qué dato
-- de la ficha del producto se compara con qué dato de la bici, cuánto pesa si no coincide, qué lo resuelve y qué
-- pregunta falta hacer. El cálculo es el mismo para todas; cámaras y cadenas conservan el suyo.
-- No enciende ninguna familia: company_settings.fit_families sigue como estaba.
begin;
set local lock_timeout = '4s';
set local statement_timeout = '5min';

-- Catálogo común, como bike_fact_spec_links. Ninguna fila representa una empresa.
create table public.fit_unions (
  key text primary key,
  family text not null,
  field text not null,
  fact text not null,
  with_family text,
  with_field text,
  compares text not null check (compares in ('same','in_list','at_least','at_most')),
  slack numeric not null default 0 check (slack >= 0),
  weight text not null check (weight in ('stops','limits','warns')),
  reads jsonb not null default '{}' check (jsonb_typeof(reads) = 'object'),
  says text not null check (btrim(says) <> ''),
  solves text not null check (btrim(solves) <> ''),
  asks text not null check (btrim(asks) <> ''),
  sources jsonb not null check (jsonb_typeof(sources) = 'array' and jsonb_array_length(sources) > 0),
  place integer not null,
  confirm_detail jsonb not null default '[]' check (jsonb_typeof(confirm_detail) = 'array'),
  on_side text check (on_side in ('front','rear')),
  is_active boolean not null default true,
  check ((with_family is null) = (with_field is null))
);
alter table public.fit_unions enable row level security;
revoke all on public.fit_unions from public, anon, authenticated;
comment on column public.fit_unions.reads is
  'Etiqueta de producto → valor de la bici o lista de valores admitidos. {} sólo para la misma escala.';


-- En las ruedas, {side} representa una sola interfaz por lado.
-- El piñón a rosca y la maza de cassette tienen fijaciones excluyentes.
insert into public.fit_unions
  (key, family, field, fact, with_family, with_field, compares, slack, weight,
   reads, says, solves, asks, sources, place, is_active)
values
  ('bombin-valvula', 'pump', 'valve_heads_supported', 'valveType', 'tube', 'valve_standard', 'in_list', 0, 'limits',
   '{"Presta (francesa)":"presta","Schrader (americana / auto)":"schrader","Dunlop (inglesa)":"dunlop"}'::jsonb,
   'El cabezal del bombín debe recibir la válvula.', 'Revisa el cabezal, el adaptador y la presión.', '¿Me mandas una foto de la válvula sin tapa?',
   '["https://www.parktool.com/en-us/blog/repair-help/tire-wheel-and-inner-tube-fit-standards", "https://www.schwalbe.com/en/technology-faq/valve/"]'::jsonb, 1, true),
  ('repuesto-valvula', 'valve_small_part', 'valve_standard', 'valveType', 'tube', 'valve_standard', 'same', 0, 'warns',
   '{"Francesa (Presta)":"presta","Auto (Schrader / americana)":"schrader","Dunlop (inglesa)":"dunlop"}'::jsonb,
   'La entrada debe calzar con la válvula.', 'Revisa si el obús sale o qué salida tiene el adaptador.', '¿Me muestras la válvula sin tapa y la pieza que cambias?',
   '["https://www.parktool.com/en-us/blog/repair-help/tire-wheel-and-inner-tube-fit-standards", "https://www.schwalbe.com/en/technology-faq/valve/"]'::jsonb, 2, true),
  ('neumatico-llanta', 'tire', 'bead_seat_diameter_mm', '{side}WheelBsdMm', 'rim', 'bead_seat_diameter_mm', 'same', 0, 'stops',
   '{}'::jsonb,
   'El neumático y la llanta deben tener el mismo diámetro de asiento.', 'Busca el mismo diámetro. Revisa ancho, perfil y espacio libre.', '¿Me mandas una foto de la medida grabada en la llanta?',
   '["https://www.parktool.com/en-us/blog/repair-help/tire-wheel-and-inner-tube-fit-standards", "https://www.sheldonbrown.com/tire-sizing.html"]'::jsonb, 3, true),
  ('llanta-neumatico', 'rim', 'bead_seat_diameter_mm', '{side}WheelBsdMm', 'tire', 'bead_seat_diameter_mm', 'same', 0, 'stops',
   '{}'::jsonb,
   'La llanta debe calzar con el diámetro del neumático.', 'Usa el segundo número del código del neumático que quedará.', '¿Qué medida con guion dice el costado del neumático?',
   '["https://www.parktool.com/en-us/blog/repair-help/tire-wheel-and-inner-tube-fit-standards", "https://www.sheldonbrown.com/tire-sizing.html"]'::jsonb, 4, true),
  ('maza-llanta-hoyos', 'hub', 'spoke_hole_count', '{side}SpokeHoles', 'rim', 'spoke_hole_count', 'same', 0, 'stops',
   '{}'::jsonb,
   'La maza debe tener tantos hoyos como la llanta.', 'Cuenta los hoyos de la llanta de esa rueda.', '¿Cuántos rayos tiene esa rueda en total?',
   '["wiki:mazas-ejes-y-espaciado", "https://www.sheldonbrown.com/wheelbuild.html", "https://www.sheldonbrown.com/special-spoking.html"]'::jsonb, 5, true),
  ('llanta-maza-hoyos', 'rim', 'spoke_hole_count', '{side}SpokeHoles', 'hub', 'spoke_hole_count', 'same', 0, 'stops',
   '{}'::jsonb,
   'La llanta debe tener tantos hoyos como la maza.', 'Cuenta los hoyos de la maza de esa rueda.', '¿Cuántos rayos tiene esa rueda en total?',
   '["wiki:mazas-ejes-y-espaciado", "https://www.sheldonbrown.com/wheelbuild.html", "https://www.sheldonbrown.com/special-spoking.html"]'::jsonb, 6, true),
  ('rayo-anclaje', 'spoke', 'spoke_head_interface', '{side}SpokeHead', 'hub', 'hub_spoke_head_interface', 'same', 0, 'stops',
   '{"J-Bend":"J-Bend","Straight Pull":"Straight Pull"}'::jsonb,
   'La cabeza del rayo debe calzar en la maza.', 'Elige con codo o recto. Revisa el largo de ese lado y el hilo del niple.', '¿Me mandas una foto de cómo entra el rayo en la maza?',
   '["https://www.parktool.com/en-us/blog/repair-help/determining-spoke-length-for-wheel-building", "https://www.dtswiss.com/en/support/product-support?from=model-finder&matnr=WER1400NIDISA20985"]'::jsonb, 7, true),
  ('maza-ancho', 'hub', 'hub_old_mm', '{side}HubSpacingMm', null, null, 'same', 0, 'stops',
   '{}'::jsonb,
   'El ancho entre apoyos de la maza debe calzar entre las punteras.', 'Revisa el ancho entre apoyos y el tipo y diámetro de eje.', '¿Me muestras el código de la maza y los extremos del eje?',
   '["https://www.sheldonbrown.com/frame-spacing.html", "https://www.sheldonbrown.com/cribsheet-spacing.html"]'::jsonb, 8, true),
  ('maza-disco', 'hub', 'rotor_mount_type', '{side}RotorMount', 'rotor', 'rotor_mount_type', 'same', 0, 'limits',
   '{"6 pernos":"six_bolt","Centerlock":"centerlock"}'::jsonb,
   'La maza debe recibir el disco que queda.', 'Busca la misma fijación o confirma un adaptador aprobado.', '¿Me mandas una foto del centro del disco?',
   '["https://www.parktool.com/en-us/blog/repair-help/disc-brake-rotor-removal-installation", "wiki:frenos-de-disco", "bike_fact_spec_links"]'::jsonb, 9, true),
  ('maza-pinon-trasero', 'hub', 'hub_drive_receiver_kind', 'freehubType', 'freewheel', 'freewheel_thread_standard', 'same', 0, 'limits',
   '{"Driver BMX":"bmx_driver","Rosca para piñón fijo":"fixed_threaded","Rosca para piñón (rueda libre)":"threaded_freewheel","Núcleo de cassette":["shimano_hg","shimano_hg_road_11","microspline","sram_xd","sram_xdr","campagnolo","campagnolo_n3w"]}'::jsonb,
   'La maza debe recibir el piñón que queda.', 'Revisa el hilo, el driver o el estriado del núcleo.', '¿Me muestras el centro del piñón y su código?',
   '["https://www.sheldonbrown.com/free-k7.html", "https://www.sheldonbrown.com/freewheels.html", "bike_fact_spec_links"]'::jsonb, 10, true),
  ('maza-nucleo-trasero', 'hub', 'cassette_spline_standard', 'freehubType', 'cassette', 'cassette_spline_standard', 'same', 0, 'warns',
   '{"SRAM XD":"sram_xd","SRAM XDR":"sram_xdr","Campagnolo":"campagnolo","Campagnolo N3W":"campagnolo_n3w","Shimano HG spline S (7v)":"shimano_hg","Shimano MICRO SPLINE (MTB 12v)":"microspline","Shimano HG spline L (ROAD 11/12v; otras coronas sólo según filas C-731)":"shimano_hg_road_11","Shimano HG spline M (8/9/10v y MTB 11v; ROAD 11v y 7v sólo según filas C-731; LINKGLIDE según C-649)":"shimano_hg","Shimano HG spline L2 (ROAD 12v dedicado)":"shimano_hg_road_11"}'::jsonb,
   'El núcleo de la maza debe recibir el cassette.', 'Confirma el largo del núcleo y los separadores según el modelo.', '¿Me mandas una foto del código del cassette o de la caja?',
   '["https://productinfo.shimano.com/en/compatibility/C-731", "https://support.sram.com/hc/en-us/articles/6129210475035-What-is-the-difference-between-XD-and-XDR-driver-bodies", "bike_fact_spec_links"]'::jsonb, 11, true),
  ('rueda-nucleo-trasero', 'wheel', 'cassette_spline_standard', 'freehubType', 'cassette', 'cassette_spline_standard', 'same', 0, 'warns',
   '{"SRAM XD":"sram_xd","SRAM XDR":"sram_xdr","Campagnolo":"campagnolo","Campagnolo N3W":"campagnolo_n3w","Shimano HG spline S (7v)":"shimano_hg","Shimano MICRO SPLINE (MTB 12v)":"microspline","Shimano HG spline L (ROAD 11/12v; otras coronas sólo según filas C-731)":"shimano_hg_road_11","Shimano HG spline M (8/9/10v y MTB 11v; ROAD 11v y 7v sólo según filas C-731; LINKGLIDE según C-649)":"shimano_hg","Shimano HG spline L2 (ROAD 12v dedicado)":"shimano_hg_road_11"}'::jsonb,
   'El núcleo de la rueda debe recibir el cassette.', 'Confirma el largo del núcleo y los separadores según el modelo.', '¿Me mandas una foto del código del cassette o de la caja?',
   '["https://productinfo.shimano.com/en/compatibility/C-731", "https://support.sram.com/hc/en-us/articles/6129210475035-What-is-the-difference-between-XD-and-XDR-driver-bodies", "bike_fact_spec_links"]'::jsonb, 12, true),
  ('rueda-neumatico', 'wheel', 'bead_seat_diameter_mm', '{side}WheelBsdMm', 'tire', 'bead_seat_diameter_mm', 'same', 0, 'stops',
   '{}'::jsonb,
   'El diámetro de la llanta debe calzar con el del neumático.', 'Revisa también el ancho y el espacio libre.', '¿Qué medida con guion dice el costado del neumático?',
   '["https://www.parktool.com/en-us/blog/repair-help/tire-wheel-and-inner-tube-fit-standards", "https://www.sheldonbrown.com/tire-sizing.html"]'::jsonb, 13, true),
  ('rueda-ancho', 'wheel', 'hub_old_mm', '{side}HubSpacingMm', null, null, 'same', 0, 'stops',
   '{}'::jsonb,
   'La rueda debe calzar entre las punteras.', 'Revisa el ancho entre apoyos y el eje por separado.', '¿Me muestras el código de la maza y los extremos del eje?',
   '["https://www.sheldonbrown.com/frame-spacing.html", "https://www.sheldonbrown.com/cribsheet-spacing.html"]'::jsonb, 14, true),
  ('rueda-eje', 'wheel', 'axle_type', '{side}AxleInterface', null, null, 'same', 0, 'stops',
   '{"Cierre rápido 9 mm (delantero)":"catalog_70d7fea9eaec337320d0814e6a8e7836","Cierre rápido 10 mm (trasero)":"catalog_8a246b8f84c98b2fda1d402e902355a4","Eje pasante 12 mm":"catalog_04c89a1828095f03f3c390c821f8bccd","Eje pasante 15 mm":"catalog_d2128659275dc69ee5e50dc9500992fa","Eje pasante 20 mm":"catalog_855ee050fed24e28691a34b52fb4105e","Eje macizo con tuercas 3/8\" (9,5 mm)":"catalog_4e5d230b5cd1c062e5addf17bb19909a","Eje macizo con tuercas 5/16\" (8 mm)":"catalog_e574e4ca8fa443b057c9d2595063c918","Eje macizo con tuercas M10":"catalog_cd4327044ca6b8f574153f9ba85d39fc"}'::jsonb,
   'El tipo y diámetro del eje deben calzar en las punteras.', 'En eje pasante revisa también largo, hilo y asiento.', '¿Me mandas una foto del eje y sus números?',
   '["https://sheldonbrown.com/thru-axles.html", "lib/modules/bikeshop/config/wheel_canonical_data.dart#kAxleInterfaceLabels"]'::jsonb, 15, true),
  ('rueda-disco', 'wheel', 'rotor_mount_type', '{side}RotorMount', 'rotor', 'rotor_mount_type', 'same', 0, 'limits',
   '{"6 pernos":"six_bolt","Centerlock":"centerlock"}'::jsonb,
   'La rueda debe recibir el disco que queda.', 'Busca la misma fijación o confirma un adaptador aprobado.', '¿Me mandas una foto del centro del disco?',
   '["https://www.parktool.com/en-us/blog/repair-help/disc-brake-rotor-removal-installation", "wiki:frenos-de-disco", "bike_fact_spec_links"]'::jsonb, 16, true),
  ('cassette-pinones', 'cassette', 'sprocket_count', 'rearCogCount', 'shifter', 'shifter_indexed_positions', 'same', 0, 'warns',
   '{}'::jsonb,
   'Los piñones deben coincidir con los pasos del mando trasero.', 'Si cambia la cantidad, revisa mando, cadena y pata de cambio.', '¿Cuántos piñones cuentas atrás?',
   '["wiki:modelo-vinabike", "wiki:nucleos-y-cassettes", "BIKE_WORKSHOP_MASTER_SCHEMA.md §5.2"]'::jsonb, 17, true),
  ('pinon-rosca-pinones', 'freewheel', 'sprocket_count', 'rearCogCount', 'shifter', 'shifter_indexed_positions', 'same', 0, 'warns',
   '{}'::jsonb,
   'Las coronas deben coincidir con los pasos del mando trasero.', 'Si cambia la cantidad, revisa mando, cadena y pata de cambio.', '¿Cuántos piñones cuentas atrás?',
   '["wiki:modelo-vinabike", "wiki:nucleos-y-cassettes", "BIKE_WORKSHOP_MASTER_SCHEMA.md §5.2"]'::jsonb, 18, true),
  ('cassette-nucleo', 'cassette', 'cassette_spline_standard', 'freehubType', 'hub', 'cassette_spline_standard', 'same', 0, 'warns',
   '{"Shimano HG spline S (7v)":"shimano_hg","Shimano HG spline M (8/9/10v y MTB 11v; ROAD 11v y 7v sólo según filas C-731; LINKGLIDE según C-649)":"shimano_hg","Shimano HG spline L (ROAD 11/12v; otras coronas sólo según filas C-731)":"shimano_hg_road_11","Shimano HG spline L2 (ROAD 12v dedicado)":"shimano_hg_road_11","Shimano MICRO SPLINE (MTB 12v)":"microspline","SRAM XD":"sram_xd","SRAM XDR":"sram_xdr","Campagnolo":"campagnolo","Campagnolo N3W":"campagnolo_n3w"}'::jsonb,
   'El cassette debe calzar en el núcleo de la maza.', 'Confirma el modelo y los separadores. HG agrupa S y M, y HG de ruta agrupa L y L2.', '¿Me mandas una foto del centro del cassette y el código de la maza?',
   '["https://productinfo.shimano.com/en/compatibility/C-731", "wiki:modelo-vinabike", "lib/modules/bikeshop/services/bike_product_compatibility_service.dart#L4639", "bike_fact_spec_links"]'::jsonb, 19, true),
  ('pinon-rosca-maza', 'freewheel', 'freewheel_thread_standard', 'freehubType', 'hub', 'hub_drive_receiver_kind', 'same', 0, 'stops',
   '{"1.37\" x 24 tpi (ISO)":"threaded_freewheel","M30 x 1 (BMX)":"threaded_freewheel"}'::jsonb,
   'El piñón a rosca necesita una maza con hilo para rueda libre.', 'Confirma el hilo. Si la maza lleva núcleo, busca un cassette.', '¿Me muestras el centro del piñón al pedalear hacia atrás?',
   '["wiki:nucleos-y-cassettes", "https://www.sheldonbrown.com/freewheels.html", "bike_fact_spec_links"]'::jsonb, 20, true),
  ('pata-fijacion', 'rear_derailleur', 'rear_derailleur_mount_type', 'rearDerailleurMount', null, null, 'same', 0, 'limits',
   '{"Pata/postiza estándar":"Pata/postiza estándar","Con uña / claw":"Con uña / claw","Direct mount":"Direct mount"}'::jsonb,
   'La pata de cambio debe tener la fijación de la bici.', 'Revisa si va a la postiza, al eje o con Direct Mount.', '¿Me muestras dónde se fija la pata de cambio?',
   '["wiki:palabras-del-taller", "wiki:patillas-y-montajes", "https://si.shimano.com/en/pdfs/ev/RD-TY300-3956/EV-RD-TY300-3956B.pdf", "docs/architecture/product-technical-specifications-contract.md §5"]'::jsonb, 21, true),
  ('pata-pinones', 'rear_derailleur', 'drivetrain_speeds', 'rearCogCount', 'cassette', 'sprocket_count', 'in_list', 0, 'warns',
   '{"1":1,"5":5,"6":6,"7":7,"8":8,"9":9,"10":10,"11":11,"12":12,"13":13}'::jsonb,
   'La pata de cambio debe admitir esa cantidad de piñones.', 'Revisa el modelo y el tiro del mando.', '¿Cuántos piñones cuentas atrás?',
   '["wiki:cambios-y-mandos", "https://si.shimano.com/en/pdfs/si/6NGRA/SI-6NGRA-003-ENG.pdf"]'::jsonb, 22, true),
  ('pata-platos', 'rear_derailleur', 'front_chainring_count', 'frontChainringCount', 'crankset', 'included_chainring_count', 'at_least', 0, 'limits',
   '{"1":1,"2":2,"3":3}'::jsonb,
   'La pata de cambio debe admitir esa cantidad de platos.', 'Revisa la versión y la capacidad total.', '¿Cuántos platos hay junto a los pedales?',
   '["wiki:cambios-y-mandos", "https://si.shimano.com/en/pdfs/si/6NGRA/SI-6NGRA-003-ENG.pdf"]'::jsonb, 23, true),
  ('pata-pinon-grande', 'rear_derailleur', 'rear_derailleur_max_teeth', 'largestCogTeeth', 'cassette', 'largest_cog_teeth', 'at_least', 0, 'stops',
   '{}'::jsonb,
   'La pata de cambio debe alcanzar el piñón mayor.', 'Busca mayor alcance o baja el piñón mayor. Revisa la capacidad.', '¿Cuántos dientes tiene el piñón más grande?',
   '["wiki:cambios-y-mandos", "https://si.shimano.com/en/pdfs/si/6NGRA/SI-6NGRA-003-ENG.pdf", "wiki:modelo-vinabike"]'::jsonb, 24, true),
  ('pata-capacidad', 'rear_derailleur', 'rear_derailleur_total_capacity_teeth', 'requiredDerailleurCapacityTeeth', null, null, 'at_least', 0, 'stops',
   '{}'::jsonb,
   'La pata de cambio debe cubrir la diferencia de dientes de platos y piñones.', 'Busca mayor capacidad o reduce el rango. Un extensor no aumenta la capacidad.', '¿Me mandas fotos de los números grabados en los platos y piñones?',
   '["wiki:cambios-y-mandos", "https://si.shimano.com/en/pdfs/si/6NGRA/SI-6NGRA-003-ENG.pdf"]'::jsonb, 25, true),
  ('pata-tiro-mando', 'rear_derailleur', 'shift_actuation_family', 'shiftActuationFamily', 'shifter', 'shift_actuation_family', 'same', 0, 'warns',
   '{"Shimano SIS 6-9v":"shimano_sis_6_9","Shimano Dynasys 10v":"shimano_dynasys_10","Shimano Dynasys 11/12v":"shimano_dynasys_11_12","Shimano CUES / Linkglide":"shimano_linkglide","Shimano ruta":"shimano_road","SRAM Exact Actuation":"sram_exact","SRAM X-Actuation / Eagle":"sram_x_actuation","SRAM AXS road / FlatTop":"sram_axs_road","SRAM T-Type Transmission":"sram_t_type","Campagnolo":"campagnolo","Microshift Advent / Acolyte":"microshift_advent","Friccion / universal":"friction_universal"}'::jsonb,
   'El tiro de la pata de cambio debe calzar con el mando.', 'Confirma el modelo del mando. En fricción revisa el recorrido de la piola.', '¿Qué código se ve debajo de la manilla de cambio derecha?',
   '["wiki:cambios-y-mandos", "https://www.parktool.com/en-us/blog/repair-help/how-a-rear-derailleur-works", "wiki:modelo-vinabike"]'::jsonb, 26, true),
  ('desviador-platos', 'front_derailleur', 'front_chainring_count', 'frontChainringCount', 'crankset', 'included_chainring_count', 'in_list', 0, 'limits',
   '{"1":1,"2":2,"3":3}'::jsonb,
   'El desviador debe admitir esa cantidad de platos.', 'Revisa la versión y el plato mayor.', '¿Cuántos platos hay junto a los pedales?',
   '["wiki:desviador-delantero", "https://www.sheldonbrown.com/front-derailers.html"]'::jsonb, 27, true),
  ('desviador-abrazadera', 'front_derailleur', 'front_derailleur_tube_mm', 'frontDerailleurTubeMm', null, null, 'in_list', 0, 'limits',
   '{"28.6":28.6,"31.8":31.8,"34.9":34.9}'::jsonb,
   'La abrazadera debe calzar en el tubo.', 'Confirma el diámetro o el reductor que incluye el fabricante.', '¿Qué número dice la abrazadera del cambio de adelante?',
   '["wiki:desviador-delantero", "https://www.sheldonbrown.com/front-derailers.html"]'::jsonb, 28, true),
  ('mando-pinones', 'shifter', 'shifter_indexed_positions', 'rearCogCount', 'cassette', 'sprocket_count', 'same', 0, 'warns',
   '{}'::jsonb,
   'Los pasos del mando deben coincidir con los piñones.', 'Revisa el tiro. En fricción comprueba el recorrido.', '¿Cuántos piñones cuentas atrás?',
   '["wiki:cambios-y-mandos", "https://si.shimano.com/en/pdfs/si/6NGRA/SI-6NGRA-003-ENG.pdf", "https://www.parktool.com/en-us/blog/repair-help/how-a-rear-derailleur-works"]'::jsonb, 29, true),
  ('mando-platos', 'shifter', 'shifter_front_positions', 'frontChainringCount', 'crankset', 'included_chainring_count', 'same', 0, 'warns',
   '{}'::jsonb,
   'Los pasos del mando deben coincidir con los platos.', 'Confirma si la manilla izquierda es para dos o tres platos o de fricción.', '¿Cuántos platos hay junto a los pedales?',
   '["wiki:desviador-delantero", "https://si.shimano.com/en/pdfs/si/6NMFA/SI-6NMFA-004-ENG.pdf"]'::jsonb, 30, true),
  ('mando-manubrio', 'shifter', 'handlebar_clamp_mm', 'controlsBarDiameterMm', 'handlebar', 'grip_area_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'La abrazadera del mando debe calzar en el manubrio.', 'Mide junto al puño, lejos de la tee.', '¿Me mandas una foto del manubrio junto al puño y la manilla?',
   '["https://www.sheldonbrown.com/cribsheet-handlebars.html", "https://si.shimano.com/en/pdfs/ev/ST-R9170-4079/EV-ST-R9170-4079A.pdf", "bike_fact_spec_links"]'::jsonb, 31, true),
  ('manilla-combinada-pinones', 'brake_shift_combined_control', 'shifter_indexed_positions', 'rearCogCount', 'cassette', 'sprocket_count', 'same', 0, 'warns',
   '{}'::jsonb,
   'Los pasos del mando deben coincidir con los piñones.', 'Revisa el tiro. En fricción comprueba el recorrido.', '¿Cuántos piñones cuentas atrás?',
   '["wiki:cambios-y-mandos", "https://si.shimano.com/en/pdfs/si/6NGRA/SI-6NGRA-003-ENG.pdf", "https://www.parktool.com/en-us/blog/repair-help/how-a-rear-derailleur-works"]'::jsonb, 32, true),
  ('manilla-combinada-platos', 'brake_shift_combined_control', 'shifter_front_positions', 'frontChainringCount', 'crankset', 'included_chainring_count', 'same', 0, 'warns',
   '{}'::jsonb,
   'Los pasos del mando deben coincidir con los platos.', 'Confirma si la manilla izquierda es para dos o tres platos o de fricción.', '¿Cuántos platos hay junto a los pedales?',
   '["wiki:desviador-delantero", "https://si.shimano.com/en/pdfs/si/6NMFA/SI-6NMFA-004-ENG.pdf"]'::jsonb, 33, true),
  ('manilla-combinada-manubrio', 'brake_shift_combined_control', 'handlebar_clamp_mm', 'controlsBarDiameterMm', 'handlebar', 'grip_area_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'La abrazadera del mando debe calzar en el manubrio.', 'Mide junto al puño, lejos de la tee.', '¿Me mandas una foto del manubrio junto al puño y la manilla?',
   '["https://www.sheldonbrown.com/cribsheet-handlebars.html", "https://si.shimano.com/en/pdfs/ev/ST-R9170-4079/EV-ST-R9170-4079A.pdf", "bike_fact_spec_links"]'::jsonb, 34, true),
  ('motor-caja', 'bottom_bracket', 'bb_shell_standard', 'bottomBracketFamily', null, null, 'same', 0, 'limits',
   '{"BSA / Caja inglesa 34,8 mm (1.37\") x 24":"bsa_threaded","Euro BMX roscado 68 mm":"bsa_threaded","BB86 / BB92 41 mm":"pressfit","BB30 42 mm":"bb30_pf30","PF30 46 mm":"bb30_pf30","Mid BMX 41,2 mm":"mid","Americano 51,5 mm":"one_piece"}'::jsonb,
   'El motor debe corresponder al tipo de caja.', 'Confirma el hilo o el diámetro. BB30 y PF30 requieren cajas distintas.', '¿Me muestras las letras y números del motor?',
   '["wiki:pedalier", "https://wheelsmfg.com/pages/bb-standards", "wiki:modelo-vinabike"]'::jsonb, 35, true),
  ('motor-ancho-unico', 'bottom_bracket', 'bb_shell_width_mm', 'bbShellWidthMm', null, null, 'same', 0, 'stops',
   '{}'::jsonb,
   'El ancho del motor debe coincidir con el de la caja.', 'Mide entre las caras del cuadro, sin cubetas.', '¿Cuánto mide la caja del cuadro de lado a lado, sin contar las cubetas?',
   '["wiki:pedalier", "https://www.sheldonbrown.com/bbsize.html"]'::jsonb, 36, true),
  ('motor-anchos-admitidos', 'bottom_bracket', 'bb_shell_widths_mm', 'bbShellWidthMm', null, null, 'in_list', 0, 'stops',
   '{"68":68,"73":73,"70":70,"83":83,"86.5":86.5,"89.5":89.5,"92":92,"100":100}'::jsonb,
   'El motor debe admitir el ancho de la caja.', 'Revisa los separadores que corresponden a ese ancho.', '¿Cuánto mide la caja del cuadro de lado a lado, sin contar las cubetas?',
   '["https://si.shimano.com/pdfs/cues/technical-assets/CUES_Technical_Documents_LC_SHB_COMP_03.pdf#page=39", "wiki:pedalier"]'::jsonb, 37, true),
  ('motor-punta-biela', 'bottom_bracket', 'spindle_interface', 'spindleInterface', 'crankset', 'spindle_interface', 'same', 0, 'limits',
   '{"SRAM GXP 24/22":"sram_gxp","Cuadrado JIS":"square_jis","Cuadrado ISO":"square_iso","Hollowtech / 24mm":"hollowtech_24","SRAM DUB 28.99mm":"sram_dub","ISIS":"isis","Octalink":"octalink","BMX 19mm":"bmx_19","BMX 22mm":"bmx_22","BMX 24mm":"bmx_24","One-piece / americano":"one_piece"}'::jsonb,
   'La punta del eje del motor debe calzar en la biela.', 'Confirma el cono por código, el largo y la línea de cadena.', '¿Me mandas una foto del código por dentro de la biela y del motor?',
   '["https://www.sheldonbrown.com/bbtaper.html", "wiki:bielas-y-platos", "wiki:modelo-vinabike"]'::jsonb, 38, true),
  ('motor-eje-pasante', 'bottom_bracket', 'spindle_interface_accepted', 'spindleInterface', 'crankset', 'spindle_interface', 'in_list', 0, 'limits',
   '{"SRAM GXP 24/22":"sram_gxp","Hollowtech / 24mm":"hollowtech_24","SRAM DUB 28.99mm":"sram_dub","BMX 19mm":"bmx_19","BMX 22mm":"bmx_22","BMX 24mm":"bmx_24","One-piece / americano":"one_piece"}'::jsonb,
   'El motor debe recibir el eje del volante.', 'Revisa ambos extremos y los reductores. En GXP son 24 y 22 mm.', '¿Me mandas una foto del código por dentro de la biela y del motor?',
   '["wiki:pedalier", "https://si.shimano.com/pdfs/cues/technical-assets/CUES_Technical_Documents_LC_SHB_COMP_03.pdf#page=39", "lib/modules/bikeshop/services/bike_product_compatibility_service.dart#L4768"]'::jsonb, 39, true),
  ('motor-largo-eje', 'bottom_bracket', 'spindle_length_mm', 'spindleLengthMm', 'crankset', 'required_spindle_length_mm', 'same', 0, 'warns',
   '{}'::jsonb,
   'El eje del motor debe tener el largo que pide el volante.', 'Confirma el código de eje, el saliente derecho y la línea de cadena.', '¿Qué medidas se leen en el motor viejo, por ejemplo 68 × 118?',
   '["https://www.sheldonbrown.com/bbsize.html", "https://productinfo.shimano.com/en/compatibility/C-449"]'::jsonb, 40, true),
  ('pedal-rosca-biela', 'pedal', 'pedal_thread_standard', 'pedalThread', 'crankset', 'pedal_thread', 'same', 0, 'stops',
   '{"9/16\" x 20 TPI":"9/16","1/2\" x 20 TPI":"1/2"}'::jsonb,
   'La rosca del pedal debe calzar en la biela.', 'Busca la misma rosca y comprueba el lado antes de instalar.', '¿Dice 1/2 o 9/16 en el eje del pedal viejo?',
   '["https://www.sheldonbrown.com/pedals.html", "wiki:pedales-y-calas"]'::jsonb, 41, true),
  ('plato-circulo-pernos', 'chainring', 'chainring_bcd_mm', 'chainringBcdMm', null, null, 'same', 0, 'stops',
   '{}'::jsonb,
   'El círculo de hoyos del plato debe calzar en la araña.', 'Confirma el diámetro, la cantidad de pernos y su distribución.', '¿Qué número aparece junto a «BCD» en el plato que vas a cambiar?',
   '["https://www.sheldonbrown.com/cribsheet-bcd.html", "wiki:bielas-y-platos"]'::jsonb, 42, true),
  ('pastilla-forma', 'brake_pad', 'pad_shape_code', '{side}BrakePadShape', 'hydraulic_disc_brake', 'pad_shape_code', 'same', 0, 'limits',
   '{"B01S":"B01S","Zoom":"Zoom","Avid BB5":"Avid BB5","Avid BB7 y Juicy":"Avid BB7 y Juicy","A01S":"A01S","Shimano D03S":"Shimano D03S","SRAM Guide y G2":"SRAM Guide y G2","Magura MT de 2 pistones":"Magura MT de 2 pistones","Redonda de 23,5 mm":"Redonda de 23,5 mm","SRAM Level y DB":"SRAM Level y DB","Shimano G03S y J04C":"Shimano G03S y J04C","MJ-944":"MJ-944"}'::jsonb,
   'La forma debe calzar en el cáliper.', 'Confirma la referencia, las aletas, el pasador y el resorte.', '¿Me muestras el código del cáliper?',
   '["https://bike.shimano.com/products/components/pdp.P-BR-MT200.html", "https://bike.shimano.com/es-ES/products/service-and-upgrade-parts/pdp.P-BP-B05S-RX.html", "https://www.sram.com/globalassets/document-hierarchy/compatibility-map/sram-avid-disc-brake-pad-identification-guide.pdf", "https://www.parktool.com/en-us/blog/repair-help/disc-brake-pad-removal-installation"]'::jsonb, 43, true),
  ('pastilla-compuesto', 'brake_pad', 'compound_type', '{side}RotorPadCompounds', 'rotor', 'pad_compound_restriction', 'in_list', 0, 'stops',
   '{"Orgánico (resina)":["Sólo resina","Resina o metálica"],"Metálico":"Resina o metálica"}'::jsonb,
   'El disco debe admitir el compuesto de la pastilla.', 'Si el disco dice sólo resina, usa resina. Otros compuestos requieren aprobación.', '¿Me muestras las letras grabadas en el disco?',
   '["https://bike.shimano.com/products/components/pdp.P-SM-RT56.html", "wiki:frenos-de-disco"]'::jsonb, 44, true),
  ('patin-fijacion', 'brake_pad', 'rim_pad_stud_type', '{side}RimPadStudType', null, null, 'same', 0, 'stops',
   '{"Espárrago roscado":"Espárrago roscado","Poste liso":"Poste liso","Perno de ruta":"Perno de ruta"}'::jsonb,
   'El patín debe tener la fijación del brazo.', 'Revisa largo y pista. Para cambiar sólo la goma, confirma el perfil del cartucho.', '¿Me muestras cómo se afirma el patín al freno?',
   '["https://www.parktool.com/en-us/blog/repair-help/brake-pad-replacement-rim-brakes", "wiki:frenos-de-llanta"]'::jsonb, 45, true),
  ('disco-diametro', 'rotor', 'rotor_diameter_mm_value', '{side}RotorSizeMm', null, null, 'same', 0, 'limits',
   '{}'::jsonb,
   'El diámetro del disco debe calzar con el soporte.', 'Si cambia la medida, revisa base, adaptador y límites. Confirma espesor y pista.', '¿Qué número en mm se lee en el disco?',
   '["bike_fact_spec_links", "https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "https://www.sram.com/en/service/models/fs-35s-tk-a1", "wiki:frenos-de-disco"]'::jsonb, 46, true),
  ('disco-maza', 'rotor', 'rotor_mount_type', '{side}RotorMount', 'hub', 'rotor_mount_type', 'same', 0, 'limits',
   '{"6 pernos":"six_bolt","Centerlock":"centerlock"}'::jsonb,
   'La fijación del disco debe calzar en la maza.', 'Para disco de seis pernos en maza Center Lock, confirma el adaptador aprobado.', '¿Me mandas una foto del centro del disco?',
   '["bike_fact_spec_links", "https://www.parktool.com/en-us/blog/repair-help/disc-brake-rotor-removal-installation", "https://si.shimano.com/en/pdfs/dm/MDBR001/DM-MDBR001-06-ENG.pdf#page=13"]'::jsonb, 47, true),
  ('adaptador-entrada-delantera', 'brake_mount_adapter', 'frame_mount', 'frontBrakeMount', 'fork', 'brake_mount', 'same', 0, 'stops',
   '{"International Standard":"International Standard","Post Mount":"Post Mount","Flat Mount":"Flat Mount"}'::jsonb,
   'El adaptador debe calzar en la horquilla.', 'Confirma la medida de la base y la salida hacia el cáliper.', '¿Me muestras dónde se aperna el freno a la horquilla?',
   '["https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "https://si.shimano.com/es/pdfs/dm/SMMA00A/DM-SMMA00A-01-SPA.pdf#page=6", "wiki:frenos-de-disco"]'::jsonb, 48, true),
  ('adaptador-disco-delantera', 'brake_mount_adapter', 'adapter_front_rotor_mm', 'frontRotorSizeMm', 'rotor', 'rotor_diameter_mm_value', 'same', 0, 'limits',
   '{}'::jsonb,
   'La medida delantera del adaptador debe coincidir con el disco.', 'Confirma la base y el máximo. Atrás puede corresponder otra medida.', '¿Qué medida tiene el disco de adelante?',
   '["https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "https://si.shimano.com/es/pdfs/dm/SMMA00A/DM-SMMA00A-01-SPA.pdf#page=6"]'::jsonb, 49, true),
  ('caliper-soporte-delantera', 'brake_caliper', 'caliper_mount_interface', 'frontBrakeMount', 'fork', 'brake_mount', 'same', 0, 'limits',
   '{"International Standard":"International Standard","Post Mount":"Post Mount","Flat Mount":"Flat Mount"}'::jsonb,
   'El cáliper debe calzar en la horquilla.', 'Revisa el diámetro del disco y si hay un adaptador aprobado.', '¿Me muestras dónde se aperna el freno a la horquilla?',
   '["https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "wiki:frenos-de-disco"]'::jsonb, 50, true),
  ('liquido-freno', 'brake_fluid', 'fluid_type', '{side}BrakeFluidType', 'hydraulic_disc_brake', 'fluid_type', 'same', 0, 'limits',
   '{"Aceite Mineral":"aceite_mineral","DOT 4":"dot_4","DOT 5.1":"dot_5_1"}'::jsonb,
   'El líquido debe corresponder al circuito de freno.', 'Confirma la fórmula aprobada para el modelo. No mezcles mineral con DOT.', '¿Me muestras la tapa de la manilla de ese freno?',
   '["lib/modules/bikeshop/config/brake_canonical_data.dart", "https://si.shimano.com/en/pdfs/dm/2VF0A/DM-2VF0A-01-ENG.pdf#page=6", "https://support.sram.com/hc/en-us/articles/5927424375451-Can-I-use-DOT-5-in-my-SRAM-DOT-brakes", "wiki:frenos-hidraulicos"]'::jsonb, 51, true),
  ('manilla-tiro', 'brake_lever', 'lever_cable_pull', '{side}BrakeCablePull', 'brake_caliper', 'cable_pull_required', 'same', 0, 'stops',
   '{"Tiro largo (V-brake / disco mecánico tiro largo)":"Tiro largo (V-brake / disco mecánico tiro largo)","Tiro corto (ruta / cantilever / caliper)":"Tiro corto (ruta / cantilever / caliper)"}'::jsonb,
   'La manilla debe tirar la cantidad de piola que pide el freno.', 'Revisa el tiro. Si es ajustable, confirma el modo y la mano.', '¿Me muestras dónde se engancha la piola en el freno?',
   '["https://www.sheldonbrown.com/canti-direct.html", "https://www.sram.com/en/sram/models/db-blbg-7r-a1", "wiki:frenos-de-llanta"]'::jsonb, 52, true),
  ('piola-cabeza', 'control_cable', 'cable_head', '{side}BrakeCableHead', null, null, 'same', 0, 'stops',
   '{"Barril (MTB / manillas planas)":"Barril (MTB / manillas planas)","Pera (ruta)":"Pera (ruta)"}'::jsonb,
   'La cabeza de la piola de freno debe calzar en la manilla.', 'Revisa diámetro, largo útil y extremo. Usa piola de freno.', '¿Me muestras dónde entra la piola en la manilla?',
   '["https://sheldonbrown.com/cables.html", "wiki:cables-y-fundas"]'::jsonb, 53, true),
  ('adaptador-entrada-trasera', 'brake_mount_adapter', 'frame_mount', 'rearBrakeMount', 'frame', 'brake_mount_rear', 'same', 0, 'stops',
   '{"International Standard":"International Standard","Post Mount":"Post Mount","Flat Mount":"Flat Mount"}'::jsonb,
   'El adaptador debe calzar en el cuadro.', 'Confirma la medida de la base y la salida hacia el cáliper.', '¿Me muestras dónde se aperna el freno al cuadro?',
   '["https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "https://si.shimano.com/es/pdfs/dm/SMMA00A/DM-SMMA00A-01-SPA.pdf#page=6", "wiki:frenos-de-disco"]'::jsonb, 54, true),
  ('adaptador-disco-trasera', 'brake_mount_adapter', 'adapter_rear_rotor_mm', 'rearRotorSizeMm', 'rotor', 'rotor_diameter_mm_value', 'same', 0, 'limits',
   '{}'::jsonb,
   'La medida trasera del adaptador debe coincidir con el disco.', 'Confirma la base y el máximo. Adelante puede corresponder otra medida.', '¿Qué medida tiene el disco de atrás?',
   '["https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "https://si.shimano.com/es/pdfs/dm/SMMA00A/DM-SMMA00A-01-SPA.pdf#page=6"]'::jsonb, 55, true),
  ('caliper-soporte-trasera', 'brake_caliper', 'caliper_mount_interface', 'rearBrakeMount', 'frame', 'brake_mount_rear', 'same', 0, 'limits',
   '{"International Standard":"International Standard","Post Mount":"Post Mount","Flat Mount":"Flat Mount"}'::jsonb,
   'El cáliper debe calzar en el cuadro.', 'Revisa el diámetro del disco y si hay un adaptador aprobado.', '¿Me muestras dónde se aperna el freno al cuadro?',
   '["https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "wiki:frenos-de-disco"]'::jsonb, 56, true),
  ('manilla-manubrio', 'brake_lever', 'handlebar_clamp_mm', 'controlsBarDiameterMm', 'handlebar', 'grip_area_diameter_mm', 'same', 0, 'stops',
   '{}'::jsonb,
   'La abrazadera debe calzar en el manubrio.', 'Mide donde va la manilla, lejos de la tee. Para expansor, mide por dentro.', '¿Me muestras la manilla y su abrazadera?',
   '["bike_fact_spec_links", "https://www.sheldonbrown.com/cribsheet-handlebars.html", "wiki:manubrio-potencia-y-tija"]'::jsonb, 57, true),
  ('freno-llanta-familia', 'rim_brake', 'rim_brake_family', 'rimBrakeFamily', null, null, 'same', 0, 'warns',
   '{"V-Brake":"v_brake","Cantilever":"cantilever","U-Brake":"u_brake"}'::jsonb,
   'Revisa la familia del freno de llanta.', 'Confirma los postes y el tiro. En herradura mide del perno a la pista.', '¿Me muestras el freno de frente?',
   '["lib/modules/bikeshop/config/brake_canonical_data.dart", "https://www.sheldonbrown.com/calipers.html", "https://www.sheldonbrown.com/canti-direct.html", "wiki:frenos-de-llanta"]'::jsonb, 58, true),
  ('horquilla-rueda', 'fork', 'bead_seat_diameter_mm', 'frontWheelBsdMm', 'rim', 'bead_seat_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'La horquilla debe admitir el diámetro de la rueda delantera.', 'Confirma el espacio para el neumático y la altura de la pista si hay patines.', '¿Qué medida con guion dice el neumático delantero?',
   '["https://www.sheldonbrown.com/tire-sizing.html", "wiki:ruedas-y-neumaticos", "wiki:suspension"]'::jsonb, 59, true),
  ('horquilla-espiga', 'fork', 'steerer_fit', 'steererFit', 'headset', 'steerer_fit', 'same', 0, 'limits',
   '{"1\" (25.4 mm)":"straight_1","1.5\" (38.1 mm)":"straight_1_5","1 1/4\" (31.8 mm)":"straight_1_1_4","1 1/8\" (28.6 mm)":"straight_1_1_8","Tapered 1 1/8\" – 1.5\"":"tapered_1_1_8_1_5"}'::jsonb,
   'La espiga debe calzar en la dirección.', 'Confirma la parte superior, la pista inferior y el largo útil.', '¿Me muestras el modelo de la horquilla y la dirección?',
   '["bike_fact_spec_links", "https://www.parktool.com/en-us/blog/repair-help/standardized-headset-identification-system", "https://www.sheldonbrown.com/cribsheet-headsets.html"]'::jsonb, 60, true),
  ('horquilla-hilo', 'fork', 'steerer_threaded', 'steererThreaded', 'headset', 'steerer_threaded', 'same', 0, 'stops',
   '{"true":true,"false":false}'::jsonb,
   'La espiga debe respetar el sistema con o sin hilo.', 'Si tiene hilo, revisa el paso y el largo de la rosca.', '¿Me muestras de lado la unión de la tee y el cuadro?',
   '["https://www.sheldonbrown.com/cribsheet-headsets.html", "https://www.parktool.com/en-us/blog/repair-help/stem-removal-installation-threadless", "wiki:direccion"]'::jsonb, 61, true),
  ('horquilla-eje', 'fork', 'axle_type', 'frontAxleInterface', 'wheel', 'axle_type', 'same', 0, 'stops',
   '{"Cierre rápido 9 mm (delantero)":"catalog_70d7fea9eaec337320d0814e6a8e7836","Eje pasante 12 mm":"catalog_04c89a1828095f03f3c390c821f8bccd","Eje pasante 15 mm":"catalog_d2128659275dc69ee5e50dc9500992fa","Eje pasante 20 mm":"catalog_855ee050fed24e28691a34b52fb4105e","Eje macizo con tuercas 3/8\" (9,5 mm)":"catalog_4e5d230b5cd1c062e5addf17bb19909a","Eje macizo con tuercas 5/16\" (8 mm)":"catalog_e574e4ca8fa443b057c9d2595063c918","Eje macizo con tuercas M10":"catalog_cd4327044ca6b8f574153f9ba85d39fc"}'::jsonb,
   'La horquilla debe recibir el eje delantero.', 'Revisa el ancho y las tapas. En eje pasante confirma largo e hilo.', '¿Me muestras los extremos del eje delantero y sus números?',
   '["lib/modules/bikeshop/config/wheel_canonical_data.dart#kAxleInterfaceLabels", "https://sheldonbrown.com/thru-axles.html", "https://www.sram.com/globalassets/document-hierarchy/compatibility-map/mtb/mtb-hubforkwheelend-cap-compatibilty-.pdf"]'::jsonb, 62, true),
  ('horquilla-ancho-maza', 'fork', 'hub_old_mm', 'frontHubSpacingMm', 'hub', 'hub_old_mm', 'same', 0, 'stops',
   '{}'::jsonb,
   'La maza delantera debe calzar entre las punteras.', 'Comprueba el eje, las tapas y la posición del disco.', '¿Me muestras marca y modelo de la maza delantera?',
   '["https://www.sheldonbrown.com/cribsheet-spacing.html", "https://www.sram.com/globalassets/document-hierarchy/compatibility-map/mtb/mtb-hubforkwheelend-cap-compatibilty-.pdf", "wiki:mazas-ejes-y-espaciado"]'::jsonb, 63, true),
  ('horquilla-disco-maximo', 'fork', 'max_rotor_mm', 'frontRotorSizeMm', 'rotor', 'rotor_diameter_mm_value', 'at_least', 0, 'stops',
   '{}'::jsonb,
   'El disco debe respetar el máximo de la horquilla.', 'Revisa también el mínimo, el soporte y el adaptador.', '¿Qué medida en mm tiene el disco de adelante?',
   '["https://www.sram.com/en/service/models/fs-35s-tk-a1", "https://www.hopetech.com/_repository/1/documents/Hope_Brake_Adaptor_Mounts.pdf", "wiki:suspension"]'::jsonb, 64, true),
  ('tee-manubrio-centro', 'stem', 'bar_clamp_diameter_mm', 'handlebarClampMm', 'handlebar', 'bar_clamp_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'La tee debe abrazar el centro del manubrio.', 'Busca la misma medida. Si el manubrio es más delgado, revisa si admite una laina.', '¿Qué número se ve en el centro del manubrio, junto a la tee?',
   '["https://www.sheldonbrown.com/cribsheet-handlebars.html", "wiki:manubrio-potencia-y-tija", "bike_fact_spec_links"]'::jsonb, 65, true),
  ('manubrio-tee-centro', 'handlebar', 'bar_clamp_diameter_mm', 'handlebarClampMm', 'stem', 'bar_clamp_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'El centro del manubrio debe calzar en la tee.', 'Confirma el diámetro de la abertura de la tee y si hay una laina.', '¿Qué diámetro dice la abrazadera de la tee?',
   '["https://www.sheldonbrown.com/cribsheet-handlebars.html", "wiki:manubrio-potencia-y-tija"]'::jsonb, 66, true),
  ('manubrio-mandos', 'handlebar', 'grip_area_diameter_mm', 'controlsBarDiameterMm', 'shifter', 'handlebar_clamp_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'El manubrio debe recibir las abrazaderas de los mandos.', 'Mide donde apoyan el mando y la manilla, con las lainas de fábrica si las trae.', '¿Me muestras cómo van apretados los mandos al manubrio?',
   '["https://www.sheldonbrown.com/cribsheet-handlebars.html", "https://sdgcomponents.com/products/slater-carbon-handlebar", "bike_fact_spec_links"]'::jsonb, 67, true),
  ('puno-manubrio-diametro', 'grip', 'grip_bar_nominal_diameter_mm', 'controlsBarDiameterMm', 'handlebar', 'grip_area_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'El puño debe calzar en la punta del manubrio.', 'Mide el tubo bajo el puño. Una laina puede cambiar la medida del mando.', '¿Me muestras la punta del manubrio y la fijación del puño?',
   '["https://www.sheldonbrown.com/cribsheet-handlebars.html", "https://sdgcomponents.com/products/slater-carbon-handlebar", "https://www.ergonbike.com/infocenter/downloads/manual_gp1-biokork.pdf#page=3", "bike_fact_spec_links"]'::jsonb, 68, true),
  ('puno-manubrio-largo', 'grip', 'grip_length_mm', 'gripFreeLengthMm', null, null, 'at_most', 0, 'limits',
   '{}'::jsonb,
   'El puño debe caber antes del mando o la curva.', 'Busca un puño más corto y revisa cada lado si el mando es giratorio.', '¿Me muestras con una regla el espacio entre la punta y el primer mando?',
   '["https://www.ergonbike.com/infocenter/downloads/manual_gp1-biokork.pdf#page=3"]'::jsonb, 69, true),
  ('tee-horquilla-espiga', 'stem', 'quill_diameter_mm', 'quillDiameterMm', null, null, 'same', 0, 'stops',
   '{}'::jsonb,
   'La espiga de la tee debe entrar en el tubo de la horquilla.', 'Elige el diámetro exacto. Confirma la inserción mínima y la salida del adaptador.', '¿Qué número se ve en la parte de la tee que entra en la horquilla?',
   '["https://www.sheldonbrown.com/cribsheet-headsets.html", "https://origin8.bike/products/threadless-quill-adapter-4622"]'::jsonb, 70, true),
  ('tee-horquilla-exterior', 'stem', 'stem_steerer_clamp_diameter_mm', 'steererFit', 'fork', 'steerer_fit', 'in_list', 0, 'limits',
   '{"28.6":["straight_1_1_8","tapered_1_1_8_1_5"],"25.4":"straight_1","31.8":"straight_1_1_4","38.1":"straight_1_5"}'::jsonb,
   'La tee Ahead debe calzar arriba del tubo de la horquilla.', 'Revisa el diámetro superior, el largo útil y que el tubo sea sin hilo.', '¿Me muestras la tee de lado y el modelo de la horquilla?',
   '["https://www.sheldonbrown.com/cribsheet-headsets.html", "https://www.parktool.com/en-us/blog/repair-help/standardized-headset-identification-system", "https://origin8.bike/products/threadless-quill-adapter-4622", "bike_fact_spec_links"]'::jsonb, 71, true),
  ('direccion-horquilla-hilo', 'headset', 'steerer_threaded', 'steererThreaded', 'fork', 'steerer_threaded', 'same', 0, 'stops',
   '{"true":true,"false":false}'::jsonb,
   'La dirección debe coincidir con el tubo en el uso de hilo.', 'Si tiene hilo, confirma el paso y el largo de la rosca.', '¿Me muestras de lado la unión de la tee y el cuadro?',
   '["https://www.parktool.com/en-us/blog/repair-help/headset-standards", "https://www.sheldonbrown.com/cribsheet-headsets.html"]'::jsonb, 72, true),
  ('direccion-horquilla-tubo', 'headset', 'steerer_fit', 'steererFit', 'fork', 'steerer_fit', 'same', 0, 'limits',
   '{"1\" (25.4 mm)":"straight_1","1.5\" (38.1 mm)":"straight_1_5","1 1/4\" (31.8 mm)":"straight_1_1_4","1 1/8\" (28.6 mm)":"straight_1_1_8","Tapered 1 1/8\" – 1.5\"":"tapered_1_1_8_1_5"}'::jsonb,
   'La dirección debe admitir el tubo de la horquilla.', 'Revisa ambas tazas y la pista inferior. Para convertir, confirma el reductor aprobado.', '¿Me muestras la horquilla completa y el modelo?',
   '["https://www.parktool.com/en-us/blog/repair-help/standardized-headset-identification-system", "https://www.sheldonbrown.com/cribsheet-headsets.html", "bike_fact_spec_links"]'::jsonb, 73, true),
  ('direccion-repuesto-superior', 'headset', 'headset_upper_shis', 'headsetUpperShis', null, null, 'same', 0, 'limits',
   '{"ZS44/28.6":"ZS44/28.6","EC34/28.6":"EC34/28.6","IS41/28.6":"IS41/28.6","IS42/28.6":"IS42/28.6","EC29/25.4":"EC29/25.4","EC30/25.4":"EC30/25.4","EC44/28.6":"EC44/28.6","EC49/28.6":"EC49/28.6","ZS49/28.6":"ZS49/28.6","EC37/31.8":"EC37/31.8"}'::jsonb,
   'Compara el código SHIS completo de la taza superior.', 'Revisa diámetro del tubo, altura y profundidad de la taza.', '¿Me muestras el código de la taza de arriba, sobre el cuadro?',
   '["https://www.parktool.com/en-us/blog/repair-help/standardized-headset-identification-system", "https://www.parktool.com/en-us/blog/repair-help/headset-standards", "wiki:modelo-vinabike"]'::jsonb, 74, true),
  ('direccion-repuesto-inferior', 'headset', 'headset_lower_shis', 'headsetLowerShis', null, null, 'same', 0, 'limits',
   '{"ZS44/30":"ZS44/30","EC34/30":"EC34/30","EC44/40":"EC44/40","ZS56/40":"ZS56/40","ZS56/30":"ZS56/30","IS41/30":"IS41/30","IS42/30":"IS42/30","IS52/40":"IS52/40","EC29/27":"EC29/27","EC30/26":"EC30/26","EC44/30":"EC44/30","EC49/40":"EC49/40","EC49/30":"EC49/30","ZS49/30":"ZS49/30","EC37/33":"EC37/33","IS47/33":"IS47/33"}'::jsonb,
   'Compara el código SHIS completo de la taza inferior.', 'Revisa asiento de la pista de corona, altura y profundidad de la taza.', '¿Me muestras el código de la taza de abajo, junto a la horquilla?',
   '["https://www.parktool.com/en-us/blog/repair-help/standardized-headset-identification-system", "https://www.parktool.com/en-us/blog/repair-help/headset-standards", "wiki:modelo-vinabike"]'::jsonb, 75, true),
  ('tija-cuadro-diametro', 'seatpost', 'seatpost_diameter_mm', 'seatTubeBoreMm', 'frame', 'seatpost_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'El poste de asiento debe calzar en la boca del cuadro.', 'Si es más delgado, confirma el casquillo para ambas medidas. Revisa la inserción.', '¿Me muestras el borde del cuadro donde entra el poste de asiento?',
   '["https://www.sheldonbrown.com/seatpost-sizes.html", "https://woodmancomponents.com/products/woodman-post-shim", "wiki:manubrio-potencia-y-tija"]'::jsonb, 76, true),
  ('casquillo-tija-interior', 'seatpost_shim', 'shim_inner_diameter_mm', 'seatpostDiameterMm', 'seatpost', 'seatpost_diameter_mm', 'same', 0, 'stops',
   '{}'::jsonb,
   'El interior del casquillo debe calzar con el poste de asiento.', 'Revisa el diámetro exterior y si el fabricante permite usar casquillo.', '¿Qué medida dice el poste de asiento que vas a conservar?',
   '["https://www.sheldonbrown.com/seatpost-sizes.html", "https://woodmancomponents.com/products/woodman-post-shim"]'::jsonb, 77, true),
  ('casquillo-cuadro-exterior', 'seatpost_shim', 'shim_outer_diameter_mm', 'seatTubeBoreMm', 'frame', 'seatpost_diameter_mm', 'same', 0, 'stops',
   '{}'::jsonb,
   'El exterior del casquillo debe calzar en la boca del cuadro.', 'Confirma el diámetro exacto y el largo de apoyo.', '¿Me muestras el borde del cuadro donde entra el poste de asiento?',
   '["https://woodmancomponents.com/products/woodman-post-shim"]'::jsonb, 78, true),
  ('collarin-cuadro-diametro', 'seat_clamp', 'seat_tube_outer_diameter_mm', 'seatTubeOuterDiameterMm', null, null, 'same', 0, 'limits',
   '{}'::jsonb,
   'El collarín abraza el tubo del cuadro por fuera.', 'Busca el diámetro exterior y revisa la tolerancia del collarín.', '¿Qué medida dice el collarín del poste de asiento?',
   '["https://www.wolftoothcomponents.com/pages/seatpost-clamp-measurement-and-installation-guide"]'::jsonb, 79, true),
  ('cuadro-tija-conservada', 'frame', 'seatpost_diameter_mm', 'seatpostDiameterMm', 'seatpost', 'seatpost_diameter_mm', 'same', 0, 'limits',
   '{}'::jsonb,
   'El cuadro debe recibir el diámetro del poste de asiento.', 'Revisa el casquillo si el poste es más delgado y confirma la inserción mínima.', '¿Qué medida dice el poste de asiento que vas a conservar?',
   '["https://www.sheldonbrown.com/seatpost-sizes.html", "https://woodmancomponents.com/products/woodman-post-shim", "bike_fact_spec_links"]'::jsonb, 80, true),
  ('cuadro-eje-trasero', 'frame', 'rear_axle_type', 'rearAxleInterface', 'wheel', 'axle_type', 'same', 0, 'stops',
   '{"Cierre rápido 10 mm (trasero)":"catalog_8a246b8f84c98b2fda1d402e902355a4","Eje pasante 12 mm":"catalog_04c89a1828095f03f3c390c821f8bccd","Eje macizo con tuercas 3/8\" (9,5 mm)":"catalog_4e5d230b5cd1c062e5addf17bb19909a","Eje macizo con tuercas 5/16\" (8 mm)":"catalog_e574e4ca8fa443b057c9d2595063c918","Eje macizo con tuercas M10":"catalog_cd4327044ca6b8f574153f9ba85d39fc"}'::jsonb,
   'Las punteras del cuadro deben recibir el eje trasero.', 'Verifica ancho entre apoyos y fijación. Para pasante revisa largo, asiento e hilo.', '¿Me muestras el eje trasero y la punta del cuadro?',
   '["https://sheldonbrown.com/thru-axles.html", "lib/modules/bikeshop/config/wheel_canonical_data.dart#kAxleInterfaceLabels"]'::jsonb, 81, true),
  ('cuadro-motor-familia', 'frame', 'bb_shell_standard', 'bottomBracketFamily', 'bottom_bracket', 'bb_shell_standard', 'same', 0, 'limits',
   '{"BSA / Caja inglesa 34,8 mm (1.37\") x 24":"bsa_threaded","Euro BMX roscado 68 mm":"bsa_threaded","BB86 / BB92 41 mm":"pressfit","BB30 42 mm":"bb30_pf30","PF30 46 mm":"bb30_pf30","Mid BMX 41,2 mm":"mid","Americano 51,5 mm":"one_piece"}'::jsonb,
   'La caja del cuadro debe recibir el motor.', 'Confirma ancho y modelo exacto. BB30 y PF30 usan diámetros distintos.', '¿Me mandas una foto del código del motor que vas a conservar?',
   '["https://wheelsmfg.com/pages/bb-standards", "wiki:modelo-vinabike"]'::jsonb, 82, true);

-- Estos pares cambian de campo o de contraparte según el lado.
-- La transmisión sólo interviene en la maza y la rueda traseras.
update public.fit_unions set on_side = 'rear'
 where key in ('maza-pinon-trasero', 'maza-nucleo-trasero', 'rueda-nucleo-trasero', 'adaptador-entrada-trasera', 'adaptador-disco-trasera', 'caliper-soporte-trasera');
update public.fit_unions set on_side = 'front'
 where key in ('adaptador-entrada-delantera', 'adaptador-disco-delantera', 'caliper-soporte-delantera');

-- Conserva las opciones ya aceptadas e incorpora las medidas de las fichas y los datos nuevos.
create or replace function public.bike_fact_valid_internal(p_key text, p_value jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select coalesce(case
    when p_key in ('frontWheelBsdMm', 'rearWheelBsdMm') then p_value in
      ('152', '203', '254', '279', '288', '298', '305', '317', '337', '340', '349', '355', '390', '400', '406', '419', '428', '438', '440',
       '451', '457', '507', '520', '534', '540', '541', '547', '559', '571', '584', '590', '597', '599', '622', '630', '635', '642')
    when p_key in ('frontSpokeHoles', 'rearSpokeHoles') then p_value in ('16', '18', '20', '24', '28', '32', '36', '40', '48')
    when p_key in ('frontRotorSizeMm', 'rearRotorSizeMm') then p_value in ('140', '160', '180', '183', '185', '200', '203', '220')
    when p_key in ('frontRotorMount', 'rearRotorMount') then p_value in ('"six_bolt"', '"centerlock"')
    when p_key = 'frontHubSpacingMm' then p_value in ('70', '74', '80', '89', '90', '91', '93', '95', '96', '100', '110', '135', '150')
    when p_key = 'rearHubSpacingMm' then p_value in
      ('110', '114', '116', '120', '126', '130', '135', '141', '142', '148', '150', '157', '170', '177', '190', '197')
    when p_key in ('frontAxleInterface', 'rearAxleInterface') then p_value #>> '{}' in
      ('catalog_70d7fea9eaec337320d0814e6a8e7836', 'catalog_8a246b8f84c98b2fda1d402e902355a4', 'catalog_04c89a1828095f03f3c390c821f8bccd',
       'catalog_d2128659275dc69ee5e50dc9500992fa', 'catalog_855ee050fed24e28691a34b52fb4105e', 'catalog_4e5d230b5cd1c062e5addf17bb19909a',
       'catalog_e574e4ca8fa443b057c9d2595063c918', 'catalog_cd4327044ca6b8f574153f9ba85d39fc')
    when p_key = 'valveType' then p_value in ('"presta"', '"schrader"', '"dunlop"')
    when p_key = 'brakeType' then p_value #>> '{}' in
      ('rim', 'mechanical_disc', 'hydraulic_disc', 'roller_brake', 'drum_brake', 'coaster_brake', 'band_brake')
    when p_key = 'rimBrakeFamily' then p_value #>> '{}' in
      ('v_brake', 'cantilever', 'road_caliper_short_reach', 'road_caliper_long_reach', 'u_brake', 'rod_brake')
    when p_key = 'drivetrainConfig' then p_value #>> '{}' ~ '^([1-3]x([1-9]|1[0-4])|singlespeed)$'
    when p_key = 'freehubType' then p_value #>> '{}' in
      ('shimano_hg', 'shimano_hg_road_11', 'microspline', 'sram_xd', 'sram_xdr', 'campagnolo', 'campagnolo_n3w', 'threaded_freewheel',
       'bmx_driver', 'fixed_threaded', 'coaster_hub')
    when p_key = 'bottomBracketFamily' then p_value #>> '{}' in ('bsa_threaded', 'pressfit', 'bb30_pf30', 'mid', 'one_piece')
    when p_key = 'bbShellWidthMm' then p_value in ('68', '70', '73', '83', '86.5', '89.5', '92', '100', '107', '121')
    when p_key = 'spindleInterface' then p_value #>> '{}' in
      ('square_jis', 'square_iso', 'square_taper', 'hollowtech_24', 'sram_gxp', 'sram_dub', 'isis', 'octalink', 'bmx_19', 'bmx_22', 'bmx_24', 'one_piece')
    when p_key = 'steererFit' then p_value #>> '{}' in
      ('straight_1', 'straight_1_1_8', 'straight_1_1_4', 'straight_1_5', 'tapered_1_1_8_1_5')
    when p_key in ('headsetUpperShis', 'headsetLowerShis') then p_value #>> '{}' ~ '^(ZS|EC|IS)\d{2}(/\d{2}(\.\d)?)?$'
    when p_key = 'handlebarClampMm' then p_value in ('22.2', '25.4', '25.8', '26', '26.4', '31.8', '35')
    when p_key = 'controlsBarDiameterMm' then p_value in ('12.7', '15.5', '19', '22.2', '23.5', '23.8', '24', '24.2')
    when p_key = 'seatpostDiameterMm' then jsonb_typeof(p_value) = 'number' and (p_value #>> '{}')::numeric between 22 and 34.9
    when p_key = 'seatpostKind' then p_value in ('"rigid"', '"suspension"', '"dropper"')
    when p_key = 'suspensionLayout' then p_value in ('"rigid"', '"front_suspension"', '"full_suspension"')
    when p_key in ('frontSpokeHead', 'rearSpokeHead') then p_value in ('"J-Bend"', '"Straight Pull"')
    when p_key in ('frontTireWidthMm', 'rearTireWidthMm') then p_value in ('18', '20', '23', '25', '26', '28', '30', '32', '33', '35', '37', '38', '40', '42', '44', '45', '47', '50', '52', '54', '55', '56', '57', '58', '59', '60', '61', '62', '64', '65')
    when p_key in ('frontMinValveLengthMm', 'rearMinValveLengthMm') then
      jsonb_typeof(p_value) = 'number' and p_value > '0'::jsonb
    when p_key = 'rearCogCount' then p_value in ('1', '5', '6', '7', '8', '9', '10', '11', '12', '13')
    when p_key = 'frontChainringCount' then p_value in ('1', '2', '3')
    when p_key = 'rearDerailleurMount' then p_value in ('"Con uña / claw"', '"Direct mount"', '"Pata/postiza estándar"')
    when p_key = 'frontDerailleurTubeMm' then p_value in ('28.6', '31.8', '34.9')
    when p_key = 'spindleLengthMm' then p_value in ('103', '107', '108', '109', '109.5', '110', '110.5', '111', '113', '113.5', '115', '116', '117.5', '118', '118.5', '119', '120', '121', '122', '122.5', '123', '124', '124.5', '125', '125.5', '126', '127', '127.5', '128', '131')
    when p_key = 'pedalThread' then p_value in ('"1/2"', '"9/16"')
    when p_key = 'chainringBcdMm' then p_value in ('58', '64', '68', '74', '76', '80', '88', '94', '96', '104', '107', '110', '120', '130', '135')
    when p_key = 'shiftActuationFamily' then p_value in ('"shimano_sis_6_9"', '"shimano_dynasys_10"', '"shimano_dynasys_11_12"', '"shimano_linkglide"', '"shimano_road"', '"sram_exact"', '"sram_x_actuation"', '"sram_axs_road"', '"sram_t_type"', '"campagnolo"', '"microshift_advent"', '"friction_universal"')
    when p_key = 'largestCogTeeth' then p_value in ('14', '15', '16', '17', '18', '19', '20', '21', '22', '23', '24', '25', '26', '27', '28', '29', '30', '32', '34', '36', '38', '40', '42', '44', '46', '48', '50', '51', '52')
    when p_key = 'requiredDerailleurCapacityTeeth' then
      jsonb_typeof(p_value) = 'number' and (p_value #>> '{}') ~ '^[0-9]+([.]0+)?$'
    when p_key in ('frontBrakePadShape', 'rearBrakePadShape') then p_value in ('"B01S"', '"Zoom"', '"Avid BB5"', '"Avid BB7 y Juicy"', '"A01S"', '"Shimano D03S"', '"SRAM Guide y G2"', '"Magura MT de 2 pistones"', '"Redonda de 23,5 mm"', '"SRAM Level y DB"', '"Shimano G03S y J04C"', '"MJ-944"')
    when p_key in ('frontRotorPadCompounds', 'rearRotorPadCompounds') then p_value in ('"Sólo resina"', '"Resina o metálica"')
      or (jsonb_typeof(p_value) = 'array' and p_value <> '[]' and p_value <@ '["Sólo resina","Resina o metálica"]'::jsonb)
    when p_key in ('frontRimPadStudType', 'rearRimPadStudType') then p_value in ('"Espárrago roscado"', '"Poste liso"', '"Perno de ruta"')
    when p_key in ('frontBrakeMount', 'rearBrakeMount') then p_value in ('"International Standard"', '"Post Mount"', '"Flat Mount"')
    when p_key in ('frontBrakeCablePull', 'rearBrakeCablePull') then p_value in ('"Tiro largo (V-brake / disco mecánico tiro largo)"', '"Tiro corto (ruta / cantilever / caliper)"')
    when p_key in ('frontBrakeCableHead', 'rearBrakeCableHead') then p_value in ('"Barril (MTB / manillas planas)"', '"Pera (ruta)"')
    when p_key in ('frontBrakeFluidType', 'rearBrakeFluidType') then p_value in ('"aceite_mineral"', '"dot_4"', '"dot_5_1"')
    when p_key = 'steererThreaded' then jsonb_typeof(p_value) = 'boolean'
    when p_key = 'quillDiameterMm' then p_value in ('21.1', '22', '22.2', '25.4', '28.6')
    when p_key = 'seatTubeBoreMm' then p_value in ('22', '22.2', '24', '25', '25.4', '25.6', '25.8', '26', '26.2', '26.4', '26.6', '26.8', '27', '27.2', '27.4', '27.6', '27.8', '28', '28.6', '29.4', '29.6', '29.8', '30', '30.2', '30.4', '30.6', '30.8', '30.9', '31.4', '31.6', '31.8', '32', '33.9', '34.9')
    when p_key = 'seatTubeOuterDiameterMm' then p_value in ('25.4', '28.6', '29.8', '30', '31.8', '34.9', '36.4', '38.6', '40')
    when p_key = 'gripFreeLengthMm' then jsonb_typeof(p_value) = 'number' and p_value > '0'::jsonb and p_value <= '300'::jsonb
  end, false)
$function$;
revoke all on function public.bike_fact_valid_internal(text, jsonb) from public, anon, authenticated;


-- El cálculo no consulta el catálogo. Un número puede venir como etiqueta o como
-- número. Una lista de la pieza son alternativas que admite; una de la bici,
-- alternativas que todavía no distinguimos.
create or replace function public.fit_values_internal(p_value jsonb, p_reads jsonb)
returns jsonb language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  label text;
  mapped jsonb;
  result jsonb := '[]';
begin
  if p_value is null or p_value in ('null','[]','""') then return null; end if;
  for label in select jsonb_array_elements_text(case when jsonb_typeof(p_value) = 'array'
                                                       then p_value else jsonb_build_array(p_value) end)
  loop
    if label is null or btrim(label) = '' then return null; end if;
    if label ~ '^[+-]?[0-9]{1,12}([.][0-9]{1,12})?$' then
      mapped := to_jsonb(label::numeric);
    else
      mapped := case when label in ('true','false') then label::jsonb else to_jsonb(label) end;
    end if;
    if coalesce(p_reads, '{}') <> '{}' then
      mapped := coalesce(p_reads->label, p_reads->(case when jsonb_typeof(mapped) = 'number'
        then trim_scale(label::numeric)::text else label end));
      -- No comparar sólo el subconjunto que entendimos.
      if mapped is null or mapped in ('null','[]') then return null; end if;
    end if;
    result := result || mapped;
  end loop;
  return result;
end $$;

create or replace function public.fit_compare_internal(
  p_values jsonb, p_options jsonb, p_op text, p_slack numeric)
returns text language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  need text;
  has text;
  delta numeric;
  hit boolean;
  hits integer := 0;
begin
  if p_values is null or p_options is null or p_options = '[]' then return 'maybe'; end if;
  for need in select jsonb_array_elements_text(p_options) loop
    hit := false;
    for has in select jsonb_array_elements_text(p_values) loop
      if has ~ '^[+-]?[0-9]{1,12}([.][0-9]{1,12})?$' and need ~ '^[+-]?[0-9]{1,12}([.][0-9]{1,12})?$' then
        delta := has::numeric - need::numeric;
        hit := case p_op when 'at_least' then delta >= -p_slack when 'at_most' then delta <= p_slack
                         else abs(delta) <= p_slack end;
      elsif (has ~ '^[+-]?[0-9]+([.][0-9]+)?$') <> (need ~ '^[+-]?[0-9]+([.][0-9]+)?$') then
        return 'maybe';
      elsif p_op in ('same','in_list') and has is not null and need is not null then
        hit := has = need;
      else
        return 'maybe';
      end if;
      exit when hit;
    end loop;
    if hit then hits := hits + 1; end if;
  end loop;
  return case when hits = 0 then 'no' when hits = jsonb_array_length(p_options) then 'yes' else 'maybe' end;
end $$;

-- Las dos ruedas pueden ser distintas y las dos estar bien anotadas. Un conflicto
-- dentro de una sola rueda, en cambio, sigue siendo un conflicto.
create or replace function public.fit_both_internal(p_front jsonb, p_rear jsonb)
returns jsonb language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  a jsonb := public.fit_best_internal(p_front);
  b jsonb := public.fit_best_internal(p_rear);
  grade integer;
  options jsonb;
begin
  if a is null and b is null then return null; end if;
  if a ? 'clash' then return p_front; elsif b ? 'clash' then return p_rear; end if;
  if a = b then return p_front; end if;
  grade := least(public.fit_certainty_internal(a->>'c'),public.fit_certainty_internal(b->>'c'));
  select jsonb_agg(distinct x order by x) into options
    from jsonb_array_elements(coalesce(a->'options','[]') || coalesce(b->'options','[]')) x;
  return jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
    'v',case when jsonb_array_length(options) = 1 then options->0 else options end,
    's','wheels','front',a - 'options','rear',b - 'options',
    'c',case grade when 3 then 'verified' when 2 then 'declared' else 'suggested' end)));
end $$;

create or replace function public.fit_by_union_internal(p_case jsonb)
returns jsonb language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  u jsonb;
  k text;
  made jsonb;
  known jsonb;
  facts jsonb;
  accepted jsonb;
  checks jsonb := '[]';
  said text;
  who text;
  sure integer;
  ask text;
  priority integer;
  best integer;
  part jsonb := p_case->'part';
  bike jsonb := p_case->'bike';
  side text := case when p_case->>'side' in ('front','rear') then p_case->>'side' end;
  position_fact jsonb := coalesce(part->'hub_package_position',part->'wheel_position',part->'brake_position');
begin
  -- Un lado pedido expresamente también es una interfaz. No se deduce del nombre comercial.
  if side in ('front','rear') and position_fact->>'v' in ('Delantera','Trasera','Delantero','Trasero')
     and (side = 'front') <> (position_fact->>'v' like 'Delanter%') then
    checks := checks || jsonb_build_object('check','side','fact','side','weight','stops','says','no',
      'certainty',public.fit_certainty_internal(position_fact->>'c'),'part',position_fact,
      'bike',jsonb_build_object('v',side,'s','request','c','verified'));
    ask := '¿Es para adelante o para atrás?';
    best := 0;
  end if;
  for u in select j from jsonb_array_elements(p_case->'unions') with ordinality t(j,n)
             where coalesce(j->>'family',p_case->>'family') = p_case->>'family'
               and j->>'is_active' is distinct from 'false'
             order by coalesce((j->>'place')::integer,n), n
  loop
    if part->'none' ? (u->>'field') or (side is not null and u->>'on_side' <> side) then continue; end if;
    k := u->>'fact';
    made := part->(u->>'field');
    facts := bike->k;
    if facts is null and k like '%{side}%' then
      facts := case when side in ('front','rear') then bike->replace(k,'{side}',side)
                    else public.fit_both_internal(bike->replace(k,'{side}','front'),bike->replace(k,'{side}','rear')) end;
    end if;
    known := case when facts is not null then public.fit_best_internal(facts) end;
    who := null;
    sure := null;
    if made->'v' is null or made->'v' in ('null','[]','""') then
      said := 'missing'; who := 'part';
    elsif known is null then
      said := 'missing'; who := 'bike';
    elsif known ? 'clash' then
      said := 'clash';
    else
      sure := least(public.fit_certainty_internal(made->>'c'),public.fit_certainty_internal(known->>'c'));
      accepted := public.fit_values_internal(made->'v',u->'reads');
      said := public.fit_compare_internal(accepted,known->'options',u->>'compares',coalesce((u->>'slack')::numeric,0));
      -- Traducir una etiqueta puede perder información. La coincidencia
      -- de la familia HG no certifica S frente a M, ni BB30 frente a PF30.
      if said = 'yes' and u->'confirm_detail' ? (known->>'v') and
          (known->>'field' is distinct from u->>'field' or known->'label' is distinct from made->'v') then
        said := 'maybe';
      end if;
      if said = 'no' and u->>'weight' is distinct from 'stops' then sure := least(sure,2); end if;
    end if;
    if side is null and u->>'on_side' is not null then
      -- No exigir a la vez los dos montajes de un adaptador reversible.
      if said in ('yes','no') then said := 'maybe'; end if;
      ask := '¿Es para adelante o para atrás?';
      best := 0;
    end if;
    checks := checks || jsonb_build_object('check',u->>'key','field',u->>'field','fact',k,
      'weight',u->>'weight','says',said,'who',who,'certainty',sure,
      'bike',coalesce(known->'clash',known - 'options'),'part',made,
      'why',u->>'says','solve',case when said <> 'yes' then u->>'solves' end);
    if said in ('clash','missing','maybe') or sure < 3 then
      priority := case u->>'weight' when 'stops' then 10 when 'limits' then 20 else 30 end
                + case when known is null or said = 'clash' then 0 when said in ('maybe','no') then 1
                       when known->>'c' <> 'verified' then 2 else 3 end;
      if (best is null or priority < best) and nullif(u->>'asks','') is not null then
        ask := u->>'asks'; best := priority;
      end if;
    end if;
  end loop;
  return public.fit_answer_internal('unions@1',checks,ask);
end $$;

-- La traducción agrupa en el mismo dato estándares que no se intercambian.
-- Para aprobarlos se necesita la etiqueta de la contraparte, además del grupo.
update public.fit_unions set confirm_detail = '["shimano_hg","shimano_hg_road_11"]'
 where field = 'cassette_spline_standard' and fact = 'freehubType';
update public.fit_unions set confirm_detail = '["bb30_pf30"]'
 where field = 'bb_shell_standard' and fact = 'bottomBracketFamily';
update public.fit_unions set confirm_detail = '["threaded_freewheel"]'
 where field = 'freewheel_thread_standard' and fact = 'freehubType';


CREATE OR REPLACE FUNCTION public.fit_tube_internal(p_case jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  size jsonb := public.fit_best_internal(p_case#>'{wheel,size}');
  width jsonb := public.fit_best_internal(p_case#>'{wheel,width}');
  hole jsonb := public.fit_best_internal(p_case#>'{wheel,valve}');
  shortest jsonb := public.fit_best_internal(p_case#>'{wheel,stem}');
  valve jsonb := public.fit_best_internal(p_case#>'{part,valve}');
  stem jsonb := public.fit_best_internal(p_case#>'{part,stem}');
  made jsonb := p_case#>'{part,rows}';
  -- Una medida pasada de pulgadas no rechaza por décimas.
  slack numeric := case when coalesce((width->>'approximate')::boolean, false) then 1 else 0 end;
  stretches constant numeric := 5;
  folds constant numeric := 3;
  checks jsonb := '[]';
  covers integer;
  close integer;
  said text;
  sure integer;  -- lo menos seguro de los dos lados
  ask text;
begin
  -- El diámetro y el ancho salen de una misma fila: mezclar el menor de una con el mayor de otra
  -- fue un error del motor anterior.
  if jsonb_typeof(made->'v') is distinct from 'array' or jsonb_array_length(made->'v') = 0 then
    checks := checks || jsonb_build_object('check', 'size', 'says', 'missing', 'who', 'part');
  elsif size is null then
    checks := checks || jsonb_build_object('check', 'size', 'says', 'missing', 'who', 'bike');
    ask := 'tire_size';
  elsif size ? 'clash' then
    checks := checks || jsonb_build_object('check', 'size', 'says', 'clash', 'bike', size->'clash');
    ask := 'tire_size';
  else
    sure := least(public.fit_certainty_internal(size->>'c'), public.fit_certainty_internal(made->>'c'));
    select count(*) filter (where rows.bsds @> array[bsd]),
           count(*) filter (where rows.bsds @> array[bsd] or bsd in (622, 630) and rows.bsds && array[622, 630]::numeric[])
      into covers, close
      from (select (option#>>'{}')::numeric as bsd from jsonb_array_elements(size->'options') option) options,
           (select array_agg((r->>'bsd')::numeric) as bsds from jsonb_array_elements(made->'v') r) rows;
    said := case when covers = jsonb_array_length(size->'options') then 'yes' when close = 0 then 'no' else 'maybe' end;
    checks := checks || jsonb_build_object('check', 'size', 'says', said, 'certainty', sure, 'bike', size - 'options',
      'part', (select jsonb_agg(distinct r->'bsd') from jsonb_array_elements(made->'v') r));
    if said = 'maybe' or public.fit_certainty_internal(size->>'c') < 3 then ask := 'tire_size'; end if;

    if said <> 'no' then
      if width is null then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'missing', 'who', 'bike');
        ask := 'tire_size';
      elsif width ? 'clash' then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'clash', 'bike', width->'clash');
        ask := 'tire_size';
      else
        -- Una fila vecina (622/630) sólo sugiere. Para cada combinación
        -- de diámetro y ancho se necesita una fila propia que acepte ambos.
        sure := least(public.fit_certainty_internal(size->>'c'), public.fit_certainty_internal(width->>'c'),
                      public.fit_certainty_internal(made->>'c'));
        select case when min(fit) = 2 then 'yes' when max(fit) = 0 then 'no' else 'maybe' end into said
          from (
            select d, w, max(case
              when (r->>'bsd')::numeric <> d then
                case when (r->>'bsd')::numeric in (622,630) and d in (622,630)
                          and w between (r->>'lo')::numeric - folds and (r->>'hi')::numeric + stretches then 1 else 0 end
              when w between (r->>'lo')::numeric - slack and (r->>'hi')::numeric + slack then 2
              when w between (r->>'lo')::numeric - folds and (r->>'hi')::numeric + stretches then 1
              else 0 end) as fit
              from (select jsonb_array_elements_text(size->'options')::numeric as d) diameters
              cross join (select jsonb_array_elements_text(width->'options')::numeric as w) widths
              cross join jsonb_array_elements(made->'v') r
             -- Un diámetro que la cámara no cubre ya lo dijo la medida: aquí no le quita puntos dos veces.
             where exists (select from jsonb_array_elements(made->'v') own
                            where (own->>'bsd')::numeric = d or (own->>'bsd')::numeric in (622,630) and d in (622,630))
             group by d,w
          ) combinations;
        if said = 'maybe' then ask := 'tire_size'; end if;
        checks := checks || jsonb_build_object('check', 'width', 'says', said, 'certainty', sure, 'bike', width - 'options',
          'part', (select jsonb_agg(jsonb_build_array(r->'bsd', r->'lo', r->'hi')) from jsonb_array_elements(made->'v') r));
        if public.fit_certainty_internal(width->>'c') < 3 then ask := coalesce(ask, 'tire_size'); end if;
      end if;
    end if;
  end if;

  if valve is null then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'missing', 'who', 'part');
  elsif hole is null then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'missing', 'who', 'bike');
    ask := coalesce(ask, 'valve');
  elsif valve ? 'clash' or hole ? 'clash' then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'clash');
    ask := coalesce(ask, 'valve');
  else
    sure := least(public.fit_certainty_internal(hole->>'c'), public.fit_certainty_internal(valve->>'c'));
    -- La auto y la inglesa ocupan el mismo agujero. Una fina entra ahí con su reductor; al revés no
    -- pasa sin agrandar la llanta.
    said := case when (hole->>'v' = 'presta') = (valve->>'v' = 'presta') then 'yes'
                 when valve->>'v' = 'presta' then 'with' else 'no' end;
    checks := checks || jsonb_strip_nulls(jsonb_build_object('check', 'valve', 'says', said, 'certainty', sure,
      'bike', hole - 'options', 'part', valve - 'options', 'needs', case said when 'with' then 'valve_reducer' end));
    if public.fit_certainty_internal(hole->>'c') < 3 then ask := coalesce(ask, 'valve'); end if;
  end if;

  if shortest is not null and stem is not null and not (shortest ? 'clash') and not (stem ? 'clash') then
    sure := least(public.fit_certainty_internal(shortest->>'c'), public.fit_certainty_internal(stem->>'c'));
    checks := checks || jsonb_build_object('check', 'stem', 'certainty', sure, 'bike', shortest - 'options', 'part', stem - 'options',
      'says', case when (stem->>'v')::numeric >= (shortest->>'v')::numeric then 'yes' else 'no' end);
    if public.fit_certainty_internal(shortest->>'c') < 3 then ask := coalesce(ask, 'stem'); end if;
  end if;

  return public.fit_answer_internal('tube@1', checks, ask);
end;
$function$;
CREATE OR REPLACE FUNCTION public.fit_judge_internal(p_case jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select case p_case->>'family' when 'tube' then public.fit_tube_internal(p_case) when 'chain' then public.fit_chain_internal(p_case)
    else case when p_case ? 'unions' then public.fit_by_union_internal(p_case) end end
$function$;


-- Una sola reconstrucción por bici. La sobrecarga sin lugar ni lado conserva
-- la identidad de la pieza, incluso si su ficha está vacía. Hace falta para
-- distinguir un cassette de una rueda libre, que ocupan el mismo lugar.
create or replace function public.fit_carried_internal(
  p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamptz)
returns table(product_id uuid, family text, slot_key text, side text, fresh boolean, job_id uuid)
language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  with incoming as materialized (
    select i.product_id, b.template_key as family, a.slot_key,
           case when i.location_key in ('front','rear') then i.location_key end as side,
           true as fresh, j.job_id
      from public.bike_jobs_internal(p_tenant_id,array[p_bike_id]) j
      join public.mechanic_job_items i on i.tenant_id = p_tenant_id and i.job_id = j.job_id
       and i.job_bike_id is not distinct from j.job_bike_id
      join public.product_spec_bindings_internal_v1 b on b.tenant_id = p_tenant_id and b.product_id = i.product_id
      cross join lateral public.bike_part_of_family_internal(b.technical_family) a
     where p_job_id is not null and j.job_id = p_job_id and j.bike_id = p_bike_id
       and coalesce(i.item_type,'') <> 'service' and i.service_product_id is null
       and not public.job_part_left_pending_v1(p_tenant_id,j.job_id,j.job_bike_id,i.product_id)
  ), installed as (
    select i.product_id, b.template_key as family, i.slot_key,
           case when i.system_key like 'front\_%' then 'front' when i.system_key like 'rear\_%' then 'rear' end as side,
           false as fresh, i.job_id
      from public.bike_parts_internal(p_tenant_id,array[p_bike_id]) i
      join public.product_spec_bindings_internal_v1 b on b.tenant_id = p_tenant_id and b.product_id = i.product_id
     where i.bike_id = p_bike_id and i.job_id is distinct from p_job_id
       and i.put_at < coalesce(p_at,now()) and (i.gone_at is null or i.gone_at >= coalesce(p_at,now()))
  )
  select * from incoming
  union all
  select s.* from installed s where not exists (
    select from incoming n where n.slot_key = s.slot_key and n.side is not distinct from s.side)
$$;

-- El lector anterior conserva su firma para fit_wheel_internal y fit_drive_internal.
create or replace function public.fit_carried_internal(
  p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamptz, p_slot text, p_side text)
returns table(facts jsonb, fresh boolean)
language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  with held as materialized (
    select c.product_id,c.fresh from public.fit_carried_internal(p_tenant_id,p_bike_id,p_job_id,p_at) c
     where c.slot_key = p_slot and (p_side is null or c.side is null or c.side = p_side)
  )
  select f.facts,h.fresh from held h
    join public.product_fit_facts_internal(p_tenant_id,array(select product_id from held)) f on f.product_id = h.product_id
   where h.fresh or not exists (select from held where fresh)
$$;

-- Forma común para el tablero y el examen. No se confunde un requisito que
-- todavía no se puede evaluar (NULL) con un campo que no corresponde (false).
create or replace function public.fit_part_internal(p_family text, p_facts jsonb, p_when jsonb)
returns jsonb language plpgsql stable set search_path = pg_catalog, pg_temp as $$
declare
  f jsonb := coalesce(p_facts,'{}');
  vals jsonb;
  skipped jsonb;
  rows_made jsonb;
  kind text;
begin
  if p_family = 'chain' then return jsonb_strip_nulls(jsonb_build_object('speeds',f->'chain_speeds')); end if;
  if p_family = 'tube' then
    select jsonb_agg(jsonb_build_object('bsd',(r#>>'{values,bead_seat_diameter_mm}')::numeric,
          'lo',(r#>>'{values,width_min_mm}')::numeric,'hi',(r#>>'{values,width_max_mm}')::numeric))
      into rows_made
      from jsonb_array_elements(case when jsonb_typeof(f#>'{tube_fit_rows,v,rows}') = 'array'
                                    then f#>'{tube_fit_rows,v,rows}' end) r
     where r#>>'{values,bead_seat_diameter_mm}' ~ '^\d+(\.\d+)?$'
       and r#>>'{values,width_min_mm}' ~ '^\d+(\.\d+)?$' and r#>>'{values,width_max_mm}' ~ '^\d+(\.\d+)?$';
    kind := public.assistant_tube_measure_internal_v1(f#>>'{valve_standard,v}')->>'valve';
    return jsonb_strip_nulls(jsonb_build_object(
      'rows',case when rows_made is not null then f->'tube_fit_rows' || jsonb_build_object('v',rows_made) end,
      'valve',case when kind is not null then jsonb_build_array(f->'valve_standard' || jsonb_build_object('v',kind)) end,
      'stem',case when f ? 'valve_length_mm_value' then jsonb_build_array(f->'valve_length_mm_value') end));
  end if;
  if jsonb_typeof(p_when) = 'object' and p_when <> '{}' then
    select jsonb_object_agg(k,v->'v') into vals from jsonb_each(f) t(k,v);
    select jsonb_agg(k order by k) into skipped from jsonb_each(p_when) t(k,expr)
     where expr->>'kind' <> 'always' and public.spec_template_condition_internal_v1(expr,coalesce(vals,'{}')) is false;
  end if;
  return f || jsonb_build_object('none',coalesce(skipped,'[]'));
end $$;

create or replace function public.fit_parts_internal(p_tenant_id uuid,p_family text,p_product_ids uuid[])
returns table(product_id uuid,part jsonb)
language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  select b.product_id, public.fit_part_internal(p_family,f.facts,t.form_contract->'allowed_when')
    from public.product_spec_bindings_internal_v1 b
    join public.spec_templates t on t.id = b.template_id and (t.tenant_id is null or t.tenant_id = p_tenant_id)
    left join public.product_fit_facts_internal(p_tenant_id,p_product_ids) f on f.product_id = b.product_id
   where b.tenant_id = p_tenant_id and b.product_id = any(p_product_ids) and b.template_key = p_family
$$;

-- p_catalog agrega el catálogo al mismo lote que lo instalado. Los productos
-- sin ficha llena siguen en el denominador y las piezas retiradas de la venta
-- todavía pueden decir cómo es la bici.
create or replace function public.fit_load_internal(
  p_tenant_id uuid,p_bike_id uuid,p_job_id uuid,p_at timestamptz,p_catalog boolean)
returns table(product_id uuid,family text,facts jsonb,worn jsonb,for_sale boolean,
              name text,price numeric,stock integer,allowed_when jsonb,family_name text)
language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  with held as materialized (
    select c.product_id, jsonb_agg(to_jsonb(c)) as worn
      from public.fit_carried_internal(p_tenant_id,p_bike_id,p_job_id,p_at) c group by c.product_id
  ), products as materialized (
    select p.id,b.template_key,h.worn,p.is_active and not coalesce(p.is_service,false) as sale,
           p.name,p.price,greatest(p.inventory_qty,0)::integer as stock,t.form_contract->'allowed_when' as conditions,t.name as title
      from public.products p
      join public.product_spec_bindings_internal_v1 b on b.tenant_id = p_tenant_id and b.product_id = p.id
      join public.spec_templates t on t.id = b.template_id and (t.tenant_id is null or t.tenant_id = p_tenant_id)
      left join held h on h.product_id = p.id
     where p.tenant_id = p_tenant_id and (h.product_id is not null or
            (p_catalog and p.is_active and not coalesce(p.is_service,false)))
       and exists (select from public.bikes k where k.tenant_id = p_tenant_id and k.id = p_bike_id)
  )
  select p.id,p.template_key,coalesce(f.facts,'{}'),p.worn,p.sale,p.name,p.price,p.stock,p.conditions,p.title
    from products p left join public.product_fit_facts_internal(p_tenant_id,array(select id from products)) f on f.product_id = p.id
$$;

-- Lo que dice cada fuente, antes de descartar las que dependen de la pieza
-- que vamos a juzgar. Las claves aquí son las reales, p. ej. rearWheelBsdMm.
create or replace function public.fit_sources_internal(
  p_tenant_id uuid,p_bike_id uuid,p_job_id uuid,p_at timestamptz,p_worn jsonb)
returns jsonb language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  with bike as materialized (
    select b.wheel_size,b.bike_type,coalesce(p.technical_profile,'{}') as sheet
      from public.bikes b left join public.bike_profiles p on p.tenant_id = p_tenant_id and p.bike_id = b.id
     where b.tenant_id = p_tenant_id and b.id = p_bike_id
  ), sides(side) as (values ('front'),('rear')),
  held as materialized (
    select w.*,coalesce(w.side,case coalesce(w.f#>>'{hub_package_position,v}',w.f#>>'{wheel_position,v}',w.f#>>'{brake_position,v}')
                           when 'Delantera' then 'front' when 'Trasera' then 'rear'
                           when 'Delantero' then 'front' when 'Trasero' then 'rear' end) as at_side,
           jsonb_build_object('product',w.product_id,'job',w.job_id,'family',w.family,'slot',w.slot_key) as origin
      from jsonb_to_recordset(p_worn) w(product_id uuid,job_id uuid,family text,slot_key text,side text,fresh boolean,f jsonb)
     where exists (select from bike)
  ), rules as materialized (
    select u.*,replace(u.fact,'{side}',s.side) as k
      from public.fit_unions u cross join sides s
     where u.is_active and (u.fact like '%{side}%' or s.side = 'front')
  ), other_fields(family,field,k,dict) as (
    -- Segundas fichas que registran el mismo dato, además de la contraparte
    -- principal de cada unión. Las traducciones dependen del campo de origen.
    select with_family,with_field,k,case when with_field = field then reads end from rules where with_family is not null
    union
    -- La pieza que sale es la mejor pista de la que entra: su propia medida dice cómo es el lugar donde iba.
    select family,field,k,reads from rules where compares in ('same','in_list')
    union
    select * from (values
      ('freewheel','sprocket_count','rearCogCount',null::jsonb),
      ('chain','chain_speeds','rearCogCount',null),
      ('freewheel','largest_cog_teeth','largestCogTeeth',null),
      ('brake_shift_combined_control','shifter_indexed_positions','rearCogCount',null),
      ('crank_arm','pedal_thread','pedalThread',null),
      ('freewheel','chain_width_family','chainWidthFamily',null),
      ('fixed_cog','chain_width_family','chainWidthFamily',null)
    ) extra
    union
    select e.family,e.field,s.side || e.suffix,e.dict from sides s cross join (values
      ('mechanical_disc_brake','pad_shape_code','BrakePadShape',null::jsonb),
      ('brake_caliper','pad_shape_code','BrakePadShape',null),
      ('brake_caliper','fluid_type','BrakeFluidType',null),
      ('mechanical_disc_brake','cable_pull_required','BrakeCablePull',null),
      ('rim_brake','cable_pull_required','BrakeCablePull',null),
      ('wheel','bead_seat_diameter_mm','WheelBsdMm',null),
      ('wheel','spoke_hole_count','SpokeHoles',null)
    ) e(family,field,suffix,dict)
  ), maps as materialized (
    select o.family,o.field,o.k,
           coalesce((select r.reads from rules r where r.k = o.k and r.family = o.family
                      and r.field = o.field and r.reads <> '{}' order by r.place limit 1), o.dict,
                    (select r.reads from rules r where r.k = o.k and r.field = o.field
                      and r.reads <> '{}' order by r.place limit 1),'{}') as dict
      from other_fields o
  ), links as (
    -- Un enlace de la ficha que se queda también sirve si la unión no conoce
    -- esa ficha. Respetar lado, condición, constante y escala del enlace.
    select h.*,l.bike_fact_key as k,l.spec_key as field,
           case when l.constant_value is not null then
             jsonb_build_object('v',l.constant_value,'s','family','c',coalesce(test.item->>'c','declared'))
             else h.f->l.spec_key end as item,
           l.value_map as dict
      from held h join public.bike_fact_spec_links l on (l.template_key is null or h.family = l.template_key)
       and (l.position = 'none' or h.at_side is null or h.at_side = l.position)
      cross join bike b
      cross join lateral (select h.f->(l.product_condition->>'spec_key') as item) test
     where (l.requires_fact_key is null or (b.sheet->'values'->>l.requires_fact_key) = any(l.requires_fact_values))
       and (l.product_condition is null or case
         when test.item is null then coalesce((l.product_condition->>'missing_ok')::boolean,false)
         when l.product_condition ? 'values' then (l.product_condition->'values') ? (test.item->>'v')
         when test.item->>'v' ~ '^\d+(\.\d+)?$' then (test.item->>'v')::numeric between
              (l.product_condition->>'min')::numeric and (l.product_condition->>'max')::numeric else false end)
       and (l.max_value = 0 or case when h.f#>>array[l.spec_key,'v'] ~ '^\d+(\.\d+)?$'
            then (h.f#>>array[l.spec_key,'v'])::numeric between l.min_value and l.max_value else false end)
  ), readings as (
    select h.*,m.k,m.field,h.f->m.field as item,m.dict
      from held h join maps m on m.family = h.family
     where h.f ? m.field
    union all
    select * from links where item is not null and k <> 'drivetrainConfig'
  ), translated as materialized (
    select r.*,public.fit_values_internal(r.item->'v',r.dict) as vals
      from readings r
     where (r.at_side is null or r.k !~ '^(front|rear)(Wheel|Tire|Hub|Axle|Spoke|Rotor|Brake|RimPad)' or r.k like r.at_side || '%')
       and (r.k <> 'freehubType' or r.at_side is distinct from 'front')
  ), actual as (
    select distinct k,case when fresh then 1 else 2 end as turn,
           origin || item || jsonb_build_object('field',field,'label',item->'v',
             'v',case when jsonb_array_length(vals)=1 then vals->0 else vals end,
             'c',case when at_side is null and k ~ '^(front|rear)(Wheel|Tire|Hub|Axle|Spoke|Rotor|Brake|RimPad)'
                           and family not in ('fork','frame') then 'suggested' else item->>'c' end) as fact
      from translated
     where vals is not null and (k = 'chainWidthFamily' or not exists (
             select from jsonb_array_elements(vals) v where not public.bike_fact_valid_internal(k,v)))
    union all
    select 'rearCogCount',case when fresh then 1 else 2 end,origin || (f->'single_cog_teeth') || '{"v":1}'
      from held where family = 'fixed_cog' and f ? 'single_cog_teeth'
    union all
    select s.side || case v.key when 'size' then 'WheelBsdMm' else 'TireWidthMm' end,
           case when h.fresh then 1 else 2 end,h.origin || v.value ||
           case when h.at_side is null then '{"c":"suggested"}'::jsonb else '{}' end
      from held h join sides s on h.at_side is null or h.at_side = s.side
      cross join lateral jsonb_each(case when h.f ? 'tire_etrto' then
        public.fit_tire_size_internal(h.f#>>'{tire_etrto,v}',h.f#>>'{tire_etrto,c}',h.f#>>'{tire_etrto,s}')
        when h.f ? 'tire_width_mm' then jsonb_build_object('width',h.f->'tire_width_mm' || '{"approximate":true}') end) v
     where h.family = 'tire'
  ), profile as materialized (
    select e.key,e.value,b.sheet->'sources'->>e.key as source,r.because,
           case when b.sheet->'confirmed'->>e.key = 'true' then 'verified'
                when b.sheet->'sources'->>e.key in ('mechanic','part_change','history') then 'declared'
                else 'suggested' end as grade,
           array_remove(array[p.template_key,q.template_key],null) as written_by
      from bike b
      cross join lateral jsonb_each(case when jsonb_typeof(b.sheet->'values')='object' then b.sheet->'values' else '{}' end) e
      left join public.bike_fact_reasons r on r.tenant_id = p_tenant_id and r.bike_id = p_bike_id and r.fact_key = e.key
      left join public.product_spec_bindings_internal_v1 p on p.tenant_id = p_tenant_id and p.product_id =
        case when r.because->>'product' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (r.because->>'product')::uuid end
      left join public.product_spec_bindings_internal_v1 q on q.tenant_id = p_tenant_id and q.product_id =
        case when r.because->>'with' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (r.because->>'with')::uuid end
      left join public.mechanic_jobs j on j.tenant_id = p_tenant_id and j.id =
        case when r.because->>'job' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (r.because->>'job')::uuid end
     where (p_job_id is null or r.because->>'job' is distinct from p_job_id::text)
       and (r.because is not null or coalesce(p_at,now()) > now() - interval '1 day'
            or b.sheet->'sources'->>e.key is distinct from 'job_completion')
       and (j.id is null or coalesce(j.completed_at,j.delivered_at,j.arrival_date,j.created_at) < coalesce(p_at,now()))
  ), sheet_data as (
    select p.*,v.k,v.v from profile p
    cross join lateral (
      -- Fichas antiguas también guardan una medida como texto, p. ej. "73.0".
      select p.key,case when jsonb_typeof(p.value)='string'
                          and p.value#>>'{}' ~ '^[0-9]{1,6}([.][0-9]{1,6})?$'
                        then to_jsonb((p.value#>>'{}')::numeric) else p.value end
       where p.key <> 'drivetrainConfig'
      union all
      select 'rearCogCount',to_jsonb(case when p.value#>>'{}'='singlespeed' then 1
            else substring(p.value#>>'{}' from 'x([0-9]{1,2})$')::integer end) where p.key='drivetrainConfig'
      union all
      select 'frontChainringCount',to_jsonb(case when p.value#>>'{}'='singlespeed' then 1
            else substring(p.value#>>'{}' from '^([1-3])x')::integer end) where p.key='drivetrainConfig'
    ) v(k,v)
    where p.key <> 'drivetrainConfig' or public.bike_fact_valid_internal(p.key,p.value)
  ), everything as (
    select * from actual
    union all
    -- Una contraparte nueva sin medida deja la medida pendiente. La ficha de
    -- ayer tampoco puede completar el estriado que falta en una maza nueva.
    select distinct m.k,1,h.origin || '{"pending":true}'
      from held h join (
        select family,k from maps
        union select 'tire','frontTireWidthMm'
        union select 'tire','rearTireWidthMm'
      ) m on m.family = h.family
     where h.fresh and (h.at_side is null or m.k !~ '^(front|rear)(Wheel|Tire|Hub|Axle|Spoke|Rotor|Brake|RimPad)'
                        or m.k like h.at_side || '%')
       and (m.k <> 'freehubType' or h.at_side is distinct from 'front')
       and not (m.k = 'rearCogCount' and h.f#>>'{shifter_position,v}' = 'Izquierdo (delantero)' and h.f ? 'shifter_position')
    union all
    select k,3,jsonb_strip_nulls(jsonb_build_object('v',v,'s',coalesce(source,'profile'),'c',grade,'because',because,
             'written_by',written_by,'raw',case when key <> k then value end))
      from sheet_data where v is not null and v not in ('[]','null')
       and not exists (select from jsonb_array_elements(case when jsonb_typeof(v)='array' then v else jsonb_build_array(v) end) x
                        where not public.bike_fact_valid_internal(k,x))
    union all
    select s.side || case v.key when 'size' then 'WheelBsdMm' else 'TireWidthMm' end,4,v.value
      from bike b cross join sides s cross join lateral jsonb_each(public.fit_tire_size_internal(
        b.sheet#>>'{photoObservations,tires}',case when b.sheet->'confirmedObservations' ? 'tires'
        then 'verified' else 'suggested' end,'photo')) v
     where b.sheet#>>'{photoObservations,tires}' is not null
    union all
    select s.side || g.k,5,jsonb_strip_nulls(jsonb_build_object('v',g.v,'s','wheel_size','c','suggested',
                                              'raw',b.wheel_size,'approximate',g.approx))
      from bike b cross join sides s cross join lateral (values
        ('WheelBsdMm',case when b.wheel_size = '26"' and b.bike_type in ('mountain','mountain_hardtail') then '559'::jsonb
                           else public.fit_wheel_sizes_internal(b.wheel_size) end,null::boolean),
        ('TireWidthMm',public.fit_tire_widths_internal(b.wheel_size),true)) g(k,v,approx)
     where g.v is not null
  )
  select coalesce(jsonb_object_agg(k,facts),'{}') from (
    select k,jsonb_agg(fact || jsonb_build_object('turn',turn) order by turn,fact) as facts
      from everything where fact ? 'v' or fact ? 'pending' group by k
  ) grouped
$$;

-- Claves para las dos comparaciones especializadas y las uniones comunes.
-- En una cámara el largo mínimo sólo interviene cuando la llanta lo exige.
create or replace function public.fit_rules_internal(p_family text,p_side text)
returns jsonb language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  select coalesce(jsonb_agg(rule order by n),'[]') from (
    select to_jsonb(u) as rule,u.place as n from public.fit_unions u
     where u.family = p_family and u.is_active and (coalesce(p_side,'') not in ('front','rear') or u.on_side is null or u.on_side = p_side)
    union all
    select jsonb_build_object('key',k,'fact',fact,'weight',weight,'asks',ask,'place',n,'optional',optional),n
      from (values
        ('tube',1,'size','{side}WheelBsdMm','stops','¿Qué medida con guion dice el costado del neumático?',false),
        ('tube',2,'width','{side}TireWidthMm','stops','¿Qué medida con guion dice el costado del neumático?',false),
        ('tube',3,'valve','valveType','stops','¿Me mandas una foto de la válvula sin tapa?',false),
        ('tube',4,'stem','{side}MinValveLengthMm','limits','¿Cuánto debe medir la válvula para alcanzar a inflar?',true),
        ('chain',1,'rear','rearCogCount','stops','¿Cuántos piñones cuentas atrás?',false),
        ('chain',2,'cog_width','chainWidthFamily','limits','¿Qué ancho dice el piñón?',true)
      ) v(family,n,k,fact,weight,ask,optional) where family = p_family
  ) rules
$$;

create or replace function public.fit_pick_internal(p_family text,p_side text,p_rules jsonb,p_sources jsonb)
returns jsonb language sql immutable set search_path = pg_catalog, pg_temp as $$
  with wanted as (
    select distinct r->>'fact' as k,
           case when r->>'fact' like '%{side}%' then s.side else '' end as side
      from jsonb_array_elements(p_rules) r cross join (values ('front'),('rear')) s(side)
     where p_side is null or p_side = s.side
  ), candidates as (
    select w.*,case when took.place and x->>'c' = 'verified' then x || '{"c":"declared"}' else x end as x,(x->>'turn')::integer as turn
      from wanted w cross join lateral jsonb_array_elements(p_sources->replace(w.k,'{side}',w.side)) x
      cross join lateral (select coalesce(x->>'family' = any (same.place) or x->'written_by' ?| same.place, false) as place
        from (select case when p_family in ('cassette','freewheel','fixed_cog') then array['cassette','freewheel','fixed_cog']
                          when p_family in ('hub','wheel') then array['hub','wheel'] else array[p_family] end as place) same) took
     where (p_family <> 'chain' or coalesce(x->>'family','') not in ('shifter','brake_shift_combined_control'))
       -- Las velocidades de una cadena dicen qué cadena iba, no cuántos piñones hay: la misma va en 6, 7 y 8.
       and (p_family = 'chain' or x->>'family' is distinct from 'chain')
       -- La pieza que se está juzgando no se confirma sola. La que ocupaba su lugar antes sí dice cómo es ese lugar,
       -- pero nunca como verificado: pudo estar mal puesta.
       and not (took.place and (x->>'turn')::integer = 1)
  ), chosen as (
    select k,side,jsonb_agg(x - 'turn' - 'written_by' order by case when jsonb_typeof(x->'v')='array' then jsonb_array_length(x->'v') else 1 end,x)
             filter (where x ? 'v') as facts
      from (select *,min(turn) over (partition by k,side) as first_turn from candidates) ranked
     where turn = first_turn group by k,side
  )
  select coalesce(jsonb_object_agg(k,v),'{}') from (
    select k,case when p_side is null and k like '%{side}%'
              then public.fit_both_internal(m->'front',m->'rear') else m->coalesce(p_side,'') end as v
      from (select k,jsonb_object_agg(case when side='' then coalesce(p_side,'') else side end,facts) as m
              from chosen where facts is not null group by k) per_side
  ) answer where v is not null
$$;

create or replace function public.fit_known_internal(
  p_tenant_id uuid,p_family text,p_bike_id uuid,p_side text,p_job_id uuid,p_at timestamptz)
returns jsonb language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  select public.fit_pick_internal(p_family,case when p_side in ('front','rear') then p_side end,public.fit_rules_internal(p_family,p_side),
    public.fit_sources_internal(p_tenant_id,p_bike_id,p_job_id,p_at,jsonb_agg(w || jsonb_build_object('f',l.facts))))
    from public.fit_load_internal(p_tenant_id,p_bike_id,p_job_id,p_at,false) l
    cross join lateral jsonb_array_elements(l.worn) w
$$;

create or replace function public.fit_case_internal(p_family text,p_side text,p_rules jsonb,p_known jsonb)
returns jsonb language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case p_family
    when 'tube' then jsonb_build_object('wheel',jsonb_strip_nulls(jsonb_build_object('side',p_side,
           'size',p_known->'{side}WheelBsdMm','width',p_known->'{side}TireWidthMm',
           -- La válvula que usa dice qué agujero tiene la llanta, sin haberlo medido.
           'valve',(select jsonb_agg(case when x->>'c' = 'verified' then x || '{"c":"declared"}' else x end order by n)
                      from jsonb_array_elements(p_known->'valveType') with ordinality v(x,n)),
           'stem',p_known->'{side}MinValveLengthMm')))
    when 'chain' then jsonb_build_object('drive',jsonb_strip_nulls(jsonb_build_object(
           -- De 4 a 8 piñones es la misma cadena: «7 u 8» alcanza para elegirla.
           'rear',(select jsonb_agg(case when jsonb_typeof(x->'v') = 'array'
                                         then x || jsonb_build_object('v',(select max(v::numeric) from jsonb_array_elements_text(x->'v') v)) else x end order by n)
                     from jsonb_array_elements(p_known->'rearCogCount') with ordinality r(x,n)
                    where jsonb_typeof(x->'v') <> 'array'
                       or not exists (select from jsonb_array_elements_text(x->'v') v where v::numeric not between 4 and 8)),
           'cog_width',p_known->'chainWidthFamily')))
    else jsonb_build_object('bike',p_known,'unions',p_rules,'side',p_side) end
$$;

create or replace function public.fit_bike_internal(
  p_tenant_id uuid,p_family text,p_bike_id uuid,p_side text,p_job_id uuid,p_at timestamptz)
returns jsonb language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  select public.fit_case_internal(p_family,p_side,public.fit_rules_internal(p_family,p_side),
             public.fit_known_internal(p_tenant_id,p_family,p_bike_id,p_side,p_job_id,p_at))
    from public.bikes b where b.tenant_id = p_tenant_id and b.id = p_bike_id
$$;

-- Vista breve del mesón. El texto usa los mismos valores elegidos para el
-- cálculo. Las pruebas, incluidos los conflictos y sus fuentes, van en known.
create or replace function public.fit_phrase_internal(p_key text,p_v jsonb,p_reads jsonb)
returns text language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  shown text;
  token text := p_v#>>'{}';
begin
  if token is null then return null; end if;
  if jsonb_typeof(p_v) = 'array' then
    select string_agg(public.fit_phrase_internal(p_key,v,p_reads),' / ' order by n) into shown
      from jsonb_array_elements(p_v) with ordinality a(v,n);
    return shown;
  end if;
  if token ~ '^\d+(\.\d+)?$' then token := replace(trim_scale(token::numeric)::text,'.',','); end if;
  if p_key = 'rearCogCount' then return token || case token when '1' then ' piñón' else ' piñones' end; end if;
  if p_key = 'frontChainringCount' then return token || case token when '1' then ' plato' else ' platos' end; end if;
  if p_key like '%SpokeHoles' then return token || ' hoyos'; end if;
  if p_key like '%WheelBsdMm' then return token; end if;
  if p_key like '%RotorPadCompounds' then return token; end if;
  if p_key like '%Mm' then return token || ' mm'; end if;
  if p_key like '%Teeth' then return token || ' dientes'; end if;
  if p_key = 'pedalThread' then return 'Rosca ' || token || '″'; end if;
  if p_key = 'steererThreaded' then return case token when 'true' then 'Con hilo' else 'Sin hilo' end; end if;
  shown := case token when 'shimano_hg' then 'HG' when 'shimano_hg_road_11' then 'HG ruta'
    when 'sram_dub' then 'SRAM DUB' when 'sram_gxp' then 'SRAM GXP' when 'hollowtech_24' then 'Integrado de 24 mm'
    when 'campagnolo_n3w' then 'Campagnolo N3W' when 'sram_xd' then 'SRAM XD' when 'sram_xdr' then 'SRAM XDR'
    when 'bb30_pf30' then 'BB30 o PF30' when 'pressfit' then 'Caja a presión'
    when 'microspline' then 'Micro Spline' when 'threaded_freewheel' then 'Piñón de rosca'
    when 'fixed_threaded' then 'Piñón fijo' when 'bsa_threaded' then 'Caja BSA'
    when 'square_taper' then 'Cuadrado' when 'square_jis' then 'Cuadrado JIS' when 'square_iso' then 'Cuadrado ISO'
    when 'presta' then 'Francesa' when 'schrader' then 'Auto' when 'dunlop' then 'Inglesa'
    when 'six_bolt' then '6 pernos' when 'centerlock' then 'Center Lock' end;
  if shown is null then
    select min(key) into shown from jsonb_each(p_reads) where value = p_v having count(*) = 1;
    if shown ~ '^[0-9]+([.][0-9]+)?$' then shown := replace(shown,'.',',') || ' mm'; end if;
  end if;
  return coalesce(shown,case when token !~ '^catalog_' then replace(token,'_',' ') end);
end $$;

create or replace function public.fit_brief_internal(p_family text,p_rules jsonb,p_known jsonb,p_applied jsonb,p_brake text)
returns jsonb language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  u jsonb;
  k text;
  h jsonb;
  seen jsonb := '{}';
  missing jsonb := '[]';
  unconfirmed jsonb := '[]';
  phrase text;
  pieces text[] := '{}';
  question text;
  certainty integer := 3;
  disc boolean := p_known ?| array['{side}BrakePadShape','{side}RotorPadCompounds'];
  rim boolean := p_known ? '{side}RimPadStudType';
begin
  if p_family='brake_pad' and not disc and not rim then
    disc := coalesce(p_brake in ('mechanical_disc','hydraulic_disc'),false);
    rim := coalesce(p_brake = 'rim',false);
    if not disc and not rim and p_applied ? 'patin-fijacion' and p_applied ? 'pastilla-forma' then
      question := '¿Frena en el disco o en la llanta?';
    end if;
  end if;
  for u in select j from jsonb_array_elements(p_rules) j
            order by case j->>'weight' when 'stops' then 1 when 'limits' then 2 else 3 end,(j->>'place')::integer
  loop
    k := u->>'fact';
    -- No preguntar por un campo que ningún producto del grupo utiliza,
    -- ni por la fijación del patín si se está viendo un freno de disco.
    if u ? 'field' and not (p_applied ? (u->>'key')) then continue; end if;
    if p_family='brake_pad' and disc <> rim and (k='{side}RimPadStudType') <> rim then continue; end if;
    if seen ? k or missing ? k then continue; end if;
    h := public.fit_best_internal(p_known->k);
    if h is null and u->>'optional' = 'true' then continue; end if;
    if h is null then
      missing := missing || to_jsonb(k);
      question := coalesce(question,u->>'asks');
    else
      seen := seen || jsonb_build_object(k,h - 'options');
      certainty := least(certainty,public.fit_certainty_internal(h->>'c'));
      if h ? 'clash' or h->>'c' is distinct from 'verified' or jsonb_array_length(h->'options') > 1
         or (u->'confirm_detail' ? (h->>'v') and h->>'field' is distinct from u->>'field') then
        unconfirmed := unconfirmed || to_jsonb(k);
        question := coalesce(question,u->>'asks');
      end if;
      if k like '%TireWidthMm' and h->>'approximate' = 'true' and jsonb_array_length(h->'options') > 1 then
        select replace(trim_scale(min(v::numeric))::text,'.',',') || ' a ' ||
               replace(trim_scale(max(v::numeric))::text,'.',',') || ' mm' into phrase
          from jsonb_array_elements_text(h->'options') v;
      else
        phrase := public.fit_phrase_internal(k,h->'v',u->'reads');
      end if;
      if phrase is not null and not (phrase = any(pieces)) then pieces := array_append(pieces,phrase); end if;
    end if;
  end loop;
  if p_family = 'bottom_bracket' and jsonb_typeof(seen#>'{bbShellWidthMm,v}')='number'
     and jsonb_typeof(seen#>'{spindleLengthMm,v}')='number' then
    phrase := 'Motor ' || replace(trim_scale((seen#>>'{bbShellWidthMm,v}')::numeric)::text,'.',',') ||
      ' × ' || replace(trim_scale((seen#>>'{spindleLengthMm,v}')::numeric)::text,'.',',');
    phrase := concat_ws(', ',phrase,public.fit_phrase_internal('spindleInterface',seen#>'{spindleInterface,v}','{}'));
  else
    phrase := nullif(array_to_string(pieces[1:3],' · '),'');
  end if;
  if p_family = 'chain' and jsonb_typeof(seen#>'{rearCogCount,v}') = 'array' then
    question := '¿Cuántos piñones cuentas atrás?';
  elsif p_family = 'chain' and seen#>>'{rearCogCount,v}' in ('12','13','14') then
    missing := missing || '["drivetrainPlatform"]';
    question := coalesce(question,'¿Qué modelo de cadena o de cassette lleva?');
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'summary',coalesce(phrase,case when p_rules = '[]' then 'Sin regla de calce' else 'Por confirmar' end),
    'known',seen,'missing',missing,'unconfirmed',unconfirmed,'ask',question,
    'certainty',case when seen='{}' then 0 else certainty end));
end $$;


CREATE OR REPLACE FUNCTION public.fit_exam_internal(p_tenant_id uuid, p_family text, p_since timestamp with time zone)
 RETURNS TABLE(job_number text, line_id uuid, product_id uuid, answer jsonb, better integer, alike integer, against integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  with chosen as (
    select j.job_number, i.id, i.product_id, coalesce(j.arrival_date, j.created_at) as at,
           public.fit_bike_internal(p_tenant_id, p_family, coalesce(jb.bike_id, j.bike_id),
             case when i.location_key in ('front', 'rear') then i.location_key end, j.id, coalesce(j.arrival_date, j.created_at)) as bike
      from public.mechanic_job_items i
      join public.mechanic_jobs j on j.id = i.job_id and j.tenant_id = i.tenant_id
      join public.product_spec_bindings_internal_v1 b on b.product_id = i.product_id and b.tenant_id = i.tenant_id and b.template_key = p_family
      left join public.mechanic_job_bikes jb on jb.id = i.job_bike_id and jb.job_id = j.id and jb.tenant_id = i.tenant_id
     where i.tenant_id = p_tenant_id and j.deleted_at is null and j.status in ('FINALIZADO', 'ENTREGADO')
       and coalesce(j.arrival_date, j.created_at) >= p_since
       -- Una línea de General no es de ninguna bici.
       and coalesce(jb.bike_id, case when not exists (select from public.mechanic_job_bikes own where own.tenant_id = p_tenant_id and own.job_id = j.id) then j.bike_id end) is not null
  ), parts as (
    select t.product_id, t.part from public.fit_parts_internal(p_tenant_id, p_family, array(
      select b.product_id from public.product_spec_bindings_internal_v1 b join public.products p on p.id = b.product_id and p.tenant_id = b.tenant_id
       where b.tenant_id = p_tenant_id and b.template_key = p_family and p.is_active
      union select c.product_id from chosen c)) t
  ), bikes as (
    select distinct bike from chosen
  ), judged as materialized (
    select k.bike, t.product_id, public.fit_judge_internal(k.bike || jsonb_build_object('family', p_family, 'part', t.part)) as answer
      from bikes k cross join parts t
  ), scored as (
    select *, case answer->>'agrees' when 'true' then 100 when 'false' then -100 else 0 end
              + (select count(*) from jsonb_array_elements(answer->'checks') x where x->>'says' in ('yes', 'with')) as score
      from judged
  ), places as (
    select s.*, (rank() over (partition by bike order by score desc) - 1)::integer as better,
           (count(*) over (partition by bike,score) - 1)::integer as alike,
           (count(*) over (partition by bike) - 1)::integer as against
      from scored s
  )
  select c.job_number,c.id,c.product_id,mine.answer,mine.better,mine.alike,mine.against
    from chosen c join places mine on mine.bike=c.bike and mine.product_id=c.product_id
   order by c.at desc
$function$;


-- El tablero arma un lote, y calcula una vez cada ficha distinta. No ejecuta
-- el examen, ni vuelve a buscar productos o instalaciones por cada familia.
create or replace function public.bike_fit_board_internal(p_tenant_id uuid,p_bike_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  with loaded as materialized (
    select * from public.fit_load_internal(p_tenant_id,p_bike_id,null,now(),true)
  ), joins(family) as materialized (
    -- Un casco o un candado no se unen a la bici: no tienen nada que calzar.
    select distinct family from public.fit_unions where is_active union select unnest(array['tube','chain'])
  ), sources as materialized (
    select public.fit_sources_internal(p_tenant_id,p_bike_id,null,now(),
            jsonb_agg(w || jsonb_build_object('f',l.facts))) as data
      from loaded l cross join lateral jsonb_array_elements(l.worn) w
  ), fields as (
    select family,array_agg(distinct field) as names from (
      select family,field from public.fit_unions where is_active
      union all values ('tube','tube_fit_rows'),('tube','valve_standard'),('tube','valve_length_mm_value'),('chain','chain_speeds')
    ) keys group by family
  ), templates as materialized (
    -- El precio y la descripción no cambian el calce. Sí lo hacen el origen,
    -- la certeza y los campos que habilitan otra medida en allowed_when.
    select l.*,x.conditions,f.names || array['hub_package_position','wheel_position','brake_position']
           || array(select distinct v#>>'{}' from jsonb_path_query(x.conditions,'$.*.rows[*][*].field') v) as wanted
      from (select distinct family,coalesce(allowed_when,'{}') as contract from loaded where for_sale) l
      left join fields f using(family)
      cross join lateral (select coalesce(jsonb_object_agg(key,value),'{}') as conditions
                            from jsonb_each(l.contract) where key = any(f.names)) x
  ), sales as materialized (
    select l.product_id,l.family,l.family_name,l.name,l.price,l.stock,
           coalesce((select jsonb_object_agg(k,v) from jsonb_each(l.facts) a(k,v)
                      where k = any(t.wanted)),'{}') as part,t.conditions
      from loaded l join templates t on t.family=l.family and t.contract=coalesce(l.allowed_when,'{}') join joins on joins.family = l.family
     where l.for_sale
  ), worn_not(family) as materialized (
    -- Lo que esa bici no lleva, no se muestra: un freno de llanta en una de disco, un piñón de rosca en un núcleo de cassette.
    select unnest(case when s.data#>>'{brakeType,0,v}' in ('mechanical_disc','hydraulic_disc') then array['rim_brake']
                       when s.data#>>'{brakeType,0,v}' = 'rim' then array['rotor','brake_caliper','brake_mount_adapter','brake_fluid'] else '{}' end
                || case when s.data#>>'{brakeType,0,v}' = 'mechanical_disc' then array['brake_fluid'] else '{}' end
                || case when s.data#>>'{freehubType,0,v}' = 'threaded_freewheel' then array['cassette']
                        when s.data#>>'{freehubType,0,v}' in ('bmx_driver','fixed_threaded','coaster_hub') then array['cassette','freewheel']
                        when s.data#>>'{freehubType,0,v}' is not null then array['freewheel'] else '{}' end
                || case when s.data#>>'{frontChainringCount,0,v}' = '1' then array['front_derailleur'] else '{}' end) from sources s
  ), families as (
    select family,min(family_name) as title,
           bool_or(coalesce(part#>>'{hub_package_position,v}',part#>>'{wheel_position,v}',part#>>'{brake_position,v}','')
                            in ('Delantera','Trasera','Delantero','Trasero')) as directional
      from sales where family not in (select family from worn_not) group by family
  ), scopes as materialized (
    select a.*,s.side,public.fit_rules_internal(a.family,s.side) as rules
      from families a cross join lateral unnest(case when a.family = 'tube' or exists (
        select from public.fit_unions u where u.is_active and u.family = a.family
           and (u.fact like '%{side}%' or u.on_side is not null))
        then array['front','rear'] else array[null::text] end) s(side)
  ), by_side as materialized (
    select s.*,public.fit_pick_internal(s.family,s.side,s.rules,x.data) as known
      from scopes s cross join sources x
  ), contexts as materialized (
    select a.family,a.title,case when b.family is null then a.side end as side,a.rules,a.known,
           public.fit_case_internal(a.family,case when b.family is null then a.side end,a.rules,a.known) as context
      from by_side a left join by_side b on b.family=a.family and b.side <> a.side
       and not a.directional and b.known = a.known and b.rules = a.rules
     where b.family is null or a.side = 'front'
  ), popular as materialized (
    select i.product_id,count(distinct i.job_id) as uses
      from public.mechanic_job_items i
      join public.mechanic_jobs j on j.id=i.job_id and j.tenant_id=p_tenant_id
     where i.tenant_id=p_tenant_id and i.product_id is not null and i.created_at > now() - interval '1 year'
       and j.deleted_at is null and j.status in ('ENTREGADO','FINALIZADO') and j.workflow_kind is distinct from 'sale'
     group by i.product_id
  ), distinct_parts as materialized (
    -- Llevar los productos con su comparación evita volver a unir dos lotes
    -- por igualdad de objetos JSON grandes tras el cálculo.
    select family,public.fit_part_internal(family,part,conditions) as prepared,
           jsonb_agg(jsonb_build_object('product_id',product_id,'name',name,'price',price,'stock',stock)) as products
      from sales group by family,part,conditions
  ), judged as materialized (
    select c.family,c.side,p.products,public.fit_judge_internal(
      c.context || jsonb_build_object('family',c.family,'part',p.prepared)) as answer
      from distinct_parts p join contexts c using(family)
  ), ranked as materialized (
    select p.product_id,j.family,j.side,p.name,p.price,p.stock,coalesce(u.uses,0) as used,j.answer,
           j.answer->>'verdict' as verdict,
           row_number() over (partition by j.family,j.side order by
             case j.answer->>'verdict' when 'fits' then 0 when 'conditional' then 1 when 'no' then 5
               else case when j.answer->>'offer' = 'true' then 2 when j.answer->>'agrees'='false' then 4 else 3 end end,
             (p.stock>0) desc,coalesce(u.uses,0) desc,p.price asc nulls last,p.name,p.product_id) as n
      from judged j cross join lateral jsonb_to_recordset(j.products)
           p(product_id uuid,name text,price numeric,stock integer)
      left join popular u on u.product_id=p.product_id
  ), counts as (
    select family,side,count(*) as total,count(*) filter (where verdict='fits') as fits,
           -- Coincide con lo que se sabe, sin que una persona lo haya confirmado: es lo que más se usa.
           count(*) filter (where verdict='unknown' and answer->>'agrees'='true') as agree,
           count(*) filter (where stock>0 and (verdict in ('fits','conditional') or verdict='unknown' and answer->>'agrees'='true')) as in_stock,
           count(*) filter (where stock>0) as stocked,
           count(*) filter (where verdict='conditional') as conditional,
           count(*) filter (where verdict='conflict' or verdict='unknown' and answer->>'agrees' is null) as pending,
           count(*) filter (where verdict='unknown' and answer->>'agrees'='false') as against,
           count(*) filter (where verdict='no') as rejected,
           jsonb_agg(jsonb_build_object('product_id',product_id,'name',name,'price',price,
              'stock',stock,'used',used,'answer',answer) order by n) filter(where n<=6) as products
      from ranked group by family,side
  ), rejected as (
    select family,side,coalesce(x->>'fact',x->>'check') as fact,x->>'check' as rule,
           x->>'why' as why,count(distinct product_id) as qty
      from ranked cross join lateral jsonb_array_elements(answer->'checks') x
     where verdict='no' and x->>'says'='no' and x->>'certainty'='3'
     group by 1,2,3,4,5
  ), reasons as materialized (
    select family,side,jsonb_agg(jsonb_strip_nulls(jsonb_build_object('fact',fact,'check',rule,'why',why,'count',qty))
           order by qty desc,rule) as items from rejected group by family,side
  ), applied as materialized (
    select j.family,j.side,jsonb_agg(distinct x->>'check') as keys
      from judged j cross join lateral jsonb_array_elements(j.answer->'checks') x
     group by j.family,j.side
  ), rows_out as (
    select a.family,a.side,public.fit_brief_internal(a.family,c.rules,c.known,coalesce(d.keys,'[]'),
                   (select data#>>'{brakeType,0,v}' from sources)) ||
         jsonb_strip_nulls(jsonb_build_object('family',a.family,'name',case a.family
             when 'rear_derailleur' then 'Pata de cambio' when 'shifter' then 'Mando de cambio'
             when 'freewheel' then 'Piñón de rosca' else c.title end,'side',a.side,
           'total',a.total,'fits',a.fits,'agree',a.agree,'in_stock',a.in_stock,'stocked',a.stocked,'conditional',a.conditional,
           'pending',a.pending,'against',a.against,'no',a.rejected,'reasons',coalesce(r.items,'[]'),'products',a.products)) as item
      from counts a join contexts c on c.family=a.family and c.side is not distinct from a.side
      left join applied d on d.family=a.family and d.side is not distinct from a.side
      left join reasons r on r.family=a.family and r.side is not distinct from a.side
  )
  select jsonb_build_object('bike_id',b.id,'families',
         coalesce((select jsonb_agg(item order by family,side) from rows_out),'[]'))
    from public.bikes b where b.tenant_id=p_tenant_id and b.id=p_bike_id
$$;


-- Lo que leía la rueda para las cámaras: ahora lo hace fit_sources_internal para todas las piezas.
drop function public.fit_wheel_internal(uuid, uuid, text, uuid, timestamptz);

revoke all on function
  public.fit_values_internal(jsonb, jsonb),
  public.fit_compare_internal(jsonb, jsonb, text, numeric),
  public.fit_both_internal(jsonb, jsonb),
  public.fit_by_union_internal(jsonb),
  public.fit_tube_internal(jsonb),
  public.fit_judge_internal(jsonb),
  public.fit_carried_internal(uuid, uuid, uuid, timestamptz),
  public.fit_carried_internal(uuid, uuid, uuid, timestamptz, text, text),
  public.fit_part_internal(text, jsonb, jsonb),
  public.fit_parts_internal(uuid, text, uuid[]),
  public.fit_load_internal(uuid, uuid, uuid, timestamptz, boolean),
  public.fit_sources_internal(uuid, uuid, uuid, timestamptz, jsonb),
  public.fit_rules_internal(text, text),
  public.fit_pick_internal(text, text, jsonb, jsonb),
  public.fit_known_internal(uuid, text, uuid, text, uuid, timestamptz),
  public.fit_case_internal(text, text, jsonb, jsonb),
  public.fit_bike_internal(uuid, text, uuid, text, uuid, timestamptz),
  public.fit_phrase_internal(text, jsonb, jsonb),
  public.fit_brief_internal(text, jsonb, jsonb, jsonb, text),
  public.fit_exam_internal(uuid, text, timestamptz),
  public.bike_fit_board_internal(uuid, uuid)
  from public, anon, authenticated;

commit;
