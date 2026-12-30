-- Vuelta atrás de 20261231126000. Lo que se anotó queda anotado: son los pagos de siempre de Nóminas, y ahí se
-- deshacen. Para dejar de anotarlos desde «Hoy» sin volver atrás basta `company_settings.wages_from_today_mode = off`.
begin;
set local lock_timeout = '3s';
drop function public.wages_unpaid_v1(text);
drop function public.wages_paid_v1(text, uuid, bigint, jsonb);
drop function public.wages_paid_json_internal(public.payroll_money_operations);
drop function public.wages_sheet_v1(uuid);
drop function public.wages_people_internal(uuid, uuid);
drop function public.wages_from_today_on_internal(uuid);
drop function public.bill_sheet_v1(text);
commit;
