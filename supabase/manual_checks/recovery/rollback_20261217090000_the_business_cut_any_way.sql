-- Vuelve al asistente sin cortes del negocio (antes de 20261217090000). Primero
-- se despliega `ai-agent-gateway` sin `cut_business`: si la ofrece y la función
-- no está, esa consulta falla. Los gráficos ya dibujados se siguen viendo; tocar
-- una barra avisa que no se pudo abrir. El recibo puede quedarse.
begin;
drop function public.assistant_cut_business_v1(text, text, text, text, text, jsonb, text, integer);
drop function public.business_cut_v1(jsonb);
drop function public.business_cut_dressed_internal(jsonb, jsonb);
drop function public.business_cut_capability_internal(text);
drop function public.business_cut_internal(uuid, text, text, text, date, date, jsonb, text, integer, timestamptz);
drop function public.business_result_cut_internal(uuid, text, date, date, jsonb, integer, timestamptz);
drop function public.business_cut_into_internal(jsonb, jsonb, text);
drop function public.business_cut_choices_internal(text, text, text, jsonb, integer);
drop function public.business_cut_dimensions_internal(text);
drop function public.business_cut_word_internal(text, text, text);
drop function public.business_cut_period_internal(date, date, date);
drop function public.business_cut_time_label_internal(text, text, boolean);
commit;
