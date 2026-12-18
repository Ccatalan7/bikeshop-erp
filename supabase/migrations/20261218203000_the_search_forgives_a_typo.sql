-- El buscador perdona una letra mal puesta (2026-12-18).
--
-- Por qué: un nombre con dos letras al revés no encontraba nada. Hasta la
-- 1.0.134 los registros vivían en el cliente y su pasada tolerante
-- (`_fuzzyWordQuality` en `lib/shared/utils/bike_finder_search.dart`) sí lo
-- encontraba. Al pasar los registros al servidor (20261218130000) el calce
-- quedó en `like '%palabra%'`: letras exactas, sin parecido. Lo reportó el
-- dueño el mismo día, con un nombre que busca seguido.
--
-- Qué hace: si lo escrito no encuentra nada, cada palabra que el taller no
-- tiene tal cual se cambia por la más parecida que sí tiene, con la regla del
-- cliente: una letra de más, de menos o cambiada, o dos vecinas al revés;
-- dos errores desde las ocho letras. La última palabra también se compara con
-- el comienzo de las del taller, porque puede estar a medio escribir. Luego
-- se busca de nuevo. La respuesta dice qué se buscó (`corrected`) para que la
-- pantalla lo muestre; si la corrección tampoco encuentra nada, la respuesta
-- es la original.
--
-- Las palabras propias del buscador —clases («gastos», «proveedores»),
-- meses y estados («pendiente»)— no se cambian por un dato: «gastos» sola
-- sigue siendo texto. Mal escritas sí se corrigen hacia ellas
-- («provedores», «diciembe»), y la consulta vuelve a entenderse entera.
--
-- Las palabras salen sólo de lo que esa persona ve en el buscador: clientes,
-- proveedores, productos, bicicletas, categorías, marcas y lo pedido en los
-- trabajos, para cualquiera del taller; gastos y cartola, con finanzas; el
-- equipo, con RR.HH. o remuneraciones. Una palabra con números (un código, un
-- SKU) o de menos de cuatro letras no se corrige.
--
-- La búsqueda de siempre pasa a llamarse `global_search_records_v1`, sin
-- cambios, y `global_search_v1` la envuelve con la misma firma: la app ya
-- publicada la sigue llamando igual y recibe la corrección sin actualizarse
-- (lee `kinds` y no mira las claves que no conoce).

-- 1. Cuántas ediciones separan dos palabras, con dos letras vecinas al revés
-- como una sola (Damerau-Levenshtein restringida, la misma del cliente). Pasado
-- `p_max` devuelve `p_max + 1` sin terminar la tabla.
create or replace function public.global_search_typo_distance_v1(
  p_left text,
  p_right text,
  p_max integer
)
returns integer
language plpgsql
immutable
parallel safe
set search_path = pg_catalog, pg_temp
as $$
declare
  v_n integer := length(coalesce(p_left, ''));
  v_m integer := length(coalesce(p_right, ''));
  v_before integer[];
  v_prev integer[];
  v_cur integer[];
  v_i integer;
  v_j integer;
  v_cost integer;
  v_value integer;
  v_row_min integer;
begin
  if p_left = p_right then
    return 0;
  end if;
  if abs(v_n - v_m) > p_max then
    return p_max + 1;
  end if;

  v_prev := array(select generate_series(0, v_m));
  v_before := v_prev;
  for v_i in 1..v_n loop
    v_cur := array_fill(0, array[v_m + 1]);
    v_cur[1] := v_i;
    v_row_min := v_i;
    for v_j in 1..v_m loop
      v_cost := case when substr(p_left, v_i, 1) = substr(p_right, v_j, 1) then 0 else 1 end;
      v_value := least(v_prev[v_j + 1] + 1, v_cur[v_j] + 1, v_prev[v_j] + v_cost);
      if v_i > 1 and v_j > 1
         and substr(p_left, v_i, 1) = substr(p_right, v_j - 1, 1)
         and substr(p_left, v_i - 1, 1) = substr(p_right, v_j, 1) then
        v_value := least(v_value, v_before[v_j - 1] + 1);
      end if;
      v_cur[v_j + 1] := v_value;
      v_row_min := least(v_row_min, v_value);
    end loop;
    if v_row_min > p_max then
      return p_max + 1;
    end if;
    v_before := v_prev;
    v_prev := v_cur;
  end loop;
  return least(v_prev[v_m + 1], p_max + 1);
end;
$$;

-- 2. Las palabras que el buscador entiende por sí mismo, las de
-- `global_search_parse_v1`: clases, meses y estados de cuatro letras o más.
-- La prueba `supabase/tests/the_search_forgives_a_typo.sql` comprueba que el
-- parser las sigue entendiendo, para que no se separen.
create or replace function public.global_search_grammar_words_v1()
returns text[]
language sql
immutable
parallel safe
as $$
  select array[
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
    'septiembre', 'octubre', 'noviembre', 'diciembre',
    'gasto', 'gastos', 'pago', 'pagos', 'pague', 'pagado', 'pagados', 'pagada',
    'pagadas', 'cobro', 'cobros', 'compra', 'compras', 'venta', 'ventas',
    'boleta', 'boletas', 'factura', 'facturas', 'cliente', 'clientes',
    'proveedor', 'proveedores', 'proveedora', 'proveedoras', 'trabajo',
    'trabajos', 'pega', 'pegas', 'bici', 'bicis', 'bicicleta', 'bicicletas',
    'producto', 'productos', 'stock', 'marca', 'marcas', 'categoria',
    'categorias', 'banco', 'cartola', 'cartolas', 'transferencia',
    'transferencias', 'traspaso', 'traspasos', 'deposito', 'depositos',
    'movimiento', 'movimientos', 'chat', 'chats', 'conversacion',
    'conversaciones', 'whatsapp', 'mensaje', 'mensajes', 'archivo', 'archivos',
    'adjunto', 'adjuntos', 'trabajador', 'trabajadores', 'empleado',
    'empleados',
    'debo', 'debemos', 'adeudo', 'deben', 'debe', 'fiado', 'fiados', 'fiada',
    'fiadas', 'pendiente', 'pendientes', 'impaga', 'impagas', 'impago',
    'impagos', 'deuda', 'deudas', 'saldo', 'saldos', 'agotado', 'agotados',
    'agotada', 'agotadas', 'pagar', 'cobrar'
  ]::text[]
$$;

-- 3. Las palabras del taller que esta persona ve en el buscador, con cuántas
-- filas las usan. Se leen enteras cada vez: son unas 5.000 filas en total
-- (2026-12-18) y esto sólo corre cuando lo escrito no encontró nada.
create or replace function public.global_search_words_v1(
  p_tenant_id uuid,
  p_finance boolean,
  p_people boolean
)
returns table (word text, uses bigint)
language sql
stable
parallel safe
set search_path = pg_catalog, public, pg_temp
as $$
  select w.word, count(*) as uses
    from (
      select c.name as body
        from public.customers c
       where c.tenant_id = p_tenant_id
      union all
      select concat_ws(' ', s.name, s.trade_name, s.legal_name, array_to_string(s.aliases, ' '))
        from public.suppliers s
       where s.tenant_id = p_tenant_id
      union all
      select concat_ws(' ', p.name, p.brand, p.model, p.category_name)
        from public.products p
       where p.tenant_id = p_tenant_id
         and p.merged_into_product_id is null
      union all
      select concat_ws(' ', b.brand, b.model, b.color)
        from public.bikes b
       where b.tenant_id = p_tenant_id
      union all
      select concat_ws(' ', pc.name, pc.full_path)
        from public.product_categories pc
       where pc.tenant_id = p_tenant_id
         and pc.is_active is not false
      union all
      select pb.name
        from public.product_brands pb
       where pb.tenant_id = p_tenant_id or pb.tenant_id is null
      union all
      select j.client_request
        from public.mechanic_jobs j
       where j.tenant_id = p_tenant_id
         and j.deleted_at is null
      union all
      select concat_ws(' ', e.supplier_name, e.notes)
        from public.expenses e
       where p_finance
         and e.tenant_id = p_tenant_id
         and coalesce(e.posting_status, '') <> 'void'
      union all
      select ec.name
        from public.expense_categories ec
       where p_finance
         and ec.tenant_id = p_tenant_id
      union all
      select concat_ws(' ', r.description, r.counterparty_observed)
        from public.bank_statement_rows r
       where p_finance
         and r.tenant_id = p_tenant_id
      union all
      select concat_ws(' ', em.first_name, em.last_name, em.job_title)
        from public.employees em
       where p_people
         and em.tenant_id = p_tenant_id
    ) as source,
    lateral pg_catalog.regexp_split_to_table(
      public.global_search_fold(source.body), '[^a-z0-9]+') as w(word)
   where w.word ~ '^[a-z]{4,40}$'
   group by w.word
$$;

-- 4. Lo escrito con cada palabra mal puesta cambiada por la del taller más
-- parecida, o `null` si no hay qué corregir. Se corrige sobre el texto
-- plegado, palabra entera por palabra entera: «por pagar», un mes o un monto
-- quedan donde estaban.
create or replace function public.global_search_correct_v1(
  p_tenant_id uuid,
  p_parsed jsonb,
  p_finance boolean,
  p_people boolean
)
returns text
language plpgsql
stable
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tokens jsonb := coalesce(p_parsed->'tokens', '[]'::jsonb);
  v_corrected text := coalesce(p_parsed->>'folded', '');
  v_changed boolean := false;
  v_fix record;
begin
  if v_corrected = '' or not exists (
    select 1
      from pg_catalog.jsonb_array_elements(v_tokens) as token(value)
     where not (token.value ? 'kind' or token.value ? 'month' or token.value ? 'year'
                or token.value ? 'amount')
       and (token.value->>'t') ~ '^[a-z]{4,40}$'
  ) then
    return null;
  end if;

  for v_fix in
    with typed as (
      select token.position,
             token.value->>'t' as typed,
             case when length(token.value->>'t') >= 8 then 2 else 1 end as allowed,
             token.position = jsonb_array_length(v_tokens) as last
        from pg_catalog.jsonb_array_elements(v_tokens) with ordinality as token(value, position)
       where not (token.value ? 'kind' or token.value ? 'month' or token.value ? 'year'
                  or token.value ? 'amount')
         and (token.value->>'t') ~ '^[a-z]{4,40}$'
         and not (token.value->>'t') = any(public.global_search_grammar_words_v1())
    ), words as materialized (
      select w.word, w.uses
        from public.global_search_words_v1(p_tenant_id, p_finance, p_people) as w
      union all
      -- Una palabra del buscador mal escrita se corrige hacia ella, antes que
      -- hacia un dato que se le parezca igual.
      select g.word, 1000000::bigint
        from pg_catalog.unnest(public.global_search_grammar_words_v1()) as g(word)
    ), unknown as (
      -- Una palabra que el taller ya tiene, entera o dentro de otra, no está
      -- mal escrita: si no se encontró nada es por otra palabra.
      select t.*
        from typed t
       where not exists (select 1 from words w where strpos(w.word, t.typed) > 0)
    ), candidates as (
      select u.position, u.typed, w.word, w.uses, false as partial, u.allowed,
             public.global_search_typo_distance_v1(u.typed, w.word, u.allowed) as distance
        from unknown u
        join words w
          on abs(length(w.word) - length(u.typed)) <= u.allowed
         and public.levenshtein_less_equal(u.typed, w.word, 2 * u.allowed) <= 2 * u.allowed
      union all
      -- Lo último escrito puede estar a medias: se compara con el comienzo.
      select u.position, u.typed, w.word, w.uses, true as partial, 1 as allowed,
             public.global_search_typo_distance_v1(
               u.typed, left(w.word, length(u.typed)), 1) as distance
        from unknown u
        join words w
          on u.last
         and length(u.typed) >= 5
         and length(w.word) > length(u.typed)
         and public.levenshtein_less_equal(u.typed, left(w.word, length(u.typed)), 2) <= 2
    ), ranked as (
      select c.typed, c.word,
             row_number() over (
               partition by c.position
               order by c.distance, c.partial, c.uses desc, length(c.word), c.word
             ) as rn
        from candidates c
       where c.distance <= c.allowed
    )
    select r.typed, r.word from ranked r where r.rn = 1
  loop
    v_corrected := regexp_replace(v_corrected, '\m' || v_fix.typed || '\M', v_fix.word, 'g');
    v_changed := true;
  end loop;

  return case when v_changed then v_corrected else null end;
end;
$$;

-- 5. La búsqueda de siempre, con otro nombre y sin cambios. Sólo la llama
-- `global_search_v1`. Se renombra una vez: correr la migración de nuevo no
-- renombra la envoltura.
do $$
begin
  if to_regprocedure('public.global_search_records_v1(uuid,text,integer,text[])') is null then
    alter function public.global_search_v1(uuid, text, integer, text[])
      rename to global_search_records_v1;
  end if;
end;
$$;

-- 6. La misma firma de antes: busca, y si no encuentra nada, corrige y busca
-- otra vez. La membresía y los permisos los revisa la búsqueda, antes que
-- nada.
create or replace function public.global_search_v1(
  p_tenant_id uuid,
  p_query text,
  p_limit integer default 8,
  p_kinds text[] default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_answer jsonb;
  v_corrected text;
  v_retry jsonb;
begin
  v_answer := public.global_search_records_v1(p_tenant_id, p_query, p_limit, p_kinds);
  if coalesce(v_answer->'kinds', '{}'::jsonb) <> '{}'::jsonb then
    return v_answer;
  end if;

  v_corrected := public.global_search_correct_v1(
    p_tenant_id,
    v_answer->'query',
    coalesce((v_answer->>'finance')::boolean, false),
    public.can_manage_tenant_hr(p_tenant_id) or public.can_manage_tenant_payroll(p_tenant_id)
  );
  if v_corrected is null then
    return v_answer;
  end if;

  v_retry := public.global_search_records_v1(p_tenant_id, v_corrected, p_limit, p_kinds);
  if coalesce(v_retry->'kinds', '{}'::jsonb) = '{}'::jsonb then
    return v_answer;
  end if;
  return v_retry || jsonb_build_object('corrected', v_corrected);
end;
$$;

revoke all on function public.global_search_v1(uuid, text, integer, text[]) from public, anon;
grant execute on function public.global_search_v1(uuid, text, integer, text[]) to authenticated, service_role;

-- Las piezas de adentro no se llaman sueltas: la de palabras no revisa
-- membresía ni permisos, los recibe.
revoke all on function public.global_search_records_v1(uuid, text, integer, text[]) from public, anon, authenticated;
grant execute on function public.global_search_records_v1(uuid, text, integer, text[]) to service_role;

revoke all on function public.global_search_words_v1(uuid, boolean, boolean) from public, anon, authenticated;
grant execute on function public.global_search_words_v1(uuid, boolean, boolean) to service_role;

revoke all on function public.global_search_correct_v1(uuid, jsonb, boolean, boolean) from public, anon, authenticated;
grant execute on function public.global_search_correct_v1(uuid, jsonb, boolean, boolean) to service_role;

revoke all on function public.global_search_typo_distance_v1(text, text, integer) from public, anon;
grant execute on function public.global_search_typo_distance_v1(text, text, integer) to authenticated, service_role;

revoke all on function public.global_search_grammar_words_v1() from public, anon;
grant execute on function public.global_search_grammar_words_v1() to authenticated, service_role;

comment on function public.global_search_v1(uuid, text, integer, text[]) is
  'Buscador rápido del ERP: los registros de una consulta, por taller y por permisos (gastos, pagos, banco y plata de proveedores sólo con can_manage_tenant_accounting). Si no encuentra nada, corrige una letra mal puesta con las palabras que esa persona ve y busca otra vez (`corrected`). Ver docs/architecture/canonical-ui-surfaces.md, «Buscador global».';

comment on function public.global_search_records_v1(uuid, text, integer, text[]) is
  'La búsqueda exacta del buscador rápido; la llama global_search_v1, que agrega la corrección de una letra mal puesta.';
