-- Una pastilla de disco se agrupa por su forma, no por la marca del freno (2026-12-20).
--
-- «Lo que no puede faltar» juntaba en «Pastillas de disco Avid y SRAM» todo lo que dijera
-- «Avid» o «SRAM» en el nombre. Ahí caían tres formas que no se intercambian: la de Level y
-- DB, la de Guide y G2, y la de BB7 y Juicy (SRAM, «Disc Brake Pad Identification», Rev J).
-- Una que no calza contaba como si hubiera, y quien compra pedía o dejaba de pedir mal. Y una
-- pastilla de esas mismas formas que no nombrara la marca no entraba en ninguna parte.
--
-- La forma ya tiene su dato en la ficha (`pad_shape_code`, K25 del registro de
-- compatibilidad). Desde aquí manda ese dato: lo que va entre paréntesis es explicación. Sin
-- forma escrita la pastilla no se agrupa: marca no es medida. Los códigos que ya son una forma
-- (B01, DS-xx, BB5, Zoom) siguen igual.

begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_change record;
  v_def text;
begin
  for v_change in
    select * from (values
      ('public.stock_need_facts_internal(uuid)',
       $a$'brake_actuation', 'wheel_position'$a$,
       $b$'brake_actuation', 'pad_shape_code', 'wheel_position'$b$),
      ('public.stock_need_internal(text, text, jsonb)',
       $a$elsif n ~ 'avid|sram' then label := 'Pastillas de disco Avid y SRAM'; need_key := 'pastillas:avid-sram';$a$,
       $b$elsif btrim(regexp_replace(coalesce(f->>'pad_shape_code', ''), '\s*\(.*$', '')) <> '' then
      v_kind := btrim(regexp_replace(f->>'pad_shape_code', '\s*\(.*$', ''));
      label := 'Pastillas de disco ' || v_kind;
      need_key := 'pastillas:' || btrim(regexp_replace(public.stock_need_fold_internal(v_kind), '[^a-z0-9]+', '-', 'g'), '-');$b$)
    ) as change(fn, was, becomes)
  loop
    v_def := pg_get_functiondef(v_change.fn::regprocedure);
    -- Aplicada de nuevo, no hay nada que cambiar.
    continue when position(v_change.becomes in v_def) > 0;
    if position(v_change.was in v_def) = 0 then
      raise exception '% no tiene el texto esperado', v_change.fn;
    end if;
    execute replace(v_def, v_change.was, v_change.becomes);
  end loop;
end;
$patch$;

commit;
