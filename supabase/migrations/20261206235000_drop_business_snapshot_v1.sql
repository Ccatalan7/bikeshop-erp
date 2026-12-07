-- El resumen del negocio viejo, el que contaba trabajos con otra regla que la
-- tabla «Trabajos activos» (17 «abiertos» y 12 «esperando aprobación» con 14
-- en la tabla, 2026-12-06), se borra: el asistente ya llama a
-- assistant_get_business_snapshot_v2 (20261206234000). Dejarla viva era dejar
-- a mano la cuenta equivocada para el próximo que la encontrara.

begin;

drop function public.assistant_get_business_snapshot_v1(text);

commit;
