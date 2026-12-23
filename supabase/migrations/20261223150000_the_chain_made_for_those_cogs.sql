-- La cadena hecha para esos piñones va primero (2026-12-22, R-179).
--
-- El dueño: «una Trek Marlin 5, si tiene todo de KMC para arriba, no le vaya a poner una cadena
-- [Taya]… pero si te llega una de esas del Líder, sí le podéis poner una cadena más barata». El orden
-- era por uso, así que a todas les tocaba la HV408, la económica de KMC: su caja dice 6 velocidades y
-- al taller le consta que sirve en 6, 7 y 8. Una de 8 parte ahora con la de 8, y una de 6 con ésa.
--
-- No hace falta anotar qué marca de bici es económica: en el mismo Líder hay una de $129.000 y otra
-- de $700.000. Los piñones de la bici ya dicen qué cadena le toca.
--
-- La que sirve sin ser la de esos piñones sigue en la lista, y pasa adelante si la otra no está.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  change record;
  source text := pg_get_functiondef('public.job_part_options_internal(uuid,text,text,uuid,text,numeric,uuid)'::regprocedure);
begin
  for change in select * from (values
    ($a$as agreed
      from found left join judged$a$, $b$as agreed,
           exists (select from jsonb_array_elements(judged.answer->'checks') x
                    where x->>'check' = 'cogs' and x->>'says' = 'yes' and x#>'{part,v}' ? (x#>>'{bike,v}')) as made_for
      from found left join judged$b$),
    ($a$coalesce(counted.stock > 0, true) desc,
           counted.used desc$a$, $b$coalesce(counted.stock > 0, true) desc,
           counted.made_for desc, counted.used desc$b$)
  ) as changes(anchor, replacement) loop
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual: %', left(change.anchor, 60);
    end if;
    source := replace(source, change.anchor, change.replacement);
  end loop;
  execute source;
end
$patch$;

commit;
