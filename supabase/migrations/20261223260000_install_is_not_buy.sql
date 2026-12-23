-- «Instalar pedales» no dice que haya que venderlos (2026-12-23, R-183).
--
-- En un año, 13 de 30 pedidos con «instalar», «reinstalar» o «traída por el cliente» se cobraron sin el
-- repuesto: lo traía el cliente. Decirle ≈ $12.000 por algo que cuesta $3.000 es peor que no decir nada.
-- Se elige igual, y ahí aparece el precio. Lo que va con esa pieza (el enrayado de una maza) sigue con el suyo.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  source text := pg_get_functiondef('public.asked_offer_internal(uuid,text,text,text,text,uuid,text,numeric,uuid)'::regprocedure);
  anchor constant text := $a$    case when p_kind = 'change' and p_key not in ($a$;
begin
  if strpos(source, 'instal|') > 0 then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then raise exception 'Revisar la definición actual de asked_offer_internal'; end if;
  execute replace(source, anchor, $b$    -- Lo que hay que instalar puede traerlo el cliente.
    case when p_kind = 'change' and coalesce(p_said, '') !~ '\m((re)?instal|traid)' and p_key not in ($b$);
end
$patch$;
commit;
