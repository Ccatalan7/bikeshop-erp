-- Verifica 20261218170000_what_was_asked_and_no_line_has.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Los rayos son su propio asunto, y lo que sigue a una limpieza es lo que se limpia.
select 1 / ((select string_agg(a.kind || ' ' || a.key || case when a.side <> 'none' then '@' || a.side else '' end,
                               ' | ' order by a.ord)
               from public.job_request_asks_internal('Reponer rayos atras, centrado y diagnostico completo') a)
            = 'change spokes:truing@rear | service wheel:truing@rear | full full')::integer as rayos_aparte;
select 1 / ((select string_agg(a.kind || ' ' || a.key, ' | ' order by a.ord)
               from public.job_request_asks_internal('LIMPIEZA COMPLETA DE LA BICICLETA. [SISTEMA DE TRANSMISIÓN, MARCO Y RUEDAS]') a)
            = 'service wash:cleaning')::integer as una_limpieza;

-- Lo pedido sin línea falta; con la pieza en su lado, no.
select 1 / ((select string_agg(concat_ws(' · ', g.name, g.detail, g.reason), ', ')
               from public.job_request_gaps_internal('CAMBIO DE CAMARA TRASERA', null, true, '[]'::jsonb) g)
            = 'Cámara · Atrás · Cambio pedido')::integer as falta_la_camara;
select 1 / (not exists (
              select 1 from public.job_request_gaps_internal('CAMBIO DE CAMARA TRASERA', null, true,
                '[{"path": "componentes / ruedas / camaras", "part": "tires", "service": false, "side": "rear", "name": "camara 29"}]'::jsonb)))::integer
       as la_camara_resuelve;

-- Una cámara calza por aro.
select 1 / (public.job_option_fits_internal('tube:tubes', 'CAMARA 29 X 1.75/2.35 V/AMERICANA 48mm', '{"wheel": "29"}')
            and not public.job_option_fits_internal('tube:tubes', 'CAMARA 26 X 1.50/2.20 V/AUTO 48MM', '{"wheel": "29"}'))::integer
       as camara_por_aro;

-- Las opciones conocen lo pedido que la hoja no tiene.
select 1 / (position('job_request_rules_internal' in
              pg_get_functiondef('public.job_diagnosis_gap_options_v1(text,text,uuid,text,numeric)'::regprocedure)) > 0)::integer
       as opciones_de_lo_pedido;

-- Es interna.
select 1 / (not exists (
              select 1
                from unnest(array['job_request_rules_internal()', 'job_request_gaps_internal(text,jsonb,boolean,jsonb)',
                                  'job_request_gaps_saved_internal(uuid,uuid[],boolean)', 'job_request_asks_internal(text)']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')))::integer as interna;
