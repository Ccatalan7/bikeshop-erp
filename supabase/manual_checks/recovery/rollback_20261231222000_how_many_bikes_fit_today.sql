-- Vuelta atrás de 20261231222000_how_many_bikes_fit_today.sql. No guarda nada: apagarla basta casi siempre
-- (`company_settings.today_day_fit_mode` distinto de `on`). La app, sin la función, no muestra nada.
begin;

drop function public.workshop_day_fit_v1();
drop function public.workshop_day_fit_internal(uuid, timestamptz);
delete from public.company_settings where key = 'today_day_fit_mode';

commit;
