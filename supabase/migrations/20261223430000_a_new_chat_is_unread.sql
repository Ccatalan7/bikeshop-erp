-- Un chat interno recién creado dejaba a quien lo recibe con la lectura puesta en
-- la hora del reloj. Un mensaje escrito en la misma operación lleva la hora en que
-- la operación partió, que es anterior: nacía leído, sin marca de «sin leer» en su
-- bandeja (2026-12-23, dos mensajes estuvieron así dos horas). Quien lo recibe
-- todavía no leyó nada, y eso se dice con la lectura vacía.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  fn constant regprocedure := 'public.create_staff_internal_conversation(uuid,uuid[],text,boolean,text)'::regprocedure;
  src text := pg_get_functiondef(fn);
  anchor constant text := $a$      'member',
      v_now
    from unnest(v_targets)$a$;
begin
  if (length(src) - length(replace(src, anchor, ''))) / length(anchor) <> 1 then
    raise exception 'Revisar %', fn;
  end if;
  execute replace(src, anchor, $n$      'member',
      null::timestamptz
    from unnest(v_targets)$n$);
end
$patch$;

commit;
