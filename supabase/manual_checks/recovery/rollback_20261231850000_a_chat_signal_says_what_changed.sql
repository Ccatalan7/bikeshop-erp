-- Vuelta atrás de 20261231850000. La app vuelve a las tres preguntas sola: si `inbox_changes_v1` no está, las hace.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;

select pg_temp.patch_function('public.broadcast_messaging_change()', jsonb_build_array(
  jsonb_build_array($b$declare
  -- Lo que se mueve en un chat con cada mensaje y con cada lectura.
  c_quiet constant text[] := array['last_message_at', 'updated_at',
                                   'staff_last_read_at', 'staff_last_read_message_sequence'];
  v_before jsonb;
  v_record jsonb;
$b$, $a$declare
  v_record jsonb;
$a$),
  jsonb_build_array($b$      'external_status', v_record ->> 'external_status',
      'message_sequence', v_record -> 'message_sequence'
$b$, $a$      'external_status', v_record ->> 'external_status'
$a$),
  jsonb_build_array($b$    if tg_op = 'UPDATE' then
      v_before := to_jsonb(old);
      if v_record - c_quiet = v_before - c_quiet then
        -- La hora del último mensaje: de eso ya avisó el mensaje.
        if v_record -> 'staff_last_read_at' = v_before -> 'staff_last_read_at'
           and v_record -> 'staff_last_read_message_sequence' = v_before -> 'staff_last_read_message_sequence' then
          return new;
        end if;
        v_payload := v_payload || jsonb_build_object(
          'read_through', v_record -> 'staff_last_read_message_sequence'
        );
      end if;
    end if;
$b$, '')));

drop function public.inbox_changes_v1(uuid[], text);
commit;
