begin;
select no_plan();

-- Una pastilla de disco se agrupa por su forma (20261220090000). Todo inventado.

create temp table pastillas (nombre text, forma text, espera text) on commit drop;
insert into pastillas values
  ('Pastilla Uno para Avid/Sram', 'SRAM Level y DB (2 pistones)', 'Pastillas de disco SRAM Level y DB'),
  ('Pastilla Dos BRX-9 resina', 'SRAM Level y DB (también la usa otra marca)', 'Pastillas de disco SRAM Level y DB'),
  ('Pastilla Tres SRAM metálica', 'SRAM Guide y G2 (4 pistones)', 'Pastillas de disco SRAM Guide y G2'),
  ('Pastilla Cuatro SRAM', 'Avid BB7 y Juicy', 'Pastillas de disco Avid BB7 y Juicy'),
  ('Pastilla Cinco con disipador', 'J04C (Shimano de 2 pistones)', 'Pastillas de disco J04C'),
  ('Pastilla Seis para Avid y SRAM', null, null),
  ('Pastilla Siete para SRAM', '  ', null),
  ('Pastilla Ocho para SRAM', '(2 pistones)', null),
  -- Lo que ya era una forma no cambia, tenga o no el dato.
  ('Pastillas Freno Disco MS01B/DS01', null, 'Pastillas de disco B01'),
  ('Pastillas Nueve B01S Resina', 'B01S (Shimano de 2 pistones)', 'Pastillas de disco B01'),
  ('Pastillas Freno Disco Par DS02S', 'Avid BB7 y Juicy', 'Pastillas de disco DS02'),
  ('Pastilla Diez Avid Bb5 W/spring', 'Avid BB5', 'Pastillas de disco BB5'),
  ('Pastillas Once Zoom mecánico', null, 'Pastillas de disco Zoom');
select is((select string_agg(p.nombre || ' → ' || coalesce(x.label, 'nada') || ' (esperaba ' || coalesce(p.espera, 'nada') || ')', E'\n')
             from pastillas p
             left join lateral public.stock_need_internal('Pastillas', p.nombre,
               jsonb_strip_nulls(jsonb_build_object('braking_surface', 'Disco', 'pad_shape_code', p.forma))) x on true
            where x.label is distinct from p.espera), null, 'cada pastilla cae en la necesidad de su forma');
select is((select count(distinct x.need_key)::integer || ' ' || min(x.need_key) from pastillas p
             cross join lateral public.stock_need_internal('Pastillas', p.nombre,
               jsonb_build_object('braking_surface', 'Disco', 'pad_shape_code', p.forma)) x where p.espera = 'Pastillas de disco SRAM Level y DB'),
  '1 pastillas:sram-level-y-db', 'dos marcas de la misma forma son una sola necesidad, aunque una no nombre el freno');
select is((select label from public.stock_need_internal('Pastillas', 'Patín V-brake SRAM', '{"braking_surface":"Llanta","pad_shape_code":"SRAM Level y DB"}')),
  'Patines de freno V-brake', 'un patín no se agrupa como pastilla');
select ok(position('pad_shape_code' in pg_get_functiondef('public.stock_need_facts_internal(uuid)'::regprocedure)) > 0,
  'la forma de la ficha llega al cálculo');

select * from finish();
rollback;
