-- Deshace 20270102286000_each_measure_in_shop_words.
begin;
set local lock_timeout = '4s';

CREATE OR REPLACE FUNCTION public.fit_phrase_internal(p_key text, p_v jsonb, p_reads jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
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
  if p_key like '%WheelBsdMm' then
    return coalesce((select r.says || ' (' || token || ')' from (values ('622','Aro 29 o 700C'),('584','Aro 27,5'),('559','Aro 26'),('507','Aro 24'),
      ('406','Aro 20'),('305','Aro 16'),('355','Aro 18'),('254','Aro 14'),('203','Aro 12'),('451','Aro 20 angosto'),('349','Aro 16 angosto'),
      ('540','Aro 24 angosto'),('630','Aro 27'),('571','650C'),('590','26 × 1 3/8')) r(bsd,says) where r.bsd = token), token || ' mm');
  end if;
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
end $function$;

commit;
