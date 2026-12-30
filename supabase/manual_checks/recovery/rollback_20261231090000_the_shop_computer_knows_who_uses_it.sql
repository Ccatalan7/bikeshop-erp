-- Saca el cambio de cuenta del computador del taller. Para apagarlo no hace falta esto: basta con que
-- `company_settings.shift_session_mode` no diga 'on', y cada equipo vuelve a funcionar como siempre.
--
-- Las cuentas, sus claves y las asistencias no se tocan. Se pierde quién entró en el computador, cuándo y cómo, y las
-- llaves de los teléfonos: al volver a ponerlo, cada uno activa el suyo otra vez. Quién hizo cada cosa vuelve a decidirse
-- por el reloj control, como antes de esta migración.
begin;
set local lock_timeout = '3s';

drop trigger if exists shop_computer_someone_left on public.attendances;

do $patch$
declare
  source text := pg_get_functiondef('public.shop_person_at_internal(uuid, uuid, timestamptz, boolean)'::regprocedure);
  from_here integer := position('  -- Entró en el computador del taller con su teléfono, su clave o un toque (20261231090000)' in source);
  to_here integer := position('  if p_phone or v_in or not v_clocks or v_count = 0 then' in source);
begin
  if from_here > 0 then
    if to_here <= from_here then
      raise exception 'Revisar shop_person_at_internal';
    end if;
    execute left(source, from_here - 1) || substr(source, to_here);
  end if;
end
$patch$;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  more text := $more$
    ('Entrar en el computador del taller es de ese equipo y de ese día: se rehace con el teléfono.',
       array['shop_computers', 'person_phone_keys', 'shop_sign_ins', 'shop_computer_people', 'shop_computer_events']),$more$;
begin
  if position(more in source) > 0 then
    execute replace(source, more, '');
  elsif position('shop_computer_events' in source) > 0 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
end
$policy$;

drop function if exists
  public.shop_computer_v1(uuid, text), public.shop_computer_add_v1(uuid, text, text),
  public.shop_sign_in_ask_v1(uuid, text, uuid, text, text), public.shop_sign_in_state_v1(uuid, text, uuid),
  public.shop_computer_email_v1(uuid, text, uuid),
  public.shop_computer_entered_v1(uuid, text, text, uuid), public.shop_computer_confirmed_v1(uuid, text, uuid, text),
  public.shop_clock_v1(uuid, text, uuid, text), public.shop_computer_close_v1(uuid, text), public.shop_computer_out_v1(uuid, text, uuid),
  public.shop_computer_someone_left(), public.shop_sign_in_v1(uuid), public.shop_sign_in_refuse_v1(uuid),
  public.shop_sign_in_proof_v1(uuid, uuid), public.shop_sign_in_answer_v1(uuid, uuid, integer, uuid, bigint, jsonb, boolean),
  public.shop_sign_in_claim_v1(uuid, text, uuid, text), public.shop_sign_in_push_v1(uuid), public.shop_sign_in_rang_v1(uuid, integer),
  public.shop_computers_v1(), public.person_phone_key_remove_v1(uuid), public.shop_computer_name_v1(uuid, text), public.shop_computer_remove_v1(uuid),
  public.shop_account_entered_internal(uuid, uuid, uuid, timestamptz), public.shop_sign_in_service_only_internal(),
  public.shop_account_notice_internal(uuid, uuid, text, text, text), public.shop_sign_in_ring_internal(uuid, uuid),
  public.shop_computer_json_internal(uuid), public.shop_crew_json_internal(uuid, timestamptz), public.shop_computer_end_person_internal(uuid, text),
  public.shop_day_ends_internal(uuid, timestamptz), public.shop_person_left_internal(uuid, uuid, timestamptz), public.shop_first_name_internal(uuid, uuid),
  public.shop_open_around_internal(uuid, timestamptz), public.shop_computer_keeps_internal(public.shop_computers, uuid),
  public.shop_account_works_internal(uuid, uuid), public.shop_computer_mine_internal(uuid, text), public.shift_session_on_internal(uuid);

drop table if exists public.shop_computer_events, public.shop_computer_people, public.shop_sign_ins, public.person_phone_keys, public.shop_computers;

notify pgrst, 'reload schema';
commit;
