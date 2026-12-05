-- La v1 de la consulta de ventas del asistente se retira: el gateway usa la
-- v2, que trae lo emitido y lo cobrado juntos (20261205090000), desde el
-- despliegue de ese mismo día. Nada más en la base la llamaba.

begin;

drop function if exists public.assistant_analyze_sales_period_v1(
  text, text, text, text, text, text
);

commit;
