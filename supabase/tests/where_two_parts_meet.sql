-- Ensayar después de las fichas de medidas y de motor.sql. Todo se deshace.
begin;
select no_plan();

-- El contrato de la función pura, sin depender de las fichas del día.
create function pg_temp.regla(peso text default 'stops', modo text default 'same', mapa jsonb default '{}')
returns jsonb language sql immutable as $$
  select jsonb_build_object('family','prueba', 'key','medida', 'field','medida', 'fact','medida',
    'compares',modo, 'slack',0, 'weight',peso, 'reads',mapa, 'asks','¿Qué medida dice?', 'place',2, 'is_active',true)
$$;
create function pg_temp.juzga(pieza jsonb, bici jsonb, regla jsonb default pg_temp.regla(),
                               cp text default 'verified', cb text default 'verified')
returns jsonb language sql immutable as $$
  select public.fit_by_union_internal(jsonb_build_object(
    'family','prueba', 'unions',jsonb_build_array(regla),
    'part',case when pieza is null then '{}'::jsonb else
      jsonb_build_object('medida',jsonb_build_object('v',pieza,'c',cp,'s','envase')) end,
    'bike',case when bici is null then '{}'::jsonb else
      jsonb_build_object('medida',jsonb_build_array(jsonb_build_object('v',bici,'c',cb,'s','medición'))) end))
$$;
select is(pg_temp.juzga('584','622')->>'rule', 'unions@1', 'el cálculo se identifica');
select is(pg_temp.juzga('584','622')->>'verdict', 'no', 'una diferencia verificada que impide');
select is(pg_temp.juzga('584','622',cp=>'declared')->>'verdict', 'unknown', 'la pieza sólo lo declara');
select is(pg_temp.juzga('584','622',cb=>'suggested')#>>'{checks,0,certainty}', '1', 'manda el lado menos seguro');
select is(pg_temp.juzga('584','622',pg_temp.regla(peso))#>>'{checks,0,certainty}', '2', peso || ' limita la certeza')
  from (values ('limits'),('warns')) w(peso);
select is(pg_temp.juzga('584','622',pg_temp.regla(peso))->>'verdict', 'unknown', peso || ' no descarta')
  from (values ('limits'),('warns')) w(peso);
select is(pg_temp.juzga('"nuevo"','"a"',pg_temp.regla(mapa=>'{"letra":"a"}'))#>>'{checks,0,says}',
          'maybe', 'una etiqueta sin traducción queda pendiente');
select is(pg_temp.juzga('["68","nueva"]','73',pg_temp.regla(modo=>'in_list',mapa=>'{"68":68}'))#>>'{checks,0,says}',
          'maybe', 'una lista traducida en parte no prueba una incompatibilidad');
select is(pg_temp.juzga('559','[559,590]')#>>'{checks,0,says}', 'maybe', 'sólo calza con un diámetro posible');
select is(pg_temp.juzga('["68","73"]','[68,73]',pg_temp.regla(modo=>'in_list',mapa=>'{"68":68,"73":73}'))->>'verdict',
          'fits', 'una lista que cubre todas las alternativas');
select is(pg_temp.juzga('622','[559,590]')->>'verdict', 'no', 'no calza con ninguna opción verificada');
select is(pg_temp.juzga('34','32',pg_temp.regla(modo=>'at_least'))->>'verdict', 'fits', 'el mínimo lo pide la bici');
select is(pg_temp.juzga('34','32',pg_temp.regla(modo=>'at_most'))->>'verdict', 'no', 'también el máximo');
select is(pg_temp.juzga('32','32',pg_temp.regla(modo=>'at_most'))->>'verdict', 'fits', 'el máximo entra');
select is(pg_temp.juzga('"31.80"','32',pg_temp.regla() || '{"slack":0.2}'::jsonb)->>'verdict', 'fits',
          'el límite de tolerancia entra, incluso con medidas de lista');
select ok(pg_temp.juzga('622',null)->'checks' @> '[{"says":"missing","who":"bike"}]', 'falta en la bici');
select ok(pg_temp.juzga(null,'622')->'checks' @> '[{"says":"missing","who":"part"}]', 'falta en el repuesto');
select is(public.fit_by_union_internal(jsonb_build_object(
    'family','prueba','unions',jsonb_build_array(pg_temp.regla()),'bike','{}'::jsonb,
    'part','{"none":["medida"]}'::jsonb))->'checks', '[]'::jsonb, 'una medida que no corresponde no se pide');
select is(public.fit_by_union_internal(jsonb_build_object(
    'family','prueba','unions',jsonb_build_array(pg_temp.regla()),
    'bike','{"medida":[{"v":584,"c":"verified"},{"v":622,"c":"verified"}]}'::jsonb,
    'part','{"medida":{"v":622,"c":"verified"}}'::jsonb))->>'verdict',
    'conflict', 'dos fuentes verificadas discrepan sobre el mismo dato');
select is(public.fit_by_union_internal(jsonb_build_object(
    'family','prueba', 'unions',jsonb_build_array(
      pg_temp.regla('warns') || '{"key":"aviso","fact":"aviso","asks":"¿Y el aviso?","place":1}',
      pg_temp.regla()),
    'part','{"medida":{"v":32,"c":"verified"}}'::jsonb,
    'bike','{"medida":[{"v":32,"c":"suggested"}]}'::jsonb))->>'ask',
    '¿Qué medida dice?', 'primero confirmar lo que podría impedir el montaje, incluso antes de un aviso sin dato');

-- El ancho tiene que entrar en la fila de ese diámetro.
create function pg_temp.camara(ancho integer) returns jsonb language sql immutable as $$
  select public.fit_judge_internal(jsonb_set('{
    "family":"tube",
    "wheel":{"size":[{"v":622,"c":"verified"}],"width":[{"v":0,"c":"verified"}],"valve":[{"v":"presta","c":"verified"}]},
    "part":{"rows":{"c":"verified","v":[{"bsd":622,"lo":25,"hi":32},{"bsd":630,"lo":40,"hi":50}]},
            "valve":[{"v":"presta","c":"verified"}]}}', '{wheel,width,0,v}', to_jsonb(ancho)))
$$;
select is(pg_temp.camara(45)#>>'{checks,1,says}', 'maybe', 'el ancho 45 sólo entra en la fila de 630');
select is(pg_temp.camara(45)->>'offer', 'false', 'esa fila no autoriza ofrecer la cámara en 622');
select is(pg_temp.camara(32)->>'verdict', 'fits', 'el ancho 32 sí entra en la fila de 622');

-- Dos talleres. Las uniones son globales, los datos de trabajo y las existencias no.
create function pg_temp.i(n integer) returns uuid language sql immutable strict as $$
  select ('9f270199-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.i(1),'Taller Arrayán','union1@example.invalid','America/Santiago'),
  (pg_temp.i(2),'Taller Maitén','union2@example.invalid','America/Santiago');
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.i(101),pg_temp.i(1),'Cliente A',true), (pg_temp.i(102),pg_temp.i(2),'Cliente B',true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.i(n), pg_temp.i(t), pg_temp.i(100+t), 'Prueba', 'Modelo ' || n, aro
  from (values (301,1,null),(302,1,null),(303,1,null),(304,1,null),(305,1,null),
               (306,1,'26"'),(307,1,null),(308,1,null),(309,2,'29"'),(310,1,null)) x(n,t,aro);
insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values
  (pg_temp.i(1),pg_temp.i(301),'{"values":{"drivetrainConfig":"3x7","drivetrainSpeeds":21,"freehubType":"threaded_freewheel"},
      "confirmed":{"drivetrainConfig":true,"freehubType":true},"sources":{"drivetrainConfig":"mechanic","freehubType":"mechanic"}}'),
  (pg_temp.i(1),pg_temp.i(302),'{"values":{"bottomBracketFamily":"bsa_threaded","bbShellWidthMm":73.0,"spindleInterface":"hollowtech_24"},
      "confirmed":{"bottomBracketFamily":true,"bbShellWidthMm":true,"spindleInterface":true}}'),
  (pg_temp.i(1),pg_temp.i(303),'{"values":{"frontBrakePadShape":"B01S"},"confirmed":{"frontBrakePadShape":true}}'),
  (pg_temp.i(1),pg_temp.i(304),'{"values":{"frontWheelBsdMm":622,"rearWheelBsdMm":584},
      "sources":{"frontWheelBsdMm":"mechanic","rearWheelBsdMm":"mechanic"},"confirmed":{"frontWheelBsdMm":true,"rearWheelBsdMm":true}}'),
  (pg_temp.i(1),pg_temp.i(305),'{"values":{"frontWheelBsdMm":584,"rearWheelBsdMm":584},
      "sources":{"frontWheelBsdMm":"photo","rearWheelBsdMm":"mechanic"}}'),
  (pg_temp.i(1),pg_temp.i(307),'{"values":{"frontWheelBsdMm":622},"sources":{"frontWheelBsdMm":"history"}}'),
  (pg_temp.i(1),pg_temp.i(308),'{"values":{"frontWheelBsdMm":622,"rearWheelBsdMm":622},
      "confirmed":{"frontWheelBsdMm":true,"rearWheelBsdMm":true}}'),
  (pg_temp.i(1),pg_temp.i(310),'{
    "values":{"handlebarClampMm":31.8,"controlsBarDiameterMm":22.2,"steererFit":"tapered_1_1_8_1_5","steererThreaded":false,
              "frontBrakeMount":"Post Mount","rearBrakeMount":"Flat Mount","frontRotorSizeMm":180,"rearRotorSizeMm":160},
    "confirmed":{"handlebarClampMm":true,"controlsBarDiameterMm":true,"steererFit":true,"steererThreaded":true,
                 "frontBrakeMount":true,"rearBrakeMount":true,"frontRotorSizeMm":true,"rearRotorSizeMm":true}}');

insert into public.products (id, tenant_id, name, sku, price, spec_template_id, inventory_qty, is_active)
select pg_temp.i(n), pg_temp.i(t), nombre, 'UN-' || n, precio,
       (select id from public.spec_templates where key = ficha and tenant_id is null and is_active),
       stock, n <> 629
  from (values
    (601,1,'cassette','Cassette HG de 8',19000,1),
    (602,1,'hub','Maza trasera HG de 36 hoyos',33000,1),
    (603,1,'shifter','Mando derecho de 8',15000,1),
    (604,1,'freewheel','Piñón de rosca',11000,1),
    (605,1,'bottom_bracket','Motor cuadrado 68 × 122,5',12000,1),
    (606,1,'bottom_bracket','Motor integrado para 68 y 73',21000,1),
    (607,1,'crankset','Volante con bielas 9/16',30000,1),
    (608,1,'pedal','Pedal de 1/2',9900,1),
    (609,1,'rim','Llanta de 32 hoyos',25000,1),
    (610,1,'cassette','Cassette HG de 7',17000,1),
    (611,1,'grip','Puño para 22,2',8000,1),
    (612,1,'bottom_bracket','Motor sin dato de eje',12000,0),
    (613,1,'brake_pad','Pastilla B01S de resina',9500,3),
    (614,1,'brake_pad','Pastilla B01S metálica',10500,1),
    (615,1,'rotor','Disco sólo resina',15000,2),
    (616,1,'stem','Tee Ahead 28,6 × 31,8',19000,1),
    (617,1,'brake_mount_adapter','Adaptador Post Mount 180 y 160',8900,1),
    (618,1,'brake_pad','Pastilla B01S semimetálica',12500,1),
    (620,1,'tire','Neumático 622 disponible',24000,3),
    (621,1,'tire','Neumático 622 agotado',15000,0),
    (622,1,'tire','Neumático 584',18000,2),
    (623,1,'tire','Neumático declarado A',9600,1),
    (624,1,'tire','Neumático declarado B',9100,1),
    (625,1,'tire','Neumático declarado C',9200,1),
    (626,1,'tire','Neumático declarado D',9300,1),
    (627,1,'tire','Neumático sin ficha llena',8000,4),
    (628,2,'tire','Neumático del otro taller',5000,8),
    (629,1,'tire','Neumático inactivo',4000,9)
  ) x(n,t,ficha,nombre,precio,stock);

-- El rótulo se guarda según el tipo vigente. Los datos de lista se resuelven a sus IDs reales.
create function pg_temp.llena(n integer, datos jsonb, verificado boolean default true) returns void
language plpgsql as $$
declare
  par record;
  d record;
  hecho uuid;
  opciones jsonb;
  escritas integer;
begin
  for par in select * from jsonb_each(datos) loop
    select x.id, x.data_type into strict d from public.spec_definitions x
     where x.tenant_id is null and x.key = par.key;
    insert into public.spec_facts (tenant_id,subject_type,subject_id,spec_definition_id,source,confirmed,
                                   value_number,value_boolean,value_text,value_json)
    values (pg_temp.i(1),'product',pg_temp.i(n),d.id,case when verificado then 'mechanic' else 'supplier_text' end,verificado,
            case when d.data_type = 'number' then (par.value #>> '{}')::numeric end,
            case when d.data_type = 'boolean' then (par.value #>> '{}')::boolean end,
            case when d.data_type = 'text' then par.value #>> '{}' end,
            case when d.data_type = 'json' then par.value end)
    returning id into hecho;
    if d.data_type in ('single_select','multi_select') then
      opciones := case when jsonb_typeof(par.value) = 'array' then par.value else jsonb_build_array(par.value) end;
      insert into public.spec_fact_values (fact_id,value_id,position)
      select hecho, v.id, (o.pos-1)::integer
        from jsonb_array_elements_text(opciones) with ordinality o(etiqueta,pos)
        join public.spec_definition_values v on v.spec_definition_id = d.id and v.tenant_id is null
                                          and v.is_active and v.label = o.etiqueta;
      get diagnostics escritas = row_count;
      if escritas <> jsonb_array_length(opciones) then
        raise exception 'La ficha de prueba no pudo guardar %.% (%)', n, par.key, opciones;
      end if;
    end if;
  end loop;
end $$;
do $$
declare
  hg constant text := 'Shimano HG spline M (8/9/10v y MTB 11v; ROAD 11v y 7v sólo según filas C-731; LINKGLIDE según C-649)';
  bsa constant text := 'BSA / Caja inglesa 34,8 mm (1.37") x 24';
begin
  perform pg_temp.llena(601,jsonb_build_object('sprocket_count',8,'cassette_spline_standard',hg));
  perform pg_temp.llena(602,jsonb_build_object('hub_package_position','Trasera','spoke_hole_count',36,
            'hub_drive_receiver_kind','Núcleo de cassette','cassette_spline_standard',hg));
  perform pg_temp.llena(603,'{"shifter_position":"Derecho (trasero)","shifter_indexed_positions":8,"handlebar_clamp_mm":22.2}');
  perform pg_temp.llena(604,'{"sprocket_count":7,"freewheel_thread_standard":"1.37\" x 24 tpi (ISO)"}');
  perform pg_temp.llena(605,jsonb_build_object('includes_spindle',true,'bb_shell_standard',bsa,
            'bb_shell_width_mm',68,'spindle_interface','Cuadrado JIS','spindle_length_mm',122.5));
  perform pg_temp.llena(606,jsonb_build_object('includes_spindle',false,'bb_shell_standard',bsa,
            'bb_shell_widths_mm',jsonb_build_array('68','73'),'spindle_interface_accepted',jsonb_build_array('Hollowtech / 24mm')));
  perform pg_temp.llena(607,'{"pedal_thread":"9/16"}');
  perform pg_temp.llena(608,'{"pedal_thread_standard":"1/2\" x 20 TPI"}');
  perform pg_temp.llena(609,'{"spoke_hole_count":32}');
  perform pg_temp.llena(610,jsonb_build_object('sprocket_count',7,'cassette_spline_standard',hg));
  perform pg_temp.llena(611,'{"grip_bar_nominal_diameter_mm":22.2}');
  perform pg_temp.llena(612,jsonb_build_object('bb_shell_standard',bsa));
  perform pg_temp.llena(613,'{"braking_surface":"Disco","pad_shape_code":"B01S","compound_type":"Orgánico (resina)"}');
  perform pg_temp.llena(614,'{"braking_surface":"Disco","pad_shape_code":"B01S","compound_type":"Metálico"}');
  perform pg_temp.llena(615,'{"pad_compound_restriction":"Sólo resina"}');
  perform pg_temp.llena(616,'{"stem_kind":"Ahead (sin rosca)","stem_steerer_clamp_diameter_mm":28.6,"bar_clamp_diameter_mm":31.8}');
  perform pg_temp.llena(617,'{"frame_mount":"Post Mount","adapter_front_rotor_mm":180,"adapter_rear_rotor_mm":160}');
  perform pg_temp.llena(618,'{"braking_surface":"Disco","pad_shape_code":"B01S","compound_type":"Semi-Metálico"}');
  perform pg_temp.llena(620,'{"bead_seat_diameter_mm":622}');
  perform pg_temp.llena(621,'{"bead_seat_diameter_mm":622}');
  perform pg_temp.llena(622,'{"bead_seat_diameter_mm":584}');
  for n in 623..626 loop
    perform pg_temp.llena(n,'{"bead_seat_diameter_mm":622}',false);
  end loop;
end $$;

create function pg_temp.calce(ficha text, bici integer, pieza integer, lado text default null,
                                trabajo integer default null, momento timestamptz default now())
returns jsonb language sql stable as $$
  select public.fit_judge_internal(
    public.fit_bike_internal(pg_temp.i(1),ficha,pg_temp.i(bici),lado,pg_temp.i(trabajo),momento)
    || jsonb_build_object('family',ficha,'part',p.part))
  from public.fit_parts_internal(pg_temp.i(1),ficha,array[pg_temp.i(pieza)]) p
  where p.product_id = pg_temp.i(pieza)
$$;
create function pg_temp.dice(r jsonb, k text) returns text language sql immutable as $$
  select c->>'says' from jsonb_array_elements(r->'checks') c where c->>'check' = k
$$;
select is(pg_temp.dice(pg_temp.calce('cassette',301,601),'cassette-pinones'), 'no',
          'el cassette de 8 no coincide con los 7 de 3x7');
select is(pg_temp.calce('cassette',301,601)->>'verdict','unknown',
          'el aviso de piñones distintos no basta para descartar');
select is(pg_temp.dice(pg_temp.calce('bottom_bracket',302,605),'motor-ancho-unico'),'no',
          'el motor de 68 no entra en la caja de 73');
select is(pg_temp.calce('bottom_bracket',302,605)->>'verdict','no','el ancho de la caja impide');
select ok((select part->'none' ?& array['bb_shell_width_mm','spindle_length_mm','spindle_interface']
             from public.fit_parts_internal(pg_temp.i(1),'bottom_bracket',array[pg_temp.i(606)])),
          'las cubetas sin eje no tienen ancho único ni largo ni punta de eje');
select is(pg_temp.calce('bottom_bracket',302,606)->>'verdict','fits',
          'el motor integrado admite 68 y 73, la caja y el eje coinciden');
select is(pg_temp.dice(pg_temp.calce('bottom_bracket',302,606),'motor-anchos-admitidos'),'yes',
          'se usa la lista de anchos del integrado');
select is(pg_temp.dice(pg_temp.calce('bottom_bracket',302,606),'motor-ancho-unico'),null,
          'no queda otra pregunta por el ancho del mismo motor');
select is(pg_temp.calce('bottom_bracket',302,612)->>'verdict','unknown',
          'si se ignora si trae eje, las medidas pendientes no se pueden dar por resueltas');
select is(pg_temp.calce('stem',310,616)->>'verdict','fits',
          'la tee abraza el centro de 31,8 y la parte superior de 28,6 del tubo cónico');
select is(pg_temp.dice(pg_temp.calce('stem',310,616),'tee-horquilla-espiga'),null,
          'una tee Ahead no pide el diámetro interior de la espiga');
select is(pg_temp.calce('brake_mount_adapter',310,617,'front')->>'verdict','fits',
          'el adaptador es Post Mount para disco de 180 adelante');
select is(pg_temp.calce('brake_mount_adapter',310,617,'rear')->>'verdict','no',
          'atrás coincide el disco de 160 pero la fijación es Flat Mount');
select is(pg_temp.calce('brake_mount_adapter',310,617)->>'verdict','unknown',
          'sin lado, un rechazo de atrás no descarta el adaptador de adelante');
select ok(nullif(pg_temp.calce('brake_mount_adapter',310,617)->>'ask','') is not null,
          'sin saber qué lado se va a usar, hace una pregunta');

-- Como en la prueba de ficha, las líneas inventadas no pasan por caja ni cierran órdenes.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, status, arrival_date, completed_at, created_at)
select pg_temp.i(n),pg_temp.i(1),'UN-' || n,pg_temp.i(101),pg_temp.i(bici),'ENTREGADO',
       current_date - 2, current_date - 1, current_date - 2
  from (values (701,301),(702,303),(703,307)) x(n,bici);
insert into public.mechanic_job_items (id,tenant_id,job_id,product_id,product_name,quantity,unit_price,total_price,
                                       item_type,created_at,location_key)
select pg_temp.i(n),pg_temp.i(1),pg_temp.i(trabajo),p.id,p.name,1,1000,1000,'product',current_date - 2,coalesce(lado,'none')
  from (values (801,701,601,'rear'),(802,701,602,'rear'),(803,701,603,null),
               (804,702,607,null),(805,703,620,'front'),(806,702,611,null),(807,702,615,'front'),
               (808,703,623,'rear')) x(n,trabajo,pieza,lado)
  join public.products p on p.tenant_id = pg_temp.i(1) and p.id = pg_temp.i(pieza);
set local session_replication_role = origin;

select is(pg_temp.calce('cassette',301,601,'rear',701,current_date-2)->>'verdict','fits',
          'con la maza HG y el mando de 8 del trabajo calzan las dos uniones');
select is((select (answer->>'verdict',better,against)::text
             from public.fit_exam_internal(pg_temp.i(1),'cassette',now()-interval '1 week')
            where line_id = pg_temp.i(801) and product_id = pg_temp.i(601)),'(fits,0,1)',
          'el examen reconstruye el montaje y deja el cassette de 8 antes que el de 7');
select is(pg_temp.calce('freewheel',301,604,'rear')->>'verdict','no',
          'el piñón de rosca no se instala en la maza de cassette que quedó');
select is(pg_temp.calce('pedal',303,608)->>'verdict','no',
          'el pedal de 1/2 no entra en la biela de 9/16 instalada');
select is(pg_temp.calce('pedal',303,608,momento=>now()-interval '5 days')->>'verdict','unknown',
          'antes de la instalación no se conoce la rosca de la biela');
select is(pg_temp.dice(pg_temp.calce('shifter',303,603),'mando-manubrio'),'yes',
          'sin ficha del manubrio, el enlace del puño instalado informa el diámetro al mando');
select is(pg_temp.dice(pg_temp.calce('shifter',303,603),'mando-platos'),null,
          'un mando derecho no pregunta por los platos');
select is(pg_temp.calce('brake_pad',303,613,'front')->>'verdict','fits',
          'pastilla de resina en disco sólo para resina, con forma verificada y sin pedir fijación de patín');
select is(pg_temp.calce('brake_pad',303,614,'front')->>'verdict','no',
          'con la misma forma, el disco descarta la metálica');
select is(pg_temp.dice(pg_temp.calce('brake_pad',303,618,'front'),'pastilla-compuesto'),'maybe',
          'la etiqueta semimetálica sin traducción en la unión pide confirmación');
select is(pg_temp.calce('rim',301,609,'rear')->>'verdict','no',
          'llanta de 32 hoyos con maza trasera de 36');
select is(pg_temp.dice(pg_temp.calce('rim',301,609,'front'),'llanta-maza-hoyos'),'missing',
          'la maza de atrás no dice los hoyos de adelante');
select is(pg_temp.calce('hub',304,602,'front')->>'verdict','no',
          'una maza trasera verificada no se ofrece para adelante');

select is(pg_temp.calce('tire',304,620,'rear')->>'verdict','no',
          'rueda trasera de 584 y neumático de 622, ambos verificados');
select is(pg_temp.calce('tire',304,620,'front')->>'verdict','fits','la misma bici tiene 622 adelante');
select is(pg_temp.calce('tire',304,620)#>>'{checks,0,says}','maybe',
          'sin lado hay dos opciones distintas, no un conflicto');
select is(pg_temp.calce('tire',305,623,'rear')->>'verdict','unknown',
          'el mismo desacuerdo sin verificar ambas medidas queda por confirmar');
select is(pg_temp.calce('tire',305,620,'front')#>>'{checks,0,certainty}','1','una foto sugiere la medida');
select is(pg_temp.calce('tire',305,620,'rear')#>>'{checks,0,certainty}','2','el mecánico la declaró');
select is(pg_temp.calce('tire',306,620,'front')#>>'{checks,0,certainty}','1','el aro anotado es una pista');
select is(pg_temp.calce('tire',306,620,'front')->>'verdict','unknown','un 26 escrito no descarta');
select is(pg_temp.calce('tire',307,620,'front',703)#>>'{checks,0,certainty}','2',
          'un dato de historia todavía sin motivo se trata como declarado');
insert into public.bike_fact_reasons (tenant_id,bike_id,fact_key,value,source,because)
values (pg_temp.i(1),pg_temp.i(307),'frontWheelBsdMm','622','history',
        jsonb_build_object('job',pg_temp.i(703)));
select ok(pg_temp.calce('tire',307,620,'front',703)->'checks' @> '[{"says":"missing","who":"bike"}]',
          'se descarta la anotación del mismo trabajo aunque no diga qué pieza la dejó');
update public.bike_fact_reasons set because = because || jsonb_build_object('product',pg_temp.i(620))
 where tenant_id = pg_temp.i(1) and bike_id = pg_temp.i(307) and fact_key = 'frontWheelBsdMm';
select is((select (r->>'verdict',r->>'agrees',r#>>'{checks,0,certainty}')::text from pg_temp.calce('tire',307,620,'front') r),'(unknown,true,2)',
          'ya entregada, el neumático puesto dice cómo es la rueda: coincide, sin darse por confirmado solo');
select ok(pg_temp.calce('rim',307,609,'front',703)->'checks'
          @> '[{"field":"bead_seat_diameter_mm","says":"missing","who":"part"}]',
          'si falta el diámetro de la llanta debe decir en qué pieza falta');

-- El glosario agrupa varios estriados HG. No acredita por sí solo la variante.
select is(pg_temp.dice(public.fit_judge_internal(jsonb_build_object(
            'family','cassette','unions',public.fit_rules_internal('cassette','rear'),
            'part',(select part from public.fit_parts_internal(pg_temp.i(1),'cassette',array[pg_temp.i(601)])),
            'bike','{"rearCogCount":[{"c":"verified","v":8}],"freehubType":[{"c":"verified","v":"shimano_hg"}]}'::jsonb)),
            'cassette-nucleo'),'maybe','un HG sin variante no confirma el estriado del cassette');
select is(public.fit_known_internal(pg_temp.i(1),'cassette',pg_temp.i(301),'rear',pg_temp.i(701),current_date-2)
            #>>'{freehubType,0,v}','shimano_hg','el estriado preciso precede a la lista de núcleos posibles de la maza');

-- También si la pieza nueva sigue sin ficha. La medida del montaje anterior caducó.
insert into public.products (id,tenant_id,name,sku,price,spec_template_id)
select pg_temp.i(630),pg_temp.i(1),'Llanta nueva sin medidas','UN-630',21000,id
  from public.spec_templates where tenant_id is null and key='rim' and is_active;
set local session_replication_role = replica;
insert into public.mechanic_jobs (id,tenant_id,job_number,customer_id,bike_id,status,arrival_date,created_at)
values (pg_temp.i(704),pg_temp.i(1),'UN-704',pg_temp.i(101),pg_temp.i(304),'EN_CURSO',current_date,current_date);
insert into public.mechanic_job_items (id,tenant_id,job_id,product_id,product_name,quantity,unit_price,total_price,
                                       item_type,created_at,location_key)
values (pg_temp.i(809),pg_temp.i(1),pg_temp.i(704),pg_temp.i(630),'Llanta',1,21000,21000,'product',current_date,'rear');
set local session_replication_role = origin;
select is(pg_temp.calce('tire',304,620,'rear',704)->>'verdict','unknown',
          'no se rechaza usando el diámetro de la llanta que sale');
select is(pg_temp.calce('tire',304,620,'front',704)->>'verdict','fits',
          'la llanta trasera nueva no deja pendiente la delantera');

-- Lo que se saca es la mejor pista de lo que va: el piñón de 7 que llevaba dice que atrás hay 7.
select is(public.fit_pick_internal('freewheel','rear',public.fit_rules_internal('freewheel','rear'),
            '{"rearCogCount":[{"v":7,"c":"verified","turn":2,"family":"freewheel"},{"v":8,"c":"declared","turn":1,"family":"freewheel"}]}')#>'{rearCogCount,0}',
          '{"v":7,"c":"declared","family":"freewheel"}'::jsonb, 'habla el que estaba antes, como declarado, y no el que se está juzgando');
select is(public.fit_pick_internal('freewheel','rear',public.fit_rules_internal('freewheel','rear'),
            '{"rearCogCount":[{"v":[6,7,8],"c":"declared","turn":2,"family":"chain"}]}'), '{}'::jsonb,
          'la cadena de 6, 7 y 8 no dice cuántos piñones hay');
select is(public.fit_case_internal('chain',null,'[]','{"rearCogCount":[{"v":[6,7,8],"c":"declared"}]}')#>'{drive,rear,0,v}', '8'::jsonb,
          'para otra cadena alcanza: de 4 a 8 es la misma');
select is(public.fit_case_internal('chain',null,'[]','{"rearCogCount":[{"v":[8,9],"c":"declared"}]}')#>'{drive,rear}', null,
          '8 o 9 no alcanza para elegir una cadena');

-- El tablero clasifica cada producto activo, aunque su ficha esté vacía.
create temporary table panel as
select x.bici, fila as f
  from (values (303),(304),(308)) x(bici)
 cross join lateral jsonb_array_elements(public.bike_fit_board_internal(pg_temp.i(1),pg_temp.i(x.bici))->'families') fila;
select ok((select not (f->'missing' ? '{side}RimPadStudType') and f->>'ask' is null
             from panel where bici=303 and f @> '{"family":"brake_pad","side":"front"}'),
          'con el disco y la forma confirmados no se pregunta por un patín de llanta');
select is((select count(*)::integer from panel where bici = 304 and f->>'family' = 'tire'),2,
          'hay una fila por rueda cuando piden cosas distintas');
select is((select count(*)::integer from panel where bici = 308 and f->>'family' = 'tire'),1,
          'un solo resumen si piden lo mismo');
select is((select jsonb_build_object('total',f->'total','calza',f->'fits','coincide',f->'agree','con_stock',f->'in_stock','falta',f->'pending','no',f->'no')
             from panel where bici = 304 and f @> '{"family":"tire","side":"front"}'),
          '{"total":8,"calza":2,"coincide":4,"con_stock":5,"falta":1,"no":1}'::jsonb,
          'delante calzan dos, cuatro coinciden sin que nadie lo confirme, a una le falta la medida y se descarta una');
select is((select f#>>'{products,0,product_id}' from panel where bici = 304 and f @> '{"family":"tire","side":"front"}'),
          pg_temp.i(620)::text,'primero el 622 con stock, aunque el agotado sea más barato');
select is((select f#>>'{products,0,product_id}' from panel where bici = 304 and f @> '{"family":"tire","side":"rear"}'),
          pg_temp.i(622)::text,'atrás va primero el 584');
select is((select string_agg(r.p->>'product_id',',' order by r.pos)
             from panel cross join lateral jsonb_array_elements(f->'products') with ordinality r(p,pos)
            where bici = 304 and f @> '{"family":"tire","side":"front"}'
              and (r.p->>'product_id')::uuid in (pg_temp.i(623),pg_temp.i(624),pg_temp.i(625))),
          concat_ws(',',pg_temp.i(623),pg_temp.i(624),pg_temp.i(625)),
          'a igual calce y stock se ordena por uso en el taller y luego por precio');
select ok((select jsonb_array_length(f->'products') = 6 and f->'reasons' @> '[{"check":"neumatico-llanta","count":1}]'
             from panel where bici = 304 and f @> '{"family":"tire","side":"front"}'),
          'seis ejemplos y el motivo del descarte');
select ok((select f->>'summary' like '%622%' and f->>'certainty' = '3'
                  and exists (select from jsonb_each(f->'known') k where k.value @> '{"c":"verified","s":"mechanic"}')
             from panel where bici = 304 and f @> '{"family":"tire","side":"front"}'),
          'el resumen del diámetro conserva certeza y procedencia');
select ok((select nullif(f->>'ask','') is not null and f->'missing' not in ('{}','[]','null')
             from panel where bici = 304 and f->>'family' = 'pedal'),
          'si falta la rosca de la biela, queda una pregunta');
select is(public.fit_known_internal(pg_temp.i(2),'tire',pg_temp.i(304),'front',null,now()),'{}'::jsonb,
          'el otro taller no obtiene los datos de la bici');
select is(public.fit_bike_internal(pg_temp.i(1),'tire',pg_temp.i(309),'rear',null,now()),null,
          'ni se usa el aro escrito en la bici del otro taller');
select is(public.bike_fit_board_internal(pg_temp.i(2),pg_temp.i(304)), null,
          'el otro taller no recibe el tablero');
select ok(not exists (select from public.fit_parts_internal(pg_temp.i(2),'tire',array[pg_temp.i(620)])),
          'el otro taller no obtiene los datos del neumático');
select ok(not exists (select from public.fit_exam_internal(pg_temp.i(2),'cassette',now()-interval '1 week')),
          'el otro taller no ve las líneas del examen');

-- Guardia del catálogo global. Una fila que quedó huérfana debe nombrarse al fallar.
create temporary view campos_vigentes as
select t.key as family, d.key as field, d.id, d.data_type, t.form_contract->'allowed_options'->d.key as permitidas
  from public.spec_templates t
  join public.spec_template_fields tf on tf.template_id = t.id and tf.tenant_id is null
  join public.spec_definitions d on d.id = tf.spec_definition_id and d.tenant_id is null
 where t.tenant_id is null and t.is_active
   and t.form_contract->'roles'->>d.key is distinct from 'legacy'
   and t.form_contract->'allowed_when'->d.key->>'kind' is distinct from 'never';
select is((select string_agg(u.key, ', ' order by u.key)
             from public.fit_unions u
             left join campos_vigentes a on a.family = u.family and a.field = u.field
             left join campos_vigentes b on b.family = u.with_family and b.field = u.with_field
            where not u.is_active or a.id is null
               or ((u.with_family is not null or u.with_field is not null) and b.id is null)),
          null,'ambos extremos de cada unión activa apuntan a campos de sus fichas vigentes');
select ok(not exists (
  select from public.fit_unions where nullif(btrim(asks),'') is null or nullif(btrim(says),'') is null
     or nullif(btrim(solves),'') is null or jsonb_array_length(sources) = 0
), 'cada unión explica, orienta, pregunta y trae su fuente');

-- En listas vale la etiqueta estable, nunca el texto que se muestra en pantalla.
create temporary view ofrecidas as
select u.key, u.field, c.data_type, u.reads, v.label
  from public.fit_unions u join campos_vigentes c using (family,field)
  join public.spec_definition_values v on v.spec_definition_id = c.id and v.is_active and v.tenant_id is null
 where c.data_type in ('single_select','multi_select') and (c.permitidas is null or c.permitidas ? v.label)
union all
select u.key, u.field, c.data_type, u.reads, v.label
  from public.fit_unions u join campos_vigentes c using (family,field)
 cross join lateral jsonb_array_elements_text(case when c.data_type = 'boolean' then '["true","false"]'::jsonb
                                                  else c.permitidas end) v(label)
 where c.data_type in ('number','boolean');
select is((select string_agg(u.key || ' → ' || m.etiqueta, ', ' order by u.key,m.etiqueta)
             from public.fit_unions u
            cross join lateral jsonb_object_keys(u.reads) m(etiqueta)
            where not exists (select from ofrecidas o where o.key = u.key and o.label = m.etiqueta)),
          null, 'toda etiqueta traducida se puede elegir en esa ficha');

-- Una excepción no equivale a coincidencia. Listas cerradas, para que una etiqueta nueva haga fallar la prueba.
with pendientes(campo,etiquetas,motivo) as (values
  ('spoke_head_interface',array['Otro anclaje OEM'],'no identifica el anclaje del rayo'),
  ('hub_drive_receiver_kind',array['Otro','Piñón retenido por anillo'],'no identifica un núcleo o hilo de la lista de la bici'),
  ('cassette_spline_standard',array['SRAM XD SLIM'],'la bici no distingue XD SLIM de XD'),
  ('bb_shell_standard',array['BB386EVO 46 mm','BB90 / BB95','BBRight / OSBB','Francés 35 mm x 1',
    'Italiano 36 mm x 24','Spanish BMX 37 mm','Suizo 35 mm x 1','T47 47 mm'],'la ficha de la bici no distingue esas cajas'),
  ('spindle_interface',array['BB30 30mm','Con chaveta','Cuadrado JIS de perfil bajo','Powerspline'],
    'faltan estas puntas en la lista de la bici'),
  ('spindle_interface_accepted',array['BB30 30mm'],'falta este eje pasante en la lista de la bici'),
  ('pad_shape_code',array['Shimano G03S y J04C','MJ-944','Redonda con lengüeta','Redonda, con garozo a presión',
    'SRAM Level y DB','Shimano Deore y XT'],'falta una forma única confirmada en la bici'),
  ('compound_type',array['Cerámico','Semi-Metálico'],'el fabricante debe aprobar ese compuesto para el disco'),
  ('lever_cable_pull',array['Ajustable'],'hay que ver el ajuste de la manilla'),
  ('cable_head',array['Doble cabeza (universal)'],'hay que ver qué extremo usa'),
  ('cable_head',array['Cambio Shimano / SRAM','Cambio Campagnolo'],'son piolas de cambio'),
  ('rim_brake_family',array['Mini V-Brake','Herradura de ruta'],'falta distinguir el tiro o el alcance'),
  ('axle_type',array['Cierre rápido 10 mm (trasero)'],'la horquilla sólo recibe el eje delantero'),
  ('stem_steerer_clamp_diameter_mm',array['39.7'],'la ficha de la bici no distingue ese tubo de horquilla'),
  ('headset_upper_shis',array['EC29','EC30','EC34','EC37','EC44','EC49','IS41','IS42','ZS44','ZS49'],
    'sin la segunda medida del código SHIS no se conoce el diámetro del tubo'),
  ('headset_lower_shis',array['EC29','EC30','EC34','EC37','EC44','EC49','IS41','IS42','IS47','IS52','ZS44','ZS49','ZS56'],
    'sin la segunda medida del código SHIS no se conoce el asiento de la pista inferior')
)
select is((select string_agg(o.key || ' → ' || o.label, ', ' order by o.key,o.label)
             from ofrecidas o
            where not (o.reads ? o.label) and not (o.data_type in ('number','boolean') and o.reads = '{}')
              and not exists (select from pendientes p where p.campo = o.field and o.label = any(p.etiquetas)
                                                      and (p.campo <> 'axle_type' or o.key = 'horquilla-eje')
                                                      and nullif(btrim(p.motivo),'') is not null)),
          null, 'cada opción ofrecida se traduce o tiene una razón concreta para quedar pendiente');

-- Validar el otro sentido. Las traducciones pueden ser conjuntos de interfaces.
-- La identidad numérica también se prueba con cada medida, o con una muestra para rangos abiertos.
create temporary view medidas as
with valores as (
  select u.key, x.v from public.fit_unions u
    cross join lateral jsonb_each(u.reads) m(k,v)
    cross join lateral jsonb_array_elements(case when jsonb_typeof(m.v) = 'array' then m.v
                                                else jsonb_build_array(m.v) end) x(v)
  union all
  select o.key, o.label::jsonb
    from ofrecidas o where o.data_type in ('number','boolean') and o.reads = '{}'
  union all
  select u.key, m.v
    from public.fit_unions u join campos_vigentes c using (family,field)
    join (values ('rear_derailleur_total_capacity_teeth','38'::jsonb),('grip_length_mm','135'::jsonb),('tire_width_mm','54'::jsonb),('spoke_length_mm','262'::jsonb),
                 ('shifter_front_positions','3'::jsonb)) m(field,v) on m.field = u.field
   where u.reads = '{}' and c.permitidas is null
)
select u.key, replace(u.fact,'{side}',s.lado) as dato, v.v,
       public.bike_fact_valid_internal(replace(u.fact,'{side}',s.lado),v.v) as valida
  from public.fit_unions u
 cross join (values ('front'),('rear')) s(lado)
  left join valores v on v.key = u.key
 where s.lado = 'front' or u.fact like '%{side}%';
select is((select string_agg(distinct dato, ', ' order by dato)
             from (select key,dato from medidas group by key,dato having bool_or(valida) is not true) faltan),
          null, 'cada dato de bici y cada lado acepta al menos una medida de la unión');
select is((select string_agg(key || ' → ' || coalesce(v::text,'sin muestra'), ', ' order by key,v)
             from (select key,v from medidas group by key,v having bool_or(valida) is not true) malas),
          null, 'cada traducción o medida es válida para la bici en al menos un lado, incluido el ancho de maza');
select is((select string_agg(distinct dato, ', ' order by dato) from medidas
            where not valida and dato not in ('frontHubSpacingMm','rearHubSpacingMm')),
          null, 'salvo el ancho entre punteras, las listas compartidas son válidas para ambos lados');
select ok(not public.bike_fact_valid_internal('rearWheelBsdMm','585')
      and not public.bike_fact_valid_internal('rearCogCount','21')
      and not public.bike_fact_valid_internal('inventado','1'), 'los límites de la ficha siguen vigentes');

-- Superficie privada, aun si se incorpora una familia nueva.
select ok((select relrowsecurity from pg_class where oid = 'public.fit_unions'::regclass)
      and not exists (select from pg_policy where polrelid = 'public.fit_unions'::regclass),
          'las uniones tienen RLS y ninguna política');
select ok(not has_table_privilege(rol,'public.fit_unions','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      and not exists (
        select from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in
          ('fit_by_union_internal','fit_known_internal','fit_judge_internal','fit_bike_internal',
           'fit_parts_internal','fit_exam_internal','bike_fit_board_internal','fit_tube_internal',
           'fit_carried_internal','fit_load_internal','fit_sources_internal','fit_rules_internal',
           'fit_part_internal','fit_case_internal','fit_compare_internal','fit_values_internal',
           'fit_pick_internal','fit_both_internal','fit_phrase_internal','fit_brief_internal')
          and has_function_privilege(rol,p.oid,'EXECUTE')
      ), rol || ' no accede a las uniones ni al cálculo interno')
  from (values ('anon'),('authenticated')) x(rol);
select ok((select provolatile = 'i' and not prosecdef from pg_proc
            where oid = 'public.fit_by_union_internal(jsonb)'::regprocedure),
          'la comparación es inmutable y sin privilegios de servidor');
select is((select string_agg(p.oid::regprocedure::text, ', ' order by p.oid)
             from pg_proc p
            where p.pronamespace = 'public'::regnamespace
              and p.proname in ('fit_known_internal','fit_bike_internal','fit_parts_internal',
                                'fit_exam_internal','bike_fit_board_internal','fit_carried_internal',
                                'fit_load_internal','fit_sources_internal','fit_rules_internal')
              and (not p.prosecdef or not exists (select from unnest(p.proconfig) x where x like 'search_path=%'))),
          null,'los lectores del servidor fijan su ruta de búsqueda y se ejecutan con sus propios permisos');
select * from finish();
rollback;
