-- El repuesto sigue en garantía aunque la del trabajo haya vencido.
--
-- El comprobante de entrega promete dos plazos: uno por el trabajo y otro, más largo, por los repuestos que puso el taller. La tabla de
-- trabajos, el calendario, el reclamo de garantía y lo que lee Claude al repasar un chat salen de mechanic_job_service_warranty_view, que sólo
-- conocía el primero. El 2027-01-01 eran 65 entregas con el repuesto vigente en el papel del cliente y «vencida» en el ERP.
--
-- La vista agrega parts_warranty_open_until: hasta cuándo responde el taller por los repuestos, sólo si puso alguno y el plazo sigue corriendo.
-- Sale del mismo comprobante que tiene el cliente. La ficha que lee Claude lo dice en «garantia». Ningún plazo cambia, ni quién decide un reclamo.
--
-- No escribe datos ni manda mensajes. Prueba: supabase/tests/a_part_outlives_the_service_warranty.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20270101030517_a_part_outlives_the_service_warranty.sql

begin;

set local lock_timeout = '3s';

do $$
declare
  v_body text := rtrim(pg_get_viewdef('public.mechanic_job_service_warranty_view'::regclass, true), E'; \n');
  v_from constant text := E'\n   FROM mechanic_jobs job\n';
  v_where constant text := E'\n  WHERE job.workflow_kind <> ''sale''::text';
begin
  if v_body ~ 'parts_warranty_open_until' then
    return;
  end if;
  if (length(v_body) - length(replace(v_body, v_from, ''))) / length(v_from) <> 1
     or (length(v_body) - length(replace(v_body, v_where, ''))) / length(v_where) <> 1 then
    raise exception 'mechanic_job_service_warranty_view no es la esperada';
  end if;
  v_body := replace(v_body, v_from, E',\n    parts.open_until AS parts_warranty_open_until' || v_from);
  v_body := replace(v_body, v_where, E'\n     LEFT JOIN LATERAL ( SELECT document.parts_warranty_expires_at AS open_until
           FROM mechanic_job_delivery_documents document
          WHERE warranty.id IS NOT NULL AND document.tenant_id = job.tenant_id AND document.job_id = job.id
            AND document.parts_warranty_months > 0 AND document.parts_warranty_expires_at >= clock_timestamp()
            AND document.snapshot @> ''{"lines": [{"kind": "part"}]}''::jsonb
          LIMIT 1) parts ON true' || v_where);
  -- «create or replace view» borra las opciones: security_invoker se declara de nuevo.
  execute 'create or replace view public.mechanic_job_service_warranty_view with (security_invoker = true) as ' || v_body;
end;
$$;

comment on column public.mechanic_job_service_warranty_view.parts_warranty_open_until is
  'Hasta cuándo responde el taller por los repuestos que puso, según el comprobante de entrega. Nulo si no puso ninguno o si ya venció.';

do $$
declare
  v_source text := pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure);
  v_old constant text := $a$                 when 'expired' then 'vencida'
                 else warranty.warranty_state end,
               'vence', to_char(
                 warranty.warranty_expires_at at time zone 'America/Santiago',
                 'YYYY-MM-DD')
             )$a$;
  v_new constant text := $b$                 when 'expired' then case when warranty.parts_warranty_open_until is null then 'vencida'
                   else 'vencida por el trabajo, vigente por los repuestos que puso el taller' end
                 else warranty.warranty_state end,
               'vence', to_char(
                 warranty.warranty_expires_at at time zone 'America/Santiago',
                 'YYYY-MM-DD')
             ) || jsonb_strip_nulls(jsonb_build_object(
               'repuestos_hasta', to_char(
                 warranty.parts_warranty_open_until at time zone 'America/Santiago',
                 'YYYY-MM-DD')))$b$;
begin
  if position(v_new in v_source) > 0 then
    return;
  end if;
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'chat_review_job_card_internal no es la esperada';
  end if;
  execute replace(v_source, v_old, v_new);
end;
$$;

commit;
