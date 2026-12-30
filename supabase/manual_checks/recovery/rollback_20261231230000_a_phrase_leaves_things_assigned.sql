-- Saca la ruta de «Repartir hablando». La función responde «sin_respuesta» y la app deja la frase escrita.
begin;
delete from public.claude_exam_fixtures where route = 'today_say';
delete from public.claude_model_changes where route = 'today_say';
delete from public.claude_model_routes where route = 'today_say';
commit;
