-- Que Claude lea un chat no es haberle contestado al cliente.
--
-- El 2026-12-30 el taller le escribió a un cliente por su bici y él respondió «Hola, cuéntame». Salió en «Hoy» a las 15:00 y se fue a las 15:22
-- como hecha; nadie le contestó hasta las 16:27. `agent_today_chats_internal` daba por resuelto todo mensaje que Claude ya hubiera leído sin
-- proponer nada, y esa lectura sólo busca acuerdos que falte anotar.
--
-- Ahora una pregunta sigue en la lista hasta que alguien contesta, cierra el chat o entrega la bici. Lo demás («ok», «voy», una foto suelta) se
-- sigue cerrando con la lectura. Y «cuéntame» o «dime» cuentan como pregunta: esperan que el taller hable.
--
-- No escribe datos ni manda mensajes. Lo que la respuesta de fuera de horario dio por contestado sigue contestado.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Qué pesa». Prueba: supabase/tests/reading_a_chat_does_not_answer_it.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231460000_reading_a_chat_does_not_answer_it.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.agent_today_asks_internal(text)', jsonb_build_array(
  jsonb_build_array($a$|| 'me interesa(ria)?|sigue disponible|estoy (afuera|aca|llegando|casi llegando))\M') then 1$a$, $b$|| 'me interesa(ria)?|sigue disponible|estoy (afuera|aca|llegando|casi llegando)|'
                -- «Hola, cuéntame»: le devuelve la palabra al taller (20261231460000).
                || 'cuentame|cuenteme|dime|digame|diganme)\M') then 1$b$)));

select pg_temp.patch_function('public.agent_today_chats_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$                                    where review.tenant_id = p_tenant_id and review.conversation_id = conv.id
                                      and review.state = 'done' and review.to_sequence >= asked.message_sequence))),$a$, $b$                                    where review.tenant_id = p_tenant_id and review.conversation_id = conv.id
                                      and review.state = 'done' and review.to_sequence >= asked.message_sequence)
                           -- Esa lectura mira qué falta anotar, no si alguien contestó: una pregunta
                           -- sigue esperando aunque después mande una foto. Lo que no es pregunta, un
                           -- «voy para allá» que la deja atrás y una bici ya entregada sí se cierran.
                           and not (public.agent_today_asks_internal(asked.content) >= 0.6
                                    and exists (select 1 from public.messages question
                                                 where question.tenant_id = p_tenant_id and question.conversation_id = conv.id
                                                   and question.message_direction = 'inbound' and coalesce(question.type, 'text') <> 'system'
                                                   and question.message_sequence > coalesce(person.message_sequence, 0)
                                                   and question.message_sequence <= asked.message_sequence
                                                   and question.created_at > p_now - interval '6 days'
                                                   and not public.chat_after_hours_is_tap_internal(question.metadata)
                                                   and public.agent_today_asks_internal(public.message_said_internal(question.content, question.metadata)) = 1)
                                    and not exists (select 1 from public.mechanic_jobs job
                                                     where job.tenant_id = p_tenant_id and job.customer_id = coalesce(wa.customer_id, web.customer_id)
                                                       and job.delivered_at > asked.created_at)))),$b$)));

commit;
