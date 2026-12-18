-- Un peligro de cualquiera de los dos lados cuenta como seguridad (2026-12-18).
--
-- Una línea que cubre adelante y atrás junta sus motivos: «Suena adelante · Frena
-- poco atrás» (`job_line_sheet_reason_internal`, adelante primero). La regla de
-- seguridad miraba sólo el comienzo del texto, así que ese freno trasero que frena
-- poco no contaba como seguridad: el presupuesto no lo ponía primero, el papel no
-- decía SEGURIDAD y la versión más barata podía dejarlo fuera sin advertirlo. Con
-- los lados al revés («Frena poco adelante · Suena atrás») sí contaba: el resultado
-- dependía del orden. Ahora se mira cada motivo de la línea por separado y basta
-- uno peligroso. Lo encontró GPT al revisar el presupuesto desde el diagnóstico.

begin;

set local lock_timeout = '5s';

create or replace function public.job_reason_is_safety_internal(p_part text, p_reason text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select coalesce((
    select bool_or(case p_part
             when 'brakes' then one.reason ~ '^(Cambio urgente|Para cambiar|Gastad|Delgado|Frena|Manilla esponjosa)'
             when 'tires' then one.reason ~ '^(Para cambiar|Dañado)'
             when 'truing' then one.reason ~ '^(Llanta trizada|Llanta para cambiar|Rayo cortado)'
             when 'headset' then one.reason ~ '^(Para cambiar|Con juego)'
             when 'suspension' then one.reason ~ '^(Para cambiar|Con juego)' end)
      from unnest(string_to_array(p_reason, ' · ')) one(reason)), false)
$$;

comment on function public.job_reason_is_safety_internal(text, text) is
  'Si dejarlo para después es andar con algo peligroso. Mira cada motivo de la línea («adelante · atrás») y basta uno.';

commit;
