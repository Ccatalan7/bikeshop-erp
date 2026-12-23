-- Lo gastado y el rayo cortado en el Diagnóstico rápido (2026-12-22, R-179).
--
-- Dos de los ejemplos con que el dueño explicó el presupuesto esencial y el completo no se podían
-- marcar ahí: «los neumáticos muy gastados… no es vital» y «un rayo roto… eso casi no se puede».
-- Tampoco unas pastillas gastadas, que son lo tercero que más vende el taller. La base ya sabía qué
-- son (§7.6); faltaba preguntarlos.
--
-- Los neumáticos se preguntan siempre, pero no dejan pendiente una revisión ni cambian su cuenta: una
-- app anterior no los sabe mostrar, y la bici quedaría en «Hoy» para siempre. Cuentan sólo si el
-- cliente pidió mirarlos.
--
-- Un rayo cortado se ha cobrado siempre como «Centrado de rueda» (PG-00361, 705, 740, 92 y 76).
begin;
set local lock_timeout = '5s';

do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.quick_review_progress_internal(text,jsonb)', $a$(4, 'chain', 'chain:chain', 'chain', false),
      (5, 'gears', 'sprockets:sprockets', 'sprockets', false),
      (6, 'shift', 'cables:shifting', 'shifting', false),
      (7, 'hub', 'bearing:hubs', 'hubs', true)$a$, $b$(4, 'tire', 'tire:tires', 'tires', true),
      (5, 'chain', 'chain:chain', 'chain', false),
      (6, 'gears', 'sprockets:sprockets', 'sprockets', false),
      (7, 'shift', 'cables:shifting', 'shifting', false),
      (8, 'hub', 'bearing:hubs', 'hubs', true)$b$),
    -- Un freno gastado ya se miró, aunque no tenga otro síntoma.
    ('public.quick_review_progress_internal(text,jsonb)', $a$           or a.reason is not null
         else true end
$a$, $b$           or a.reason is not null
         else true end
      union
      select 'brake:brakes', a.side from public.job_sheet_asks_internal(p_sheet, null) a where a.key = 'pads:brakes' and a.reason is not null
$b$),
    ('public.quick_review_progress_internal(text,jsonb)', $a$(v_kind = 'routine' and q.ord <= 3)$a$, $b$(v_kind = 'routine' and q.ord <= 4)$b$),
    ('public.quick_review_progress_internal(text,jsonb)', $a$(v_kind = 'full' and q.ord <= 6)$a$, $b$(v_kind = 'full' and q.ord <= 7)$b$),
    ('public.quick_review_progress_internal(text,jsonb)', $a$'total', count(*), 'missing', count(*) filter (where not p.done),$a$,
     $b$'total', count(*) filter (where p.key <> 'tire' or v_kind = 'specific'), 'missing', count(*) filter (where not p.done and (p.key <> 'tire' or v_kind = 'specific')),$b$),
    -- Si frena poco y está gastado, cambiarlo es lo que lo arregla.
    ('public.finding_work_internal(text,jsonb,integer,boolean,boolean)', $a$need := case when pads >= 75 or p_seen$a$, $b$need := case when pads >= 75 or pads >= 60 and signs ? 'low_power' or p_seen$b$),
    ('public.finding_work_internal(text,jsonb,integer,boolean,boolean)', $a$      if p_seen->>'rim_condition' in ('cracked', 'replace') or p_seen->>'spoke_condition' = 'broken' then
        need := 'vital';
      else
        need := 'soon';$a$, $b$      if p_seen->>'rim_condition' in ('cracked', 'replace') then
        need := 'vital';
      else
        need := case when p_seen->>'spoke_condition' = 'broken' then 'vital' else 'soon' end;$b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %: %', change.fn, left(change.anchor, 60);
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;

commit;
