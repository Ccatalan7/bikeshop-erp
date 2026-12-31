-- Un trabajo cancelado no se aprueba desde el mensaje del cliente (R-379).
--
-- Al cancelar, su presupuesto queda «pendiente» y el mensaje de WhatsApp sigue con su botón: el cliente podía aprobar
-- un trabajo que ya no existe, y el taller recibía el sí como si nada. Aquí el toque no aplica y sale por el mismo
-- camino que un presupuesto vencido: el aviso en la campana, para que alguien lo converse. Un cliente que aprueba algo
-- cancelado todavía lo quiere.
--
-- No se toca el estado del presupuesto: «Deshacer» devuelve el trabajo como estaba y el mensaje vuelve a servir.
-- Decir que no, o «todavía no», sigue pasando: no abre nada.
--
-- Prueba: supabase/tests/whatsapp_quote_review_step.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231740000_a_cancelled_job_is_not_approved.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function(p.oid::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    if v_action = 'review_quote' then
      -- Sin el resumen el toque no sirve.$a$, $b$    -- Cancelado, no hay qué aprobar (20261231740000).
    if v_action = 'review_quote' and upper(btrim(coalesce(v_job.status, ''))) = 'CANCELADO' then
      raise exception 'El trabajo está cancelado'
        using errcode = '23514';
    end if;

    if v_action = 'review_quote' then
      -- Sin el resumen el toque no sirve.$b$),
  jsonb_build_array($a$    v_quotation_status := case
      when v_action in ($a$, $b$    -- Cancelado, no hay qué aprobar (20261231740000).
    if v_action in ('approve_quote', 'approve_budget', 'approve_estimate')
       and upper(btrim(coalesce(v_job.status, ''))) = 'CANCELADO' then
      raise exception 'El trabajo está cancelado'
        using errcode = '23514';
    end if;

    v_quotation_status := case
      when v_action in ($b$)))
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname = 'apply_whatsapp_job_action';

commit;
