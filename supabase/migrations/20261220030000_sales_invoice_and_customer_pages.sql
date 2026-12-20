-- Las dos listas leen una página con sus cifras. No se modifica ningún documento.
-- Pruebas en sales_invoice_page.sql y customer_directory_page.sql.
-- Recuperación con rollback_20261220030000_sales_invoice_and_customer_pages.sql.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Se puede repetir la entrega. Otra versión necesita revisión.
do $guard$
declare changed text;
begin
  select string_agg(expected.signature,', ') into changed from (values
      ('public.invoice_list_status_v1(text)','a276d0908bcb894070167d5a5e4fd2a5',false,'i','pg_catalog'),
      ('public.sales_invoice_page_v1(jsonb)','47f339e01000ba10d4f801a8aa556305',false,'s','pg_catalog, public'),
      ('public.customer_directory_typo_v1(text,text)','c9ab5cfe9dd51474acb3a26256802bf7',false,'i','pg_catalog'),
      ('public.customer_directory_score_v1(text,text[],integer[],text[])','bfa93ac30b162378d028722fc92a9f93',false,'i','pg_catalog, public'),
      ('public.customer_directory_fixture_v1(text,text,text,text,text,text,text,text,integer,text)','37e49c52c8c7455ef73184dd27f8f685',true,'i','pg_catalog, public'),
      ('public.customer_directory_page_v1(jsonb)','c20bbc048392a3718af2fc5d8ae63035',false,'s','pg_catalog, public')
    ) expected(signature, checksum, definer, volatility, path)
    left join pg_proc p on p.oid=to_regprocedure(expected.signature)
   where p.oid is not null and (md5(p.prosrc) <> expected.checksum or p.prosecdef <> expected.definer
     or p.provolatile::text <> expected.volatility
     or p.proconfig is distinct from array['search_path='||expected.path]);
  if changed is not null then
    raise exception 'Revisar las funciones de listas que cambiaron: %', changed;
  end if;
  if exists (
    select from pg_trigger where tgrelid = 'public.bikes'::regclass
      and tgname in ('table_changes_broadcast_insert','table_changes_broadcast_update','table_changes_broadcast_delete')
      and (tgfoid <> 'public.broadcast_table_changes()'::regprocedure or tgnargs<>0 or tgisinternal)
  ) then
    raise exception 'Hay un aviso de bicicletas con otra configuración.';
  end if;
end
$guard$;

-- InvoiceStatusX.fromName en las dos listas, incluidos respaldos antiguos.
create or replace function public.invoice_list_status_v1(raw text)
returns text language plpgsql immutable parallel safe security invoker
set search_path = pg_catalog
as $state$
declare
  s text;
begin
  if raw in ('sent','confirmed','paid','overdue','draft','cancelled') then return raw; end if;
  s := lower(trim(raw));
  return case
    when s in ('sent','enviado') then 'sent'
    when s in ('confirmed','confirmado','confirmada') then 'confirmed'
    when s in ('paid','pagado','pagada') then 'paid'
    when s in ('overdue','vencido','vencida') then 'overdue'
    when s in ('cancelled','canceled','anulado','anulada','cancelado','cancelada') then 'cancelled'
    else 'draft' end;
end;
$state$;

-- Los selectores de vínculos también incluyen anuladas. Sus campos de
-- búsqueda siguen siendo los de cada superficie, sin extender los de la lista.
create or replace function public.sales_invoice_page_v1(p_query jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security invoker
set search_path = pg_catalog, public
as $invoices$
declare
  shop uuid := public.user_tenant_id();
  scope text := coalesce(p_query->>'scope','list');
  selected text := p_query->>'status';
  sorting text := coalesce(p_query->>'sort','date');
  asc_order boolean := coalesce((p_query->>'ascending')::boolean,false);
  requested int := greatest(1,(p_query->>'page')::int);
  page_size int := greatest(1,least(100,(p_query->>'page_size')::int));
  instant timestamptz := coalesce((p_query->>'now')::timestamptz,statement_timestamp());
  patterns text[];
  answer jsonb;
begin
  if shop is null or auth.uid() is null then
    raise insufficient_privilege using message='Se requiere un taller activo';
  end if;
  if scope not in ('list','task','link') or sorting not in
      ('date','invoice_number','customer','status','total','balance') then
    raise invalid_parameter_value using message='Vista u orden de facturas desconocido';
  end if;
  patterns := array(select jsonb_array_elements_text(p_query->'patterns'));

  -- Una instantánea. No se cargan las líneas ni las notas, tampoco al ordenar.
  -- «Por cobrar» suma documentos emitidos con saldo; qué cuenta como venta lo
  -- dice sales_invoice_is_sale_internal, y aquí no se decide.
  with base as materialized (
    select i.id,i.invoice_number,i.customer_name,i.customer_rut,i.date,i.due_date,i.source,
           public.invoice_list_status_v1(i.status) as status,i.total,i.balance,
           case when scope='task' then i.updated_at end as edited,
           case when scope='link' then i.reference end as reference,
           case when scope='link' then i.job_number end as job_number
    from public.sales_invoices i where i.tenant_id=shop
  ), filtered as materialized (
    select b.*, (b.balance>0 and b.status in ('sent','confirmed','overdue','paid')) as collectible
    from base b
    where (scope<>'list' or case when selected is null then b.status<>'cancelled' else b.status=selected end)
      and (cardinality(patterns)=0 or public.search_text_fold(case scope
        when 'task' then concat_ws(E'\n',invoice_number,customer_name,status,to_json(date)#>>'{}')
        when 'link' then concat_ws(E'\n',invoice_number,coalesce(nullif(trim(customer_name),''),'Cliente sin nombre'),
          case status when 'sent' then 'Enviada' when 'confirmed' then 'Confirmada'
            when 'paid' then 'Pagada' when 'overdue' then 'Vencida' when 'cancelled' then 'Anulada'
            else 'Borrador' end,reference,job_number,id,
          translate(to_char(total,'FM999,999,999,999,999,999,990'),',','.'))
        else concat_ws(E'\n',invoice_number,customer_name,customer_rut) end) ~ all(patterns))
  ), stats as (
    select count(*) as n, least(requested,greatest(1,(count(*)+page_size-1)/page_size)) as page,
      coalesce(sum(balance) filter(where collectible),0) as receivable,
      coalesce(sum(balance) filter(where collectible and due_date<instant),0) as overdue,
      count(*) filter(where collectible and due_date<instant) as overdue_count,
      coalesce(sum(balance) filter(where collectible and due_date>instant
        and due_date<instant+interval '720 hours'),0) as due_in_30_days
    from filtered
  ), ranked as (
    select f.*,row_number() over (order by
      edited desc,
      case when sorting='date' and asc_order then date end,
      case when sorting='date' and not asc_order then date end desc,
      case when asc_order then case sorting when 'total' then total when 'balance' then balance end end,
      case when not asc_order then case sorting when 'total' then total when 'balance' then balance end end desc,
      case when asc_order then case sorting when 'invoice_number' then invoice_number
        when 'customer' then coalesce(customer_name,'') when 'status' then status end end collate "C",
      case when not asc_order then case sorting when 'invoice_number' then invoice_number
        when 'customer' then coalesce(customer_name,'') when 'status' then status end end collate "C" desc,
      id) as pos
    from filtered f
  )
  select jsonb_build_object('tenant_id',shop,'page',s.page,'total',s.n,
    'receivable',s.receivable,'overdue',s.overdue,'overdue_count',s.overdue_count,
    'due_in_30_days',s.due_in_30_days,'rows',coalesce((
      select jsonb_agg(jsonb_build_object(
          'tenant_id',shop,'id',r.id,'invoice_number',r.invoice_number,
          'customer_name',r.customer_name,'date',r.date,'status',r.status)
        || case scope when 'task' then '{}'::jsonb
          when 'link' then jsonb_build_object('job_number',r.job_number,'reference',r.reference,
              'total',r.total,'balance',r.balance)
          else jsonb_build_object('customer_rut',r.customer_rut,'source',r.source,
              'due_date',r.due_date,'total',r.total,'balance',r.balance) end order by pos)
      from ranked r where r.pos>(s.page-1)*page_size and r.pos<=s.page*page_size
    ),'[]'::jsonb))
    into answer from stats s;
  return answer;
end;
$invoices$;

-- Los clientes usan el buscador relacional de las bicicletas. Un término por
-- campo, pesos, compactación de códigos y tolerancia de uno o dos errores
-- como en bike_finder_search.dart. Un número nunca se corrige por similitud.
create or replace function public.customer_directory_typo_v1(a text,b text)
returns int language plpgsql immutable strict parallel safe security invoker
set search_path = pg_catalog
as $typo$
declare
  m int := length(a);
  n int := length(b);
  bound int := case when m>=8 then 2 else 1 end;
  prev2 integer[];
  prev integer[];
  curr integer[];
  low int;
  high int;
  best int;
  x text;
begin
  if m<4 or n<4 or abs(m-n)>bound or a !~ '[a-z]' or b !~ '[a-z]' then return 0; end if;
  -- Mismos caracteres iniciales. En la mayoría de las palabras basta
  -- mirar la primera diferencia y comparar el resto de una sola vez.
  if bound=1 then
    for i in 1..least(m,n) loop
      if substr(a,i,1)=substr(b,i,1) then continue; end if;
      if (case
        when m<n then substr(a,i)=substr(b,i+1)
        when m>n then substr(a,i+1)=substr(b,i)
        else substr(a,i+1)=substr(b,i+1)
          or (substr(a,i,2)=reverse(substr(b,i,2)) and substr(a,i+2)=substr(b,i+2))
      end) then return 58; end if;
      return 0;
    end loop;
    return case when a=b then 96 else 58 end;
  end if;
  -- Damerau-Levenshtein acotado. Sólo interesan las cinco diagonales
  -- centrales y las dos filas anteriores, incluso con textos muy largos.
  prev := array[3,3,0,1,2];
  for i in 1..m loop
    low := greatest(1,i-bound);
    high := least(n,i+bound);
    curr := array[3,3,3,3,3];
    if i<=bound then curr[3-i] := i; end if;
    best := 3;
    x := substr(a,i,1);
    for j in low..high loop
      curr[3+j-i] := least(
        coalesce(prev[4+j-i],3)+1, coalesce(curr[2+j-i],3)+1,
        prev[3+j-i]+case when x=substr(b,j,1) then 0 else 1 end);
      if i>1 and j>1 and x=substr(b,j-1,1) and substr(a,i-1,1)=substr(b,j,1) then
        curr[3+j-i] := least(curr[3+j-i],prev2[3+j-i]+1);
      end if;
      best := least(best,curr[3+j-i]);
    end loop;
    if best>bound then return 0; end if;
    prev2 := prev;
    prev := curr;
  end loop;
  return case prev[3+n-m] when 0 then 96 when 1 then 58 when 2 then 42 else 0 end;
end;
$typo$;

create or replace function public.customer_directory_score_v1(
  phrase text, fields text[], weights integer[], terms text[]
) returns int language plpgsql immutable strict parallel safe security invoker
set search_path = pg_catalog, public
as $score$
declare
  field text;
  compact text;
  part text;
  term text;
  quality int;
  bonus int := 0;
  weight int;
  best int[] := array_fill(0,array[cardinality(terms)]);
  score int := 0;
  single_term text := case when cardinality(terms)=1 then terms[1] end;
  tolerance int := case when length(single_term)>=8 then 2
    when length(single_term)>=4 then 1 else 0 end;
begin
  if cardinality(terms)=0 then return 0; end if;
  for i in 1..cardinality(fields) loop
    if nullif(fields[i],'') is null then continue; end if;
    weight := least(200,greatest(1,weights[i]));
    if single_term is not null and bonus>0 and best[1]>=weight then continue; end if;
    field := btrim(public.search_text_fold(fields[i]), E' \t\r\n');
    -- translate deja sólo los caracteres ausentes. Cada ausencia exige al
    -- menos una edición. Una transposición conserva ambos caracteres.
    if field='' or (single_term is not null and
        length(translate(single_term,field,''))>tolerance) then continue; end if;
    if bonus=0 then
      bonus := weight * case when field=phrase then 70 when starts_with(field,phrase) then 45
          when length(phrase)>=3 and strpos(field,phrase)>0 then 24 else 0 end / 100;
    end if;
    compact := regexp_replace(field,'[^a-z0-9]+','','g');
    for k in 1..cardinality(terms) loop
      if best[k]>=weight then continue; end if;
      term := terms[k];
      if field=term or compact=term then quality := 100;
      elsif starts_with(field,term) or starts_with(compact,term) then quality := 88;
      else
        quality := case when length(term)>=3 and strpos(compact,term)>0 then 68 else 0 end;
        foreach part in array regexp_split_to_array(field,'[^a-z0-9]+') loop
          if part=term then quality := 96; exit;
          elsif length(term)>=2 and starts_with(part,term) then quality := greatest(quality,84);
          elsif quality<58 and length(term)>=4 and length(part)>=4 and term ~ '[a-z]'
             and abs(length(term)-length(part))<=2 then
            quality := greatest(quality,public.customer_directory_typo_v1(term,part));
          end if;
        end loop;
      end if;
      best[k] := greatest(best[k],quality*weight/100);
    end loop;
  end loop;
  foreach quality in array best loop
    if quality=0 then return 0; end if;
    score := score+quality;
  end loop;
  return score+bonus+case when cardinality(terms)>1 then cardinality(terms)*12 else 0 end;
end;
$score$;

-- El ayudante R-47 es privado. Este puente puro sólo clasifica los textos
-- recibidos. Todas las tablas se leen en la función invocadora con su RLS.
create or replace function public.customer_directory_fixture_v1(
  text,text,text,text,text,text,text,text,integer,text
) returns boolean language sql immutable parallel safe security definer
set search_path = pg_catalog, public
as $fixture$
  select public.mechanic_job_is_test_fixture_internal($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
$fixture$;

create or replace function public.customer_directory_page_v1(p_query jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security invoker
set search_path = pg_catalog, public
as $customers$
declare
  shop uuid := public.user_tenant_id();
  selected text := coalesce(p_query->>'view','active');
  requested integer := greatest(1,(p_query->>'page')::integer);
  page_size integer := greatest(1,least(100,coalesce((p_query->>'page_size')::int,50)));
  phrase text := public.search_text_fold(btrim(p_query->>'query'));
  terms text[];
  patterns text[];
  digits text;
  word_hint text;
  tolerance int;
  answer jsonb;
begin
  if shop is null or auth.uid() is null then
    raise insufficient_privilege using message='Se requiere un taller activo';
  end if;
  if selected not in ('active','workshop','owed','all') then
    raise invalid_parameter_value using message='Vista de clientes desconocida';
  end if;
  if phrase<>'' then
    patterns := array(select jsonb_array_elements_text(p_query->'patterns'));
    terms := array(select distinct word from regexp_split_to_table(phrase,'[^a-z0-9]+') t(word) where word<>'');
    select word into digits from unnest(terms) t(word)
      where word ~ '^[0-9]{3,}$' order by length(word) desc limit 1;
    if digits is null then
      select word into word_hint from unnest(terms) t(word)
        where length(word)>=4 order by length(word) desc limit 1;
      tolerance := case when length(word_hint)>=8 then 2 else 1 end;
    end if;
  end if;

  with people as materialized (
    select id,name,phone,rut,email from public.customers where tenant_id=shop
  ), bikes as materialized (
    select id,customer_id,brand,model,year,serial_number,color,bike_type,is_active,created_at
    from public.bikes where tenant_id=shop
  ), owned as (
    select customer_id, (array_agg(id order by is_active desc,created_at desc,id))[1] as newest
    from bikes group by customer_id
  ), by_job as (
    -- Si hay filas por bici, la bici de cabecera no se agrega al conjunto.
    -- Una prueba aporta actividad, pero no visita, bici principal ni trabajo abierto.
    select j.id,j.customer_id,j.job_number,j.arrival_date,j.status,s.name,s.code,s.color,
      j.intake_kind='bike' and upper(j.status) not in ('ENTREGADO','CANCELADO')
        and upper(btrim(coalesce(s.code,''))) not in ('ENTREGADO','CANCELADO')
        and s.triggers_delivery is not true as in_shop,
      case when upper(j.status)<>'CANCELADO' and upper(btrim(coalesce(s.code,'')))<>'CANCELADO'
        then greatest(j.arrival_date,j.completed_at,j.delivered_at) end as visited,
      (array_agg(b.id order by jb.order_index,jb.id) filter(where b.customer_id=j.customer_id))[1] as bike_id,
      bool_and(public.customer_directory_fixture_v1(j.job_number,j.client_request,j.diagnosis,
        j.work_performed,j.notes,p.name,b.brand,b.model,b.year,b.serial_number)) as fixture
    from public.mechanic_jobs j
    join people p on p.id=j.customer_id
    left join public.job_statuses s on s.tenant_id=shop and s.id=j.status_id
    left join public.mechanic_job_bikes jb on jb.tenant_id=shop and jb.job_id=j.id
    left join bikes b on b.id=coalesce(jb.bike_id,j.bike_id)
    where j.tenant_id=shop and j.deleted_at is null
    group by j.id,s.id
  ), jobs as (
    select customer_id, max(visited) filter(where not fixture) as last_visit,
      (array_agg(bike_id order by in_shop desc,arrival_date desc,id) filter(where not fixture))[1] as bike_id,
      (array_agg(id order by arrival_date desc,id) filter(where not fixture and in_shop))[1] as open_id
    from by_job group by customer_id
  ), bills as materialized (
    select i.id,i.customer_id,i.invoice_number,i.date,i.total,i.paid_amount,i.balance,
           public.invoice_list_status_v1(i.status) as state
    from public.sales_invoices i where i.tenant_id=shop
  ), issued as materialized (
    select * from bills where state in ('sent','confirmed','overdue') and balance>0.5
  ), sales as (
    select customer_id, max(date) filter(where state not in ('draft','cancelled')) as last_visit,
      sum(paid_amount) filter(where state<>'cancelled') as paid
    from bills group by customer_id
  ), debt as (
    select customer_id,sum(balance) as owed,
      case when phrase<>'' then array_agg(invoice_number order by date,id) end as numbers
    from issued group by customer_id
  ), bike_words as (
    select customer_id, array_agg(t.word order by b.is_active desc,b.created_at desc,b.id,t.n) as words,
           array_agg(t.weight order by b.is_active desc,b.created_at desc,b.id,t.n) as weights
    from bikes b cross join lateral (values
      (1,b.brand,95),(2,b.model,95),(3,b.serial_number,110)) t(n,word,weight)
    where phrase<>''
    group by customer_id
  ), directory as materialized (
    select p.*, coalesce(j.bike_id,b.newest) as bike_id, j.open_id, w.arrival_date,
      greatest(j.last_visit,s.last_visit) as last_visit, coalesce(s.paid,0) as paid, d.owed,
      j.customer_id is not null or b.customer_id is not null or s.customer_id is not null as active,
      -- La igualdad literal cubre también códigos guardados sin los
      -- separadores que sí trae la búsqueda, por ejemplo el dígito final de un RUT.
      case when phrase='' then 1
        -- Un fragmento numérico debe aparecer tal cual incluso con
        -- tolerancia de errores. Sólo puntuar a quienes podrían contenerlo.
        when digits is not null and strpos(regexp_replace(
          array_to_string(src.fields,''),'[^0-9]+','','g'),digits)=0 then 0
        -- La misma condición necesaria, antes de descomponer cada campo.
        when word_hint is not null and length(translate(word_hint,
          public.search_text_fold(array_to_string(src.fields,E'\n')),''))>tolerance then 0
        else coalesce(nullif(
        public.customer_directory_score_v1(phrase,src.fields,
          array[130,125,125,115,120,110] || bw.weights ||
            array_fill(105,array[coalesce(cardinality(d.numbers),0)]),terms),0),
        case when cardinality(patterns)>0
              and public.search_text_fold(array_to_string(src.fields,E'\n')) ~ all(patterns)
          then 1 else 0 end) end as score
    from people p
    left join owned b on b.customer_id=p.id
    left join bike_words bw on bw.customer_id=p.id
    left join jobs j on j.customer_id=p.id
    left join by_job w on w.id=j.open_id
    left join sales s on s.customer_id=p.id
    left join debt d on d.customer_id=p.id
    cross join lateral (select array[p.name,p.phone,regexp_replace(p.phone,'[^0-9]','','g'),
      p.email,p.rut,w.job_number] || bw.words || d.numbers as fields) src
  ), filtered as materialized (
    select id,row_number() over (order by score desc,
      case when selected='active' then last_visit end desc nulls last,
      case when selected='workshop' then arrival_date end asc,
      case when selected='owed' then owed end desc,
      case when selected<>'workshop' then lower(name) end collate "C",id) as pos
    from directory where score>0 and case selected when 'active' then active
      when 'workshop' then open_id is not null when 'owed' then owed is not null else true end
  ), totals as (
    select count(*) as n, count(*) filter(where active) as active_count,
      count(*) filter(where open_id is not null) as workshop_count,
      count(*) filter(where owed is not null) as owed_count,
      count(*) filter(where score>0) as matches
    from directory
  ), bounds as (
    select count(*) as n,least(requested,greatest(1,(count(*)+page_size-1)/page_size)) as page
    from filtered
  ), wanted as materialized (
    select r.*,f.pos from filtered f join directory r on r.id=f.id cross join bounds z
    where f.pos>(z.page-1)*page_size and f.pos<=z.page*page_size
  ), shown_bikes as (
    select b.customer_id,jsonb_agg(jsonb_build_object('id',b.id,'brand',b.brand,'model',b.model,
      'color',b.color,'bike_type',b.bike_type) order by b.is_active desc,b.created_at desc,b.id) as bikes
    from bikes b join wanted w on w.id=b.customer_id group by b.customer_id
  ), shown_bills as (
    select i.customer_id,jsonb_agg(jsonb_build_object('id',i.id,'invoice_number',i.invoice_number,
      'date',i.date,'balance',i.balance,'total',i.total,'paid_amount',i.paid_amount) order by i.date,i.id) as invoices
    from issued i join wanted w on w.id=i.customer_id group by i.customer_id
  ), details as (
    select w.pos,jsonb_build_object('tenant_id',shop,'customer',jsonb_build_object(
        'id',w.id,'name',w.name,'phone',w.phone),
      'bikes',coalesce(b.bikes,'[]'::jsonb),'main_bike_id',w.bike_id,'has_activity',w.active,
      'last_visit_at',w.last_visit,'paid',w.paid,'owed_invoices',coalesce(s.invoices,'[]'::jsonb),
      'workshop_job',case when w.open_id is not null then jsonb_build_object(
        'id',j.id,'job_number',j.job_number,'arrival_date',j.arrival_date,'status',j.status,
        'job_status',case when j.code is not null then jsonb_build_object(
          'name',j.name,'code',j.code,'color',j.color) end) end) as body
    from wanted w left join by_job j on j.id=w.open_id
    left join shown_bikes b on b.customer_id=w.id
    left join shown_bills s on s.customer_id=w.id
  ), amounts as (
    select count(*) as n,coalesce(sum(balance),0) as owed,min(date) as oldest from issued
  ), unassigned as (
    -- En «Por cobrar» hay una sola fila para todas las facturas sin cliente.
    select count(*) as n,coalesce(sum(i.balance),0) as owed,min(i.date) as oldest,
      case when selected='owed' and phrase='' then string_agg(i.invoice_number,' · ' order by i.date desc,i.id) end as numbers
    from issued i left join people p on p.id=i.customer_id where p.id is null
  )
  select jsonb_build_object('tenant_id',shop,'page',z.page,'total',z.n,
    'all_count',t.n,'active_count',t.active_count,'workshop_count',t.workshop_count,
    'owed_count',t.owed_count,'owed_total',a.owed,'owed_invoice_count',a.n,'oldest_owed',a.oldest,
    'elsewhere',case when phrase='' then 0 else t.matches-z.n end,
    'unassigned_count',u.n,'unassigned_total',u.owed,'unassigned_oldest',u.oldest,'unassigned_numbers',u.numbers,
    'rows',coalesce((select jsonb_agg(body order by pos) from details),'[]'::jsonb))
  into answer from bounds z cross join totals t cross join amounts a cross join unassigned u;
  return answer;
end;
$customers$;

revoke all on function public.invoice_list_status_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.invoice_list_status_v1(text) to authenticated;
revoke all on function public.sales_invoice_page_v1(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.sales_invoice_page_v1(jsonb) to authenticated;
revoke all on function public.customer_directory_typo_v1(text,text) from public, anon, authenticated, service_role;
grant execute on function public.customer_directory_typo_v1(text,text) to authenticated;
revoke all on function public.customer_directory_score_v1(text,text[],integer[],text[]) from public, anon, authenticated, service_role;
grant execute on function public.customer_directory_score_v1(text,text[],integer[],text[]) to authenticated;
revoke all on function public.customer_directory_fixture_v1(text,text,text,text,text,text,text,text,integer,text) from public, anon, authenticated, service_role;
grant execute on function public.customer_directory_fixture_v1(text,text,text,text,text,text,text,text,integer,text) to authenticated;
revoke all on function public.customer_directory_page_v1(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.customer_directory_page_v1(jsonb) to authenticated;

-- Las otras cinco relaciones ya emiten avisos por taller. Falta el cambio
-- de una bici, que puede alterar la búsqueda y el recuento de actividad.
drop trigger if exists table_changes_broadcast_insert on public.bikes;
create trigger table_changes_broadcast_insert after insert on public.bikes
  referencing new table as changed_rows for each statement
  when (not public.workshop_restore_effect_suppressed('public.bikes'::regclass, 'table_changes_broadcast_insert'::name))
  execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.bikes;
create trigger table_changes_broadcast_update after update on public.bikes
  referencing new table as changed_rows for each statement
  execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_delete on public.bikes;
create trigger table_changes_broadcast_delete after delete on public.bikes
  referencing old table as changed_rows for each statement
  execute function public.broadcast_table_changes();

commit;
