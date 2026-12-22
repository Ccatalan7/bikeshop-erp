-- La imagen de catálogo de una bici la hace Google. El dueño (2026-12-22), con las dos
-- hechas de una sola pasada y la misma foto: «a million times better than gpt». Lo que
-- cambia de proveedor es la función `bike-portrait`; aquí, lo que la rodea:
--
-- · Además de la marca, el modelo y el color, le van las piezas leídas sin duda en la
--   foto. Sin ellas le escribió «XT» de Shimano a la biela de una bici con SRAM.
-- · El aviso de saldo nombra a quien hay que cargar.
--
-- Ver supabase/tests/bike_portraits.sql y bike-photo-intake-contract.md.
begin;
set local lock_timeout = '5s';

comment on column public.bike_photo_sets.portrait_usd is 'Lo que cobró Google por su imagen.';

do $google$
declare
  ticket text := pg_get_functiondef('public.redeem_bike_portrait_v1(uuid,text)'::regprocedure);
  notices text := pg_get_functiondef('public.claude_model_notices_v1()'::regprocedure);
  fields text := $a$f.key in ('brand', 'model', 'color')$a$;
  payer text := $a$select 'no_credit' as kind, 'openai' as model$a$;
  named text := $a$'Sin saldo en OpenAI: '$a$;
begin
  if cardinality(string_to_array(ticket, fields)) <> 2
     or cardinality(string_to_array(notices, payer)) <> 2
     or cardinality(string_to_array(notices, named)) <> 2 then
    raise exception 'Revisar el boleto de la imagen y su aviso de saldo';
  end if;
  execute replace(ticket, fields,
    $b$f.key in ('brand', 'model', 'color', 'fork', 'rear_derailleur', 'crankset', 'tires')$b$);
  execute replace(replace(notices, payer, $b$select 'no_credit' as kind, 'google' as model$b$),
    named, $b$'Sin saldo en Google: '$b$);
end
$google$;

commit;
