-- «Sin saldo en Google: 1 imagen de bici espera» seguía a la vista con saldo (2026-12-23): contaba un ingreso que
-- nadie guardó, y esos ya no se hacen (`dispatch_bike_portraits`). El aviso cuenta sólo lo que de verdad espera.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  notices text := pg_get_functiondef('public.claude_model_notices_v1()'::regprocedure);
  here constant text := $a$ and waiting.portrait_status = 'waiting_credit' and waiting.portrait_at is not null$a$;
begin
  if strpos(notices, 'waiting.bike_id is not null') > 0 then return; end if;
  if cardinality(string_to_array(notices, here)) <> 2 then
    raise exception 'Revisar la definición actual de claude_model_notices_v1';
  end if;
  execute replace(notices, here, here || $b$
         -- Igual que quien las hace: un ingreso sin guardar se deja a la hora, y uno de hace un mes también.
         and (waiting.bike_id is not null or waiting.created_at > v_now - interval '1 hour')
         and waiting.created_at > v_now - interval '30 days'$b$);
end
$patch$;

commit;
