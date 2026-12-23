-- Una queja pide mirar la bici.
--
-- «Frena poco y suena al pedalear» se tomaba como un pedido directo: sólo
-- «revisar», «diagnóstico» y «chequeo» abrían el Diagnóstico rápido, y con
-- cualquier otro texto no quedaba nada por mirar. En «Recibir» se escribe lo que
-- dijo el cliente, y casi nunca dice la causa.
--
-- Ahora una queja sin un trabajo pedido (nadie dijo «cambiar», «regular»…) abre
-- lo mismo que una bici sin pedido: transmisión, frenos y ruedas. Con el trabajo
-- pedido sigue directo: «cambiar pedal suelto» no necesita diagnóstico.
begin;
set local lock_timeout = '5s';

create function public.request_is_a_complaint_internal(p_request text) returns boolean
language sql immutable set search_path = pg_catalog, public as $$
  -- Por pedido: «suena la cadena + cambio de cámara» trae una queja.
  select coalesce(bool_or(
      piece ~ ('\m(suenan?|sonando|sonido|ruidos?|cruj\w*|chirr\w*|chillan?|rechina\w*|saltan?|saltando|saltos?|salte'
        || '|se (salen?|sali\w*|caen?|cayo|corren?|corrio|suelta|sueltan|trab\w*|pega|mueven?|desinflan?|va|van)'
        || '|trabad[oa]s?|rozan?|rozando|vibra\w*|fallan?|fallando|fallas?|problemas?|mal[oa]s?|mal|raro|rara'
        || '|frenan? (poco|nada|apenas|lento)|no (frenan?|pasan?|entran?|cambian?|funcionan?|giran?|agarran?|enganchan?|suben?|bajan?|toman?|anda|andan)'
        || '|pierden? (aire|liquido|aceite|presion)|botan? (aire|liquido|aceite)|cuesta|largos?|duros?|duras?|pesad[oa]s?|suelt[oa]s?|chuec[oa]s?|doblad[oa]s?|desregulad[oa]s?|(tienen?|con) juego)\M')
      and piece !~ '\m(cambi(o|ar|arle|en|e) (de|la|las|el|los|un|una|ambas|ambos|par)|camb(iar|iarle)|instal\w*|re?instal\w*|mantenc\w*|manten\w*|regul(ar|acion|arle|en)|repar\w*|arregl\w*|centrar|centrado|centrad[oa]|enray\w*|enrall\w*|ajust\w*|reajust\w*|sangr\w*|purg\w*|parch\w*|lubric\w*|limpi\w*|lavad\w*|armad\w*|armar|soluc\w*|poner|colocar|cotiz\w*|presupuest\w*|garantia)\M'
    ), false)
    from string_to_table(regexp_replace(regexp_replace(
           translate(lower(coalesce(p_request, '')), 'áéíóúü', 'aeiouu'), '[+.;,\n\r]+', '+', 'g'), '\s+', ' ', 'g'), '+') piece
$$;
revoke all on function public.request_is_a_complaint_internal(text) from public, anon, authenticated, service_role;

do $patch$
declare
  src text := pg_get_functiondef('public.quick_review_progress_internal(text,jsonb)'::regprocedure);
  old constant text := $old$    if v_request !~ v_check then
      return '{"kind":"direct","total":0,"missing":0,"parts":[]}'::jsonb;
    end if;
    v_request := regexp_replace(v_request, '(,| y | mas ) *(?=' || v_check || ')', '+', 'g');
    select array_agg(distinct a.part) into v_parts
      from string_to_table(v_request, '+') piece(request)
      cross join lateral public.job_request_asks_internal(piece.request) a
     where piece.request ~ v_check and a.kind in ('review', 'full');
    v_kind := case when v_parts is null or 'all' = any(v_parts) then 'full' else 'specific' end;$old$;
  new constant text := $new$    if v_request ~ v_check then
      v_request := regexp_replace(v_request, '(,| y | mas ) *(?=' || v_check || ')', '+', 'g');
      select array_agg(distinct a.part) into v_parts
        from string_to_table(v_request, '+') piece(request)
        cross join lateral public.job_request_asks_internal(piece.request) a
       where piece.request ~ v_check and a.kind in ('review', 'full');
      v_kind := case when v_parts is null or 'all' = any(v_parts) then 'full' else 'specific' end;
    elsif public.request_is_a_complaint_internal(p_request) then
      -- Una queja no dice la causa: se mira lo mismo que sin pedido.
      v_kind := 'routine';
    else
      return '{"kind":"direct","total":0,"missing":0,"parts":[]}'::jsonb;
    end if;$new$;
begin
  if (length(src) - length(replace(src, old, ''))) / length(old) <> 1 then
    raise exception 'Revisar quick_review_progress_internal antes de leer las quejas';
  end if;
  execute replace(src, old, new);
end
$patch$;

commit;
