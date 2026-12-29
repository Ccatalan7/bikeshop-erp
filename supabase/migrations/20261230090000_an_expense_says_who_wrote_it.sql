-- Un gasto dice quién lo anotó.
--
-- «Gastos Rápidos» y el formulario crean la fila sin autor: la columna `created_by`
-- existía y la llenaban sólo la nómina y algunas funciones del servidor. El aviso al
-- dueño sí nombraba a la persona, porque la leía de la sesión en ese momento; el gasto,
-- no. Las compras y las ventas ya lo guardan con este mismo disparador.
--
-- Lo que anota el servidor sigue sin persona, porque no la hubo.
--
-- Vuelta atrás: drop trigger trg_expenses_set_created_by on public.expenses;

begin;

set local lock_timeout = '3s';

create or replace trigger trg_expenses_set_created_by
  before insert on public.expenses
  for each row execute function public.set_created_by();

commit;
