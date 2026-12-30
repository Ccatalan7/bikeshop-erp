-- Vuelve a la de 20261231209000: sólo la app de prueba ve lo apagado. Basta con borrar la fila `new_things_for`.
begin;
delete from public.company_settings where key = 'new_things_for';
commit;
