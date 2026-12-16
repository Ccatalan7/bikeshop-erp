-- Vuelve al asistente sin la cuenta del mes (antes de 20261217070000). Primero
-- se despliega `ai-agent-gateway` sin la herramienta: si la ofrece y la función
-- no está, esa consulta falla. El recibo puede quedarse: nadie lo usa.
begin;
drop function public.assistant_business_result_v1(integer);
drop function public.business_result_internal(uuid, integer, timestamptz);
commit;
