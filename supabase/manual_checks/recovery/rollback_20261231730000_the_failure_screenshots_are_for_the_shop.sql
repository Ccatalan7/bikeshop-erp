-- Las capturas de fallas vuelven a abrirse por su dirección. Úsese sólo si una pantalla las necesita, y por el rato
-- que tome mostrarlas con la cuenta de la persona: ver R-378. La lista sigue siendo sólo del equipo.
begin;
set local lock_timeout = '3s';
update storage.buckets set public = true where id = 'bug-screenshots';
commit;
