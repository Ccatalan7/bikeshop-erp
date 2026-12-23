-- Lo que pidió el cliente, leído en asuntos (20261218160000). La regla es pura: sin
-- datos, sólo textos escritos como se escriben en el mesón.
begin;
select no_plan();

create function pg_temp.lee(p_text text) returns text language sql as $$
  select coalesce(string_agg(a.kind || ' ' || a.key || case when a.side <> 'none' then '@' || a.side else '' end,
                             ' | ' order by a.ord), '')
    from public.job_request_asks_internal(p_text) a $$;

-- Qué se pide y de qué lado.
select is(pg_temp.lee('CAMBIO DE CAMARA TRASERA'), 'change tube:tubes@rear', 'un cambio de cámara con su lado');
select is(pg_temp.lee('Cambio neumático trasero +Diagnóstico'), 'change tire:tires@rear | full full',
  '«cambio neumático», sin «de», también es cambiar');
select is(pg_temp.lee('cambio y revision de camara trasera'), 'change tube:tubes@rear',
  'un verbo suelto vale para lo que sigue, y gana el cambio');
select is(pg_temp.lee('REVISIÓN DE MAZA TRASERA POR JUEGO REVISIÓN DE FRENO DELANTERO. DIAGNÓSTICO COMPLETO'),
  'review bearing:hubs@rear | review brake:brakes@front | full full',
  'un verbo en medio empieza otro pedido aunque no haya punto');
select is(pg_temp.lee('Revisión de transmisión y freno delantero'),
  'review drivetrain:drivetrain | review brake:brakes@front', 'lo que no trae verbo hereda el anterior');
select is(pg_temp.lee('Diangóstico general por desuso'), 'full full', 'el diagnóstico se entiende con faltas');
select is(pg_temp.lee('Revisión completa de sistema de transmisión'), 'review drivetrain:drivetrain',
  '«revisión completa» de una pieza es revisar esa pieza, no la bici entera');
select is(pg_temp.lee('Dejar bicicleta funcional y segura con lo básico'), 'full full', 'dejarla funcional es revisar todo');
select is(pg_temp.lee('Revisión de bicicleta recién armada'), 'full full', 'revisar la bici es revisar todo');
select is(pg_temp.lee('COTIZACIÓN POR ARMADO DE BICICLETA'), 'change build:assembly', 'el armado se pide como tal');

-- El lado.
select is(pg_temp.lee('REVISIÓN DE FRENOS [freno delantero con mayores problemas]'), 'review brake:brakes@both',
  'los frenos son los dos, y el delantero queda dentro');
select is(pg_temp.lee('CAMBIO DE MAZA DALANTERA MAS ENRAYADO'), 'change bearing:hubs@front | service spokes:truing@front',
  'lo que sigue unido conserva el lado, también mal escrito');
select is(pg_temp.lee('Cambio de cámara delantera y trasera'), 'change tube:tubes@both', '«delantera y trasera» son las dos');
select is(pg_temp.lee('+CAMBIO DE AMBAS PASTILLAS.'), 'change pads:brakes@both', '«ambas» va antes de la pieza');
select is(pg_temp.lee('Rueda trasera pinchada'), 'change tube:tubes@rear', 'una rueda pinchada es su cámara, de su lado');
select is(pg_temp.lee('Pastillas sueltas en caliper trasero'), 'review pads:brakes@rear | review caliper:brakes@rear',
  'cada pieza toma el lado que la acompaña');
select is(pg_temp.lee('CAMBIO DE CAMARA 26'), 'change tube:tubes', 'sin lado escrito, lo decide quien revisa');
select is(pg_temp.lee('cambio de camara aro 29'), 'change tube:tubes', '«aro 29» es una medida, no la rueda');
select is(pg_temp.lee('REVISIÓN DE FRENO DE DISCO TRASERO'), 'review brake:brakes@rear', 'el freno de disco es el freno');

-- Las palabras del taller.
select is(pg_temp.lee('CAMBIO DE PATA DE CAMBIO'), 'change derailleur:shifting', '«pata de cambio» es el cambio trasero');
select is(pg_temp.lee('+Revisión de postiza y cambio trasero. +Revisión de sistema de frenos y cambio delantero.'),
  'review hanger:shifting | review derailleur:shifting | review brake:brakes@both | review front_derailleur:shifting',
  '«cambio trasero» y «cambio delantero» son piezas, no verbos');
select is(pg_temp.lee('cambio de postiza ´regulacion cambios'), 'change hanger:shifting | service cables:shifting',
  'cada verbo con su pieza');
select is(pg_temp.lee('Freno delantero con cambio de piola'), 'review brake:brakes@front | change brake_cables:brakes@front',
  'la piola que sigue a un freno es del freno');
select is(pg_temp.lee('Cambio de piolas de ambos cambios'), 'change cables:shifting', 'la piola de los cambios es de cambio');
select is(pg_temp.lee('CENTRADO RUEDA TRASERA MAS ENRAYADO NEUMATICO NUEVO'),
  'service wheel:truing@rear | change tire:tires@rear', '«neumático nuevo» es un cambio dentro de un servicio');
select is(pg_temp.lee('INFLAR RUEDAS'), 'service tire:tires@both', 'inflar es del neumático, no de la rueda');
select is(pg_temp.lee('Revisar sonido al pedalear y maza trasera'), 'review drivetrain:drivetrain | review bearing:hubs@rear',
  'un ruido al pedalear es de la transmisión');
select is(pg_temp.lee('Limpieza de transmisión +Limpieza de cadena'), 'service dirt:cleaning | service chain:chain',
  'la limpieza de la transmisión y la de una pieza');
select is(pg_temp.lee('TRAER TAPABARROS PARA AMBAS RUEDAS'), 'change accessory:accessories',
  'un accesorio no es la rueda que lo lleva');

-- Lo que no entiende no lo inventa.
select is(pg_temp.lee('guardar bici para retirar mañana'), '', 'sin pieza ni diagnóstico, nada');
select is(pg_temp.lee(null), '', 'sin texto, nada');
select is((select string_agg(a.ord::text || '=' || a.name || '«' || a.said || '»', ' ' order by a.ord)
             from public.job_request_asks_internal('Cambio de cadena. Revisar frenos') a),
  '1=Cadena«cambio de cadena» 2=Freno«revisar frenos»', 'cada asunto lleva su nombre y lo que se dijo');

-- Es interna.
select ok(not has_function_privilege('authenticated', 'public.job_request_asks_internal(text)', 'execute'),
  'una sesión no la llama');
select ok(not has_function_privilege('anon', 'public.job_request_asks_internal(text)', 'execute'), 'nadie de afuera tampoco');

select * from finish();
rollback;
