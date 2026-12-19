-- R-137 · Prender la búsqueda libre no cierra las conversaciones abiertas (2026-12-19).
--
-- 20261219054000 sumó `ai.read.data` a las capacidades antes de calcular la huella de permisos. Cada
-- conversación queda atada a la huella con que partió, así que al prender el interruptor la de
-- siempre respondió «no pude procesar esa solicitud»: lo vio la primera pregunta en la app.
--
-- La huella dice quién es la persona y qué puede ver, y eso no cambió: la capacidad sale de las
-- cuatro lecturas que ya tenía y de un ajuste del taller. Va después de la huella. La base la vuelve
-- a pedir en cada consulta, así que apagarlo corta al tiro.
--
-- Prueba: supabase/tests/the_assistant_reads_the_shop.sql.
-- Vuelta atrás: la de 20261219054000, que la saca de donde esté.

begin;

set local lock_timeout = '5s';

do $move$
declare
  v_definition text := pg_get_functiondef('public.assistant_current_authority_internal_v1()'::regprocedure);
  v_print constant text := '  authority_fingerprint := encode(extensions.digest(';
  v_next constant text := '  return next;';
  v_from integer := position('  if capabilities ?& array[' in v_definition);
  v_to integer := position(v_print in v_definition);
  v_block text;
begin
  if v_from > 0 and v_to > v_from then
    v_block := substr(v_definition, v_from, v_to - v_from);
    v_definition := replace(v_definition, v_block, '');
    if position('ai.read.data' in v_definition) > 0
       or (length(v_definition) - length(replace(v_definition, v_next, ''))) <> length(v_next) then
      raise exception 'The assistant authority changed, review before patching';
    end if;
    execute replace(v_definition, v_next, v_block || v_next);
  end if;
end;
$move$;

commit;
