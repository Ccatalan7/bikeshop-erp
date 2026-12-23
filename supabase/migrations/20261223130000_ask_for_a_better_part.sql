-- El asistente elige una función por lo que dice su descripción. Preguntado por «un disco mejor» para
-- un trabajo hizo once consultas sueltas y sumó el disco al precio del catálogo, sin lo que el taller
-- cobra por ponerlo (2026-12-22, R-179). La de los presupuestos ya lo sabía, pero no lo decía.
begin;
set local lock_timeout = '5s';

comment on function public.job_quote_kinds_v1(uuid, numeric) is
  'Presupuestos de un trabajo y con qué otros repuestos se puede hacer. Sirve para «algo más barato», «un disco mejor», «otra marca», «lo básico», «qué puede esperar» o «tiene $40.000» (en p_up_to va lo que el cliente puede gastar). Esencial: lo que pidió y lo que no puede esperar, con el trabajo que alcanza; recomendado: además lo que conviene; completo: todo, también lo que pide el diagnóstico y nadie puso. works numera cada trabajo (work, why = motivo del diagnóstico, need = vital, soon o later, asked = lo pidió, risky_to_wait = dejarlo es andar con algo peligroso, missing = no está en el presupuesto, amount, lowest = con menos trabajo, other_parts = el repuesto más barato y el más caro que hay en la bodega para lo mismo); does y waits son esos números. El amount de other_parts es lo que costaría la línea, con lo que el taller ya cobra por ponerlo: para el total nuevo se usa ése, no el precio del catálogo. Que calce y sirva con lo demás se mira aparte. En una bicicleta económica, de supermercado, conviene el barato; en una buena, nunca uno inferior al que trae. about = hay repuestos sin elegir, precio aproximado; open = cuántos quedan por cotizar. suggested = el que conviene ofrecer primero por lo que pidió. No cambia nada: para enviarlo se usa «Ajustar» en el trabajo.';

commit;
