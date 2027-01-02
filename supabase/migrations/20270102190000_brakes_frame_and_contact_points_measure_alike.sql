-- Frenos, suspensión, dirección, manubrio, asiento, cuadro y accesorios: sus medidas también se eligen.
--
-- Sigue a 20270102180000, con las mismas dos funciones. La forma de una pastilla deja de ser un texto: las
-- quince que pasan por el taller, con el mismo nombre con que ya se agrupan las compras. La tija, el hueco del
-- cuadro y la laina que los une comparten una lista; la dirección y el cuadro, el mismo código de caja.
begin;

set local lock_timeout = '4s';
set local statement_timeout = '10min';
alter table public.spec_definitions disable trigger catalog_search_documents_forget_all;
alter table public.spec_definition_values disable trigger catalog_search_documents_forget_all;
alter table public.spec_templates disable trigger catalog_search_documents_forget_all;
alter table public.spec_template_fields disable trigger catalog_search_documents_forget_all;

-- 35 y 34,9 son el mismo collarín: queda el nombre con que se compra.
update public.spec_facts f set value_number = 34.9 from public.spec_definitions d
 where d.id = f.spec_definition_id and d.tenant_id is null and d.key = 'seat_tube_outer_diameter_mm' and f.value_number = 35;

select public.spec_definitions_adjust_internal_v1($campos$[
  {"k": "accessory_mount_kind", "options": [{"v": "Soporte de portabotella", "r": ["soporte porta botella"]}, {"v": "Soporte con correa para accesorios", "r": ["Ninja Master Free Strap", "Ninja Master+ Strap"]}]},
  {"k": "axle_to_crown_mm", "rules": {"min": 180, "max": 650}},
  {"k": "ball_count_per_pack", "rules": {"min": 1, "max": 500, "integer": true}},
  {"k": "bar_diameter_max_mm", "rules": {"min": 12, "max": 50}},
  {"k": "bar_diameter_min_mm", "rules": {"min": 12, "max": 50}},
  {"k": "bar_rise_mm", "rules": {"min": -60, "max": 300}},
  {"k": "bar_width_mm", "rules": {"min": 250, "max": 950}},
  {"k": "bike_attachment_kind", "options": [{"v": "Banda de brazo", "d": "Al brazo", "r": ["banda abrazadera brazo"]}, {"v": "Pernos de portabotella", "d": "A los pernos del portabotella", "r": ["anclaje de portabotella"]}, {"v": "A la pared", "r": ["gancho para colgar"]}]},
  {"k": "boss_count", "rules": {"min": 1, "max": 3, "integer": true}},
  {"k": "cable_diameter_mm", "rules": {"min": 0.8, "max": 35}},
  {"k": "cable_head", "options": [{"v": "Cambio Shimano / SRAM", "d": "Cabeza de cambio Shimano o SRAM", "r": ["cabeza de cambio shimano", "cabeza de cambio sram"]}, {"v": "Cambio Campagnolo", "d": "Cabeza de cambio Campagnolo", "r": ["cabeza de cambio campagnolo"]}, {"v": "Barril (MTB / manillas planas)", "d": "Barril (freno MTB)"}, {"v": "Pera (ruta)", "d": "Pera (freno de ruta)"}, {"v": "Doble cabeza (universal)", "d": "De freno, con barril y pera"}]},
  {"k": "cable_length_mm", "rules": {"min": 50, "max": 5000, "integer": true}},
  {"k": "cable_pull_required", "options": [{"v": "Tiro largo (V-brake / disco mecánico tiro largo)", "d": "Tiro largo (V-brake y disco mecánico MTB)"}, {"v": "Tiro corto (ruta / cantilever / caliper)", "d": "Tiro corto (ruta, cantilever y herradura)"}]},
  {"k": "chainring_count", "rules": {"min": 1, "max": 3, "integer": true}},
  {"k": "clamp_bolt_length_mm", "rules": {"min": 10, "max": 100}},
  {"k": "compound_type", "options": [{"v": "Semi-Metálico", "d": "Semimetálico"}]},
  {"k": "control_part_kind", "options": [{"v": "Noodle V-brake", "d": "Codo de V-brake"}, {"v": "Terminal de piola (crimp)", "d": "Punta de piola"}, {"v": "Tope / terminal de funda", "d": "Tope de funda"}]},
  {"k": "declared_purpose", "options": [{"v": "Perno de biela (volante integrado)", "d": "Perno de biela para volante integrado", "r": ["perno biela volante integrado"]}, {"v": "Perno de tee", "r": ["perno de tee", "perno para tee"]}]},
  {"k": "device_width_max_mm", "rules": {"min": 30, "max": 150}},
  {"k": "device_width_min_mm", "rules": {"min": 30, "max": 150}},
  {"k": "fits_saddle_length_max_mm", "rules": {"min": 100, "max": 420}},
  {"k": "fits_saddle_length_min_mm", "rules": {"min": 100, "max": 420}},
  {"k": "fits_saddle_width_max_mm", "rules": {"min": 60, "max": 350}},
  {"k": "fits_volume_max_l", "rules": {"min": 0.05, "max": 100}},
  {"k": "fits_volume_min_l", "rules": {"min": 0.05, "max": 100}},
  {"k": "fits_wheel_sizes", "list": {"multi": true, "is": {"12 a 20": ["12\"", "14\"", "16\"", "18\"", "20\""], "22 a 26": ["22\"", "24\"", "26\""], "24 a 29": ["24\"", "26\"", "27.5\"", "29\"", "700c"], "16": ["16\""], "26": ["26\""], "700C": ["700c"]}}},
  {"k": "fork_kind", "options": [{"v": "Suspensión (muelle)", "d": "Suspensión de resorte"}, {"v": "Suspensión (aire)", "d": "Suspensión de aire"}]},
  {"k": "fork_offset_mm", "rules": {"min": 15, "max": 70}},
  {"k": "frame_size_label", "options": [{"v": "S1"}, {"v": "S2"}, {"v": "S3"}, {"v": "S4"}, {"v": "S5"}, {"v": "S6"}, {"v": "XXS"}, {"v": "XS"}, {"v": "S"}, {"v": "S/M"}, {"v": "M"}, {"v": "M/L"}, {"v": "L"}, {"v": "L/XL"}, {"v": "XL"}, {"v": "XXL"}, {"v": "Única"}, {"v": "Aro 12"}, {"v": "Aro 14"}, {"v": "Aro 16"}, {"v": "Aro 18"}, {"v": "Aro 20"}, {"v": "Aro 24"}, {"v": "13\""}, {"v": "14\""}, {"v": "15\""}, {"v": "16\""}, {"v": "17\""}, {"v": "18\""}, {"v": "19\""}, {"v": "20\""}, {"v": "21\""}, {"v": "22\""}, {"v": "47 cm"}, {"v": "48 cm"}, {"v": "49 cm"}, {"v": "50 cm"}, {"v": "51 cm"}, {"v": "52 cm"}, {"v": "53 cm"}, {"v": "54 cm"}, {"v": "55 cm"}, {"v": "56 cm"}, {"v": "57 cm"}, {"v": "58 cm"}, {"v": "60 cm"}, {"v": "62 cm"}], "list": {"multi": false, "is": {}}},
  {"k": "front_bead_seat_diameter_mm", "options": [{"v": "152", "d": "152 · aro 10"}, {"v": "203", "d": "203 · aro 12"}, {"v": "254", "d": "254 · aro 14"}, {"v": "305", "d": "305 · aro 16"}, {"v": "317", "d": "317 · aro 16 poco común"}, {"v": "349", "d": "349 · aro 16 angosto"}, {"v": "355", "d": "355 · aro 18"}, {"v": "406", "d": "406 · aro 20"}, {"v": "451", "d": "451 · aro 20 angosto"}, {"v": "457", "d": "457 · aro 22"}, {"v": "507", "d": "507 · aro 24"}, {"v": "520", "d": "520 · aro 24 de ruta"}, {"v": "540", "d": "540 · aro 24 angosto"}, {"v": "559", "d": "559 · aro 26"}, {"v": "571", "d": "571 · 650C"}, {"v": "584", "d": "584 · aro 27,5 y 650B"}, {"v": "590", "d": "590 · 26 × 1 3/8"}, {"v": "622", "d": "622 · aro 29 y 700C"}, {"v": "630", "d": "630 · aro 27"}, {"v": "635", "d": "635 · 28 × 1 1/2"}]},
  {"k": "functions_count", "rules": {"min": 1, "max": 60, "integer": true}},
  {"k": "grip_length_mm", "rules": {"min": 45, "max": 200}},
  {"k": "head_circumference_max_cm", "rules": {"min": 38, "max": 70}},
  {"k": "head_circumference_min_cm", "rules": {"min": 38, "max": 70}},
  {"k": "headset_lower_shis", "options": [{"v": "EC29/27"}, {"v": "EC30/26"}, {"v": "EC34/30"}, {"v": "EC37/33"}, {"v": "EC44/30"}, {"v": "EC44/40"}, {"v": "EC49/30"}, {"v": "EC49/40"}, {"v": "IS41/30"}, {"v": "IS42/30"}, {"v": "IS47/33"}, {"v": "IS52/40"}, {"v": "ZS44/30"}, {"v": "ZS49/30"}, {"v": "ZS56/30"}, {"v": "ZS56/40"}, {"v": "EC29"}, {"v": "EC30"}, {"v": "EC34"}, {"v": "EC37"}, {"v": "EC44"}, {"v": "EC49"}, {"v": "IS41"}, {"v": "IS42"}, {"v": "IS47"}, {"v": "IS52"}, {"v": "ZS44"}, {"v": "ZS49"}, {"v": "ZS56"}], "list": {"multi": false, "is": {}}},
  {"k": "headset_upper_shis", "options": [{"v": "EC29/25.4"}, {"v": "EC30/25.4"}, {"v": "EC34/28.6"}, {"v": "EC37/31.8"}, {"v": "EC44/28.6"}, {"v": "EC49/28.6"}, {"v": "IS41/28.6"}, {"v": "IS42/28.6"}, {"v": "ZS44/28.6"}, {"v": "ZS49/28.6"}, {"v": "EC29"}, {"v": "EC30"}, {"v": "EC34"}, {"v": "EC37"}, {"v": "EC44"}, {"v": "EC49"}, {"v": "IS41"}, {"v": "IS42"}, {"v": "ZS44"}, {"v": "ZS49"}], "list": {"multi": false, "is": {}}},
  {"k": "headset_upper_stack_height_mm", "rules": {"min": 0, "max": 50}},
  {"k": "hose_length_mm", "rules": {"min": 200, "max": 5000, "integer": true}},
  {"k": "hose_system_code", "options": [{"v": "BH59", "d": "Shimano BH59", "r": ["bh 59", "bh59", "sm-bh59"]}, {"v": "BH90", "d": "Shimano BH90", "r": ["bh 90", "bh90", "sm-bh90"]}], "list": {"multi": false, "is": {}}},
  {"k": "housing_length_m", "rules": {"min": 0.1, "max": 100}},
  {"k": "inner_diameter_mm", "rules": {"min": 15, "max": 55}},
  {"k": "inner_height_mm", "rules": {"min": 50, "max": 500}},
  {"k": "inner_width_mm", "rules": {"min": 30, "max": 300}},
  {"k": "length_max_mm", "rules": {"min": 100, "max": 550}},
  {"k": "length_min_mm", "rules": {"min": 100, "max": 550}},
  {"k": "length_mm", "rules": {"min": 1, "max": 5000}},
  {"k": "lever_side", "options": [{"v": "Par izquierdo y derecho", "d": "Par de manillas, izquierda y derecha", "r": ["manillas de freno izquierda y derecha", "par de manillas de freno"]}, {"v": "Ambidiestra", "d": "Una manilla que sirve a los dos lados"}]},
  {"k": "loudness_db_claim", "rules": {"min": 30, "max": 150}},
  {"k": "lumens_claimed", "rules": {"min": 0.1, "max": 10000}},
  {"k": "max_load_kg", "rules": {"min": 0.1, "max": 120}},
  {"k": "max_pressure_psi", "rules": {"min": 10, "max": 400}},
  {"k": "max_tire_width_mm", "rules": {"min": 15, "max": 125}},
  {"k": "modes_count", "rules": {"min": 1, "max": 30, "integer": true}},
  {"k": "mount_diameter_max_mm", "rules": {"min": 12, "max": 50}},
  {"k": "mount_diameter_min_mm", "rules": {"min": 12, "max": 50}},
  {"k": "oem_size_label", "options": [{"v": "XXS"}, {"v": "XS"}, {"v": "XS/S"}, {"v": "S"}, {"v": "S/M"}, {"v": "M"}, {"v": "M/L"}, {"v": "L"}, {"v": "L/XL"}, {"v": "XL"}, {"v": "XL/XXL"}, {"v": "XXL"}, {"v": "XXXL"}, {"v": "Infantil"}, {"v": "Juvenil"}, {"v": "Única"}], "list": {"multi": false, "is": {"M (US 9 / EU 8)": ["M"], "L (US 10 / EU 9)": ["L"], "M (9 US / 8 EU)": ["M"]}}},
  {"k": "outer_diameter_mm", "rules": {"min": 18, "max": 80}},
  {"k": "pack_quantity", "rules": {"min": 1, "max": 500, "integer": true}},
  {"k": "pad_shape_code", "options": [{"v": "B01S", "d": "B01S (Shimano y Tektro de 2 pistones)", "r": ["b01s", "b03s", "b05s"]}, {"v": "Zoom", "d": "Zoom DB-280, DB-450 y DB-650 (redonda con lengüeta)", "r": ["zoom db"]}, {"v": "Avid BB5", "d": "Avid BB5 y Promax", "r": ["bb5"]}, {"v": "Avid BB7 y Juicy", "r": ["bb7", "juicy"]}, {"v": "A01S", "d": "A01S (Shimano antiguos: XT M765, XTR M965, Saint M800)", "r": ["a01s"]}, {"v": "Shimano D03S", "d": "D03S (Shimano de 4 pistones)", "r": ["d01s", "d02s", "d03s"]}, {"v": "SRAM Guide y G2", "d": "SRAM Guide, G2 y Trail (4 pistones)", "r": ["sram g2", "sram guide"]}, {"v": "SRAM Level y DB", "d": "SRAM Level, DB y Avid Elixir (2 pistones)", "r": ["avid elixir", "sram level"]}, {"v": "Magura MT de 2 pistones", "d": "Magura MT2, MT4, MT6 y MT8", "r": ["magura mt2", "magura mt4"]}, {"v": "Shimano G03S y J04C", "d": "G03S y J04C (Shimano XTR, XT, SLX y Deore de 2 pistones)", "r": ["g03a", "g03s", "j02a", "j04c", "k02s", "k03s", "l03a", "l05a"]}, {"v": "Redonda de 23,5 mm", "d": "Redonda de 23,5 mm (JAK-5 y B777)", "r": ["b777", "jak-5"]}, {"v": "Redonda con lengüeta", "d": "Redonda con lengüeta, falta su medida"}, {"v": "Redonda, con garozo a presión", "d": "Redonda con botón a presión, falta su medida"}, {"v": "MJ-944", "d": "MJ-944 (26 × 16 mm)", "r": ["mj-944"]}, {"v": "Shimano Deore y XT", "d": "Shimano Deore o XT, falta el código"}], "list": {"multi": false, "is": {"B01S (Shimano y Tektro de 2 pistones)": ["B01S"], "Zoom (redonda con lengüeta, freno de piola: DB-280, DB-450 y DB-650)": ["Zoom"], "Avid BB5 / Promax": ["Avid BB5"], "A01S (Shimano antiguos: XT M765, XTR M965 a M975, Saint M800, Deore M535 y M545)": ["A01S"], "Shimano D03S (4 pistones: Saint M810 y M820, Zee M640, XT M8020 y M8120, SLX M7120, Deore M6120)": ["Shimano D03S"], "SRAM Guide y G2 (4 pistones; también Trail)": ["SRAM Guide y G2"], "SRAM Level y DB (2 pistones; también Avid Elixir)": ["SRAM Level y DB"], "Magura MT de 2 pistones (MT2, MT4, MT6 y MT8)": ["Magura MT de 2 pistones"], "Redonda de 23,5 mm (freno de piola: JAK-5 y B777)": ["Redonda de 23,5 mm"], "Shimano G03S y J04C (2 pistones: XTR M985 y M9000, XT M785 a M8100, SLX M666 a M7100, Deore M615 a M6100)": ["Shimano G03S y J04C"], "MJ-944 (26 × 16 mm, código ZTTO; cáliper sin confirmar)": ["MJ-944"]}}},
  {"k": "rated_power_w", "rules": {"min": 0.5, "max": 300}},
  {"k": "rear_bead_seat_diameter_mm", "options": [{"v": "152", "d": "152 · aro 10"}, {"v": "203", "d": "203 · aro 12"}, {"v": "254", "d": "254 · aro 14"}, {"v": "305", "d": "305 · aro 16"}, {"v": "317", "d": "317 · aro 16 poco común"}, {"v": "349", "d": "349 · aro 16 angosto"}, {"v": "355", "d": "355 · aro 18"}, {"v": "406", "d": "406 · aro 20"}, {"v": "451", "d": "451 · aro 20 angosto"}, {"v": "457", "d": "457 · aro 22"}, {"v": "507", "d": "507 · aro 24"}, {"v": "520", "d": "520 · aro 24 de ruta"}, {"v": "540", "d": "540 · aro 24 angosto"}, {"v": "559", "d": "559 · aro 26"}, {"v": "571", "d": "571 · 650C"}, {"v": "584", "d": "584 · aro 27,5 y 650B"}, {"v": "590", "d": "590 · 26 × 1 3/8"}, {"v": "622", "d": "622 · aro 29 y 700C"}, {"v": "630", "d": "630 · aro 27"}, {"v": "635", "d": "635 · 28 × 1 1/2"}]},
  {"k": "rear_derailleur_total_capacity_teeth", "rules": {"min": 0, "max": 55, "integer": true}},
  {"k": "rider_height_max_cm", "rules": {"min": 60, "max": 230}},
  {"k": "rider_height_min_cm", "rules": {"min": 60, "max": 230}},
  {"k": "rim_brake_reach_mm", "rules": {"min": 30, "max": 110}},
  {"k": "rim_pad_construction", "options": [{"v": "Cartucho (porta-goma)", "d": "Cartucho con portagoma"}, {"v": "Recambio de cartucho", "d": "Sólo la goma"}]},
  {"k": "rim_pad_stud_type", "options": [{"v": "Espárrago roscado", "d": "Con hilo y tuerca"}, {"v": "Perno de ruta", "d": "Perno de herradura de ruta"}]},
  {"k": "rotor_material", "options": [{"v": "Acero Inoxidable", "d": "Acero inoxidable"}, {"v": "Aluminio (Pista Acerada)", "d": "Centro de aluminio y pista de acero"}]},
  {"k": "saddle_length_mm", "rules": {"min": 100, "max": 420}},
  {"k": "saddle_rail_material", "options": [{"v": "Acero"}, {"v": "Acero inoxidable"}, {"v": "Cromoly", "r": ["Cr-Mo", "chromoly"]}, {"v": "Titanio"}, {"v": "Carbono"}, {"v": "Aluminio"}], "list": {"multi": false, "is": {}}},
  {"k": "saddle_width_mm", "rules": {"min": 60, "max": 350}},
  {"k": "seatpost_length_mm", "rules": {"min": 100, "max": 650}},
  {"k": "seatpost_shim_length_mm", "rules": {"min": 20, "max": 250}},
  {"k": "steerer_fit", "options": [{"v": "1\" (25.4 mm)", "d": "Recta de 1″ (25,4 mm)"}, {"v": "1 1/8\" (28.6 mm)", "d": "Recta de 1 1/8″ (28,6 mm)"}, {"v": "1 1/4\" (31.8 mm)", "d": "Recta de 1 1/4″ (31,8 mm)"}, {"v": "1.5\" (38.1 mm)", "d": "Recta de 1,5″ (38,1 mm)"}, {"v": "Tapered 1 1/8\" – 1.5\"", "d": "Cónica de 1 1/8″ a 1,5″"}]},
  {"k": "steerer_inner_diameter_mm", "rules": {"min": 12, "max": 38}},
  {"k": "stem_angle_deg", "rules": {"min": -90, "max": 90}},
  {"k": "stem_length_mm", "rules": {"min": 20, "max": 300}},
  {"k": "thickness_mm", "rules": {"min": 0.1, "max": 50}},
  {"k": "tool_kind", "options": [{"v": "Separador de pastillas", "r": ["brake piston lever", "separador de pastillas"]}, {"v": "Centrador de ruedas", "r": ["centrador de rueda"]}, {"v": "Macho para hilo de pedal", "r": ["macho pedal"]}]},
  {"k": "uv_protection_claim", "options": [{"v": "UV400", "r": ["uv 400"]}, {"v": "Con protección UV", "d": "Con protección UV, sin grado"}, {"v": "Sin protección UV"}], "list": {"multi": false, "is": {}}},
  {"k": "volume_l", "rules": {"min": 0.05, "max": 100}},
  {"k": "volume_ml", "rules": {"min": 5, "max": 5000}},
  {"k": "washer_thickness_mm", "rules": {"min": 0.1, "max": 15}},
  {"k": "weight_g", "rules": {"min": 1, "max": 5000}},
  {"k": "weight_kg", "rules": {"min": 2, "max": 50}},
  {"k": "width_mm", "rules": {"min": 1, "max": 600}}
]$campos$::jsonb) as campos;

select public.spec_sheets_adjust_internal_v1($fichas$[
  {"s": "accessory_mount", "out": ["max_load_kg"], "decides": ["accessory_mount_kind", "bike_attachment_kind", "device_width_min_mm", "device_width_max_mm"]},
  {"s": "audible_signal", "decides": ["signal_kind"]},
  {"s": "bearing", "lists": {"bearing_inner_diameter_mm": ["8", "9", "10", "12", "15", "16", "17", "18", "19", "20", "22", "24", "25", "28", "28.6", "29", "30", "30.2", "30.5", "31", "32", "33", "35", "36.8", "37", "40", "40.5"], "bearing_outer_diameter_mm": ["19", "21", "22", "24", "25", "26", "28", "30", "31", "32", "35", "37", "38", "40", "41", "41.8", "42", "45.8", "46.85", "46.9", "47", "49", "49.5", "51", "51.8", "52"], "bearing_width_mm": ["4", "5", "6", "6.5", "7", "7.5", "8", "8.5", "9", "10", "11", "12", "14", "15"], "balls_per_cage": ["7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "18", "20", "22", "24", "25", "26", "27", "28", "30"]}, "drop": {"ball_diameter_in": ["Otro"]}, "decides": ["bearing_supply_form", "bearing_application", "ball_diameter_in", "bearing_inner_diameter_mm", "bearing_outer_diameter_mm", "bearing_width_mm"]},
  {"s": "bicycle", "lists": {"front_bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "rear_speeds": ["1", "3", "5", "6", "7", "8", "9", "10", "11", "12", "13"]}, "out": ["frame_geometry_measurements"], "decides": ["bike_kind", "front_bead_seat_diameter_mm", "frame_size_label", "rider_height_min_cm", "rider_height_max_cm", "rear_speeds", "chainring_count", "brake_system_kind"]},
  {"s": "bike_bag", "out": ["waterproof_claim"], "decides": ["bag_position", "attachment", "volume_l"]},
  {"s": "bike_protection", "decides": ["bike_protection_kind", "length_mm", "width_mm"]},
  {"s": "bmx_cable_detangler", "decides": ["steerer_fit"]},
  {"s": "bottle", "out": ["insulated"], "decides": ["bottle_retention_system", "volume_ml"]},
  {"s": "bottle_cage", "out": ["side_entry"], "decides": ["cage_mount", "cage_retention_system"]},
  {"s": "brake_caliper", "lists": {"piston_count_value": ["1", "2", "4", "6", "8"]}, "out": ["fits_models"], "decides": ["brake_actuation", "brake_position", "caliper_mount_interface", "cable_pull_required", "fluid_type", "pad_shape_code"]},
  {"s": "brake_fluid", "decides": ["fluid_type", "volume_ml"]},
  {"s": "brake_lever", "lists": {"handlebar_clamp_mm": ["22.2", "23.5", "23.8", "24", "24.2"]}, "out": ["fits_models"], "decides": ["brake_actuation", "lever_cable_pull", "lever_side", "handlebar_clamp_mm", "fluid_type"], "add": {"lever_side": ["Par izquierdo y derecho"]}},
  {"s": "brake_mount_adapter", "lists": {"adapter_front_rotor_mm": ["140", "160", "180", "183", "185", "200", "203", "220"], "adapter_rear_rotor_mm": ["140", "160", "180", "183", "185", "200", "203", "220"], "rotor_from_mm": ["140", "160", "180", "200", "203", "220"]}, "decides": ["frame_mount", "caliper_mount", "rotor_from_mm", "adapter_front_rotor_mm", "adapter_rear_rotor_mm"]},
  {"s": "brake_pad", "lists": {"rim_pad_length_mm": ["50", "54", "55", "60", "63", "65", "70", "72", "73", "75", "80"]}, "decides": ["braking_surface", "pad_shape_code", "compound_type", "pad_finned", "rim_pad_stud_type", "rim_pad_length_mm"]},
  {"s": "brake_small_part", "drop": {"brake_part_kind": ["Otro"]}, "decides": ["brake_part_kind"]},
  {"s": "consumer_electronics", "lists": {"storage_capacity_gb": ["4", "8", "16", "32", "64", "128", "256", "512", "1024"]}, "out": ["cable_length_m"], "decides": ["device_kind", "connector_a", "storage_capacity_gb"]},
  {"s": "control_cable", "lists": {"cable_diameter_mm": ["1.1", "1.2", "1.25", "1.5", "1.6", "1.8"]}, "add": {"cable_head": ["Cambio Shimano / SRAM", "Cambio Campagnolo"]}},
  {"s": "control_housing", "lists": {"housing_outer_diameter_mm": ["4", "4.1", "4.5", "4.9", "5"]}, "drop": {"housing_construction": ["Otra"]}, "decides": ["housing_application", "housing_outer_diameter_mm", "housing_length_m"]},
  {"s": "control_small_part", "lists": {"fits_cable_diameter_mm": ["1.1", "1.2", "1.25", "1.5", "1.6", "1.8"], "fits_housing_diameter_mm": ["4", "4.1", "4.5", "4.9", "5"], "noodle_angle_deg": ["45", "90", "110", "130", "135"]}, "drop": {"control_part_kind": ["Otro"]}, "out": ["fits_models"], "decides": ["control_part_kind", "fits_housing_diameter_mm", "fits_cable_diameter_mm", "noodle_angle_deg"]},
  {"s": "cycle_computer", "out": ["positioning_source", "phone_link"], "decides": ["speed_source", "connection", "functions_count"]},
  {"s": "eyewear", "out": ["interchangeable_lenses"], "decides": ["lens_kind", "uv_protection_claim"]},
  {"s": "fastener", "lists": {"thread_pitch_mm": ["0.5", "0.7", "0.75", "0.8", "1", "1.25", "1.5", "1.75", "2"], "length_mm": ["4", "5", "6", "6.5", "7", "8", "8.5", "9", "10", "12", "14", "15", "16", "18", "20", "22", "25", "30", "35", "40", "45", "50", "55", "60", "65", "70", "75", "80", "90", "100"]}, "decides": ["fastener_kind", "declared_purpose", "thread", "length_mm", "head_drive"]},
  {"s": "fork", "lists": {"max_rotor_mm": ["140", "160", "180", "183", "185", "200", "203", "220"], "bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "hub_old_mm": ["70", "74", "91", "100", "110"], "travel_mm": ["40", "50", "60", "63", "65", "75", "80", "90", "100", "110", "115", "120", "130", "140", "150", "160", "170", "180", "190", "200"]}, "drop": {"fork_crown_layout": ["Otra"]}, "decides": ["bead_seat_diameter_mm", "steerer_fit", "steerer_threaded", "axle_type", "hub_old_mm", "brake_mount", "fork_kind", "travel_mm"]},
  {"s": "frame", "lists": {"rear_bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "seatpost_diameter_mm": ["22", "22.2", "24", "25", "25.4", "25.6", "25.8", "26", "26.2", "26.4", "26.6", "26.8", "27", "27.2", "27.4", "27.6", "27.8", "28", "28.6", "29.4", "29.6", "29.8", "30", "30.2", "30.4", "30.6", "30.8", "30.9", "31.4", "31.6", "31.8", "32", "33.9", "34.9"], "max_rotor_rear_mm": ["140", "160", "180", "183", "185", "200", "203", "220"]}, "drop": {"rear_axle_type": ["Cierre rápido 9 mm (delantero)", "Eje pasante 15 mm", "Eje pasante 20 mm"], "headset_upper_shis": ["EC29/25.4", "EC30/25.4", "EC34/28.6", "EC37/31.8", "EC44/28.6", "EC49/28.6", "IS41/28.6", "IS42/28.6", "ZS44/28.6", "ZS49/28.6"], "headset_lower_shis": ["EC29/27", "EC30/26", "EC34/30", "EC37/33", "EC44/30", "EC44/40", "EC49/30", "EC49/40", "IS41/30", "IS42/30", "IS47/33", "IS52/40", "ZS44/30", "ZS49/30", "ZS56/30", "ZS56/40"]}, "out": ["color"], "decides": ["frame_size_label", "rear_axle_type", "bb_shell_standard", "seatpost_diameter_mm", "headset_upper_shis", "headset_lower_shis", "brake_mount_rear", "rear_derailleur_hanger_interface"]},
  {"s": "grip", "lists": {"grip_bar_nominal_diameter_mm": ["12.7", "15.5", "19", "22.2", "23.8"]}, "decides": ["grip_bar_nominal_diameter_mm", "grip_length_mm", "intended_rider", "grip_attachment"]},
  {"s": "handlebar", "lists": {"bar_clamp_diameter_mm": ["22.2", "25.4", "25.8", "26", "26.4", "31.8", "35"], "grip_area_diameter_mm": ["12.7", "15.5", "19", "22.2", "23.8"]}, "decides": ["bar_clamp_diameter_mm", "grip_area_diameter_mm", "bar_style", "bar_width_mm"]},
  {"s": "handlebar_covering", "decides": ["covering_kind", "length_mm"]},
  {"s": "headset", "drop": {"headset_standard": ["Tapered"]}, "in": [{"k": "steerer_threaded", "l": "Para horquilla con hilo", "w": {"kind": "when", "rows": [[{"field": "headset_part_scope", "value": ["Superior", "Completa"], "operator": "in", "value_type": "token"}]]}}], "decides": ["headset_part_scope", "steerer_threaded", "steerer_fit", "headset_upper_shis", "headset_lower_shis"]},
  {"s": "headset_small_part", "out": ["material"], "decides": ["headset_part_kind", "steerer_fit", "carbon_safe"]},
  {"s": "helmet", "decides": ["head_circumference_min_cm", "head_circumference_max_cm", "oem_size_label", "intended_audience", "helmet_kind"]},
  {"s": "hydraulic_disc_brake", "lists": {"piston_count_value": ["1", "2", "4", "6", "8"]}, "decides": ["brake_presentation", "brake_position", "caliper_mount_interface", "hose_length_mm", "fluid_type", "pad_shape_code"]},
  {"s": "hydraulic_fitting", "lists": {"hose_outer_diameter_mm": ["5", "5.35", "5.4", "5.5", "5.8"]}, "drop": {"fitting_kind": ["Otro"]}, "out": ["pack_quantity"], "decides": ["fitting_kind", "hose_system_code", "hose_outer_diameter_mm"]},
  {"s": "hydraulic_hose", "lists": {"hose_outer_diameter_mm": ["5", "5.35", "5.4", "5.5", "5.8"], "hose_inner_diameter_mm": ["2", "2.1", "2.2", "2.3", "2.5"]}, "out": ["fittings_included"], "decides": ["hose_system_code", "hose_length_mm", "hose_outer_diameter_mm", "hose_inner_diameter_mm"]},
  {"s": "kickstand", "out": ["kickstand_mount_kind", "mount_hole_spacing_mm"], "decides": ["kickstand_mount_standard", "fits_wheel_sizes", "adjustable_length"]},
  {"s": "light", "decides": ["light_position", "light_mount_kind", "power_source", "charge_connector"]},
  {"s": "lock", "decides": ["lock_kind", "locking_mechanism", "cable_length_mm", "cable_diameter_mm", "inner_width_mm", "inner_height_mm"]},
  {"s": "mechanical_disc_brake", "decides": ["brake_presentation", "brake_position", "caliper_mount_interface", "cable_pull_required", "pad_shape_code"]},
  {"s": "rack_basket", "decides": ["carrier_kind", "carrier_mount_kind", "fits_wheel_sizes"]},
  {"s": "rear_shock", "lists": {"eye_to_eye_mm": ["152", "165", "170", "184", "185", "190", "200", "205", "210", "216", "222", "225", "230", "240"], "stroke_mm": ["30", "35", "37.5", "38", "40", "42.5", "44", "45", "47.5", "50", "51", "52.5", "55", "57", "57.5", "60", "62.5", "63", "65", "70", "75"]}, "out": ["mounting_hardware_included"], "decides": ["eye_to_eye_mm", "stroke_mm", "shock_mount_kind", "spring_kind"]},
  {"s": "rider_apparel", "out": ["gender_fit"], "decides": ["garment_kind", "oem_size_label"]},
  {"s": "rider_glove", "decides": ["oem_size_label", "finger_length", "glove_intended_use"]},
  {"s": "rim_brake", "decides": ["rim_brake_family", "cable_pull_required", "brake_position", "brake_presentation", "rim_brake_reach_mm"]},
  {"s": "rotor", "lists": {"rotor_diameter_mm_value": ["140", "160", "180", "183", "185", "200", "203", "220"], "rotor_nominal_thickness_mm": ["1.75", "1.8", "1.85", "2", "2.3"], "rotor_wear_limit_mm": ["1.5", "1.55", "1.6", "1.7", "1.8"]}, "decides": ["rotor_diameter_mm_value", "rotor_mount_type", "rotor_nominal_thickness_mm", "pad_compound_restriction"]},
  {"s": "rotor_mount_adapter", "lists": {"adapter_max_rotor_mm": ["140", "160", "180", "183", "185", "200", "203", "220"]}, "drop": {"hub_interface": ["Otro"]}},
  {"s": "saddle", "decides": ["saddle_rail_geometry", "saddle_intended_use", "saddle_width_mm"]},
  {"s": "seat_clamp", "lists": {"seat_tube_outer_diameter_mm": ["25.4", "28.6", "29.8", "30", "31.8", "34.9", "36.4", "38.6", "40"]}, "decides": ["clamp_kind", "seat_tube_outer_diameter_mm", "clamp_bolt_length_mm"]},
  {"s": "seatpost", "lists": {"seatpost_diameter_mm": ["22", "22.2", "24", "25", "25.4", "25.6", "25.8", "26", "26.2", "26.4", "26.6", "26.8", "27", "27.2", "27.4", "27.6", "27.8", "28", "28.6", "29.4", "29.6", "29.8", "30", "30.2", "30.4", "30.6", "30.8", "30.9", "31.4", "31.6", "31.8", "32", "33.9", "34.9"], "dropper_travel_mm": ["50", "60", "75", "80", "90", "100", "110", "120", "125", "130", "140", "150", "160", "170", "175", "180", "185", "200", "210", "225", "240"]}, "decides": ["seatpost_diameter_mm", "seatpost_kind", "seatpost_length_mm", "dropper_travel_mm"]},
  {"s": "seatpost_shim", "lists": {"shim_inner_diameter_mm": ["22", "22.2", "24", "25", "25.4", "25.6", "25.8", "26", "26.2", "26.4", "26.6", "26.8", "27", "27.2", "27.4", "27.6", "27.8", "28", "28.6", "29.4", "29.6", "29.8", "30", "30.2", "30.4", "30.6", "30.8", "30.9", "31.4", "31.6", "31.8", "32", "33.9", "34.9"], "shim_outer_diameter_mm": ["22", "22.2", "24", "25", "25.4", "25.6", "25.8", "26", "26.2", "26.4", "26.6", "26.8", "27", "27.2", "27.4", "27.6", "27.8", "28", "28.6", "29.4", "29.6", "29.8", "30", "30.2", "30.4", "30.6", "30.8", "30.9", "31.4", "31.6", "31.8", "32", "33.9", "34.9"]}, "decides": ["shim_inner_diameter_mm", "shim_outer_diameter_mm"]},
  {"s": "souvenir", "out": ["sheet_or_piece_count"], "decides": ["souvenir_kind"]},
  {"s": "spacer", "decides": ["spacer_system", "inner_diameter_mm", "thickness_mm", "outer_diameter_mm"]},
  {"s": "stem", "lists": {"bar_clamp_diameter_mm": ["22.2", "25.4", "25.8", "26", "26.4", "31.8", "35"], "quill_diameter_mm": ["21.1", "22", "22.2", "25.4", "28.6"], "stem_steerer_clamp_diameter_mm": ["25.4", "28.6", "31.8", "38.1"], "quill_adapter_output_diameter_mm": ["25.4", "28.6"]}, "decides": ["stem_kind", "stem_steerer_clamp_diameter_mm", "quill_diameter_mm", "bar_clamp_diameter_mm", "stem_length_mm"]},
  {"s": "workshop_tool", "decides": ["tool_kind", "chain_tool_speeds"]}
]$fichas$::jsonb) as fichas;

-- Lo que decide una compra se ve también en la tienda.
update public.spec_definitions d set is_customer_visible = true, updated_at = now()
 where d.tenant_id is null and not d.is_customer_visible and exists (
   select from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id
    where tf.spec_definition_id = d.id and tf.store_highlight is not null and t.is_active and t.tenant_id is null);

-- Todo lo cambiado se revisa aquí: si una ficha quedó mal armada, no se guarda nada.
set constraints all immediate;
alter table public.spec_definitions enable trigger catalog_search_documents_forget_all;
alter table public.spec_definition_values enable trigger catalog_search_documents_forget_all;
alter table public.spec_templates enable trigger catalog_search_documents_forget_all;
alter table public.spec_template_fields enable trigger catalog_search_documents_forget_all;
update public.spec_definitions set updated_at = now() where key = 'bead_seat_diameter_mm' and tenant_id is null;

commit;
