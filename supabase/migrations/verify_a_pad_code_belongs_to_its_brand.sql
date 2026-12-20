-- El código de una marca no se cruza con el de otra y la ficha manda (20261220095000).
select 1 / (case when (
  select string_agg(x.need_key, ' ' order by p.ord)
    from (values (1, 'Pastillas MS-11C', null), (2, 'Pastillas DS11S', null), (3, 'Pastillas MS-11C', 'Zoom (redonda)'),
                 (4, 'Pastillas MS01B', null), (5, 'Pastillas resina', 'B01S (dos pistones)')) p(ord, name, shape)
    cross join lateral public.stock_need_internal('Pastillas', p.name,
      jsonb_strip_nulls(jsonb_build_object('braking_surface', 'Disco', 'pad_shape_code', p.shape))) x
) = 'pastillas:ms11c pastillas:ds11 pastillas:zoom pastillas:b01 pastillas:b01' then 1 else 0 end) as la_ficha_manda_sobre_el_codigo;
