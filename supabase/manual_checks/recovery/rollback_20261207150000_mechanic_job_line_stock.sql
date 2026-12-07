-- Vuelve atrás 20261207150000 (B3.4): primero se saca la app que la lee
-- (revertir el commit de B3.4 y publicar); después se copia este archivo a una
-- migración nueva y se despliega con su --verify. Es una lectura nueva: no
-- hay definición anterior que devolver.
drop function if exists public.mechanic_job_line_stock_v1(uuid);
