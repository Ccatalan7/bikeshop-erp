-- La recepción que el cliente acepta (dueño, 2026-12-23: «me gustó lo que armaste de los
-- documentos y la firma o aprobacion por whatsapp»). Contrato:
-- docs/architecture/documentos-para-el-cliente.md.
--
-- - Cada trabajo que entra tiene su documento de recepción por versiones: qué llegó, cómo
--   llegó, qué se pidió y las condiciones, con las palabras exactas que vio el cliente. Una
--   versión no se edita: si cambia lo que dice, nace otra.
-- - El sí queda aparte y tampoco se edita: con qué versión, de qué forma, a qué hora, desde
--   qué número o con qué firma, y el mensaje que lo prueba.
-- - Los plazos son ajustes del taller; cada versión guarda los suyos.
-- - Nada de esto detiene un trabajo. Parte apagado: `workshop_reception_mode`.

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- 1. Los plazos y el interruptor
-- ---------------------------------------------------------------------------

create or replace function public.company_setting_whole_internal(
  p_tenant_id uuid, p_key text, p_low integer, p_high integer, p_default integer
) returns integer
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce((
    select least(greatest(btrim(setting.value)::integer, p_low), p_high)
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id
       and setting.key = p_key
       and btrim(setting.value) ~ '^[0-9]{1,7}$'
     order by setting.updated_at desc nulls last
     limit 1), p_default);
$function$;

-- 45 días el trabajo y 6 meses los repuestos nuevos: el piso de la ley son 30 días hábiles
-- (art. 41) y 6 meses (art. 21). Antes partía en 14 días y 2 meses.
create or replace function public.workshop_warranty_policy_v1(p_tenant_id uuid)
returns table(service_days integer, parts_months integer)
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select public.company_setting_whole_internal(p_tenant_id, 'workshop_service_warranty_days', 0, 365, 45),
         public.company_setting_whole_internal(p_tenant_id, 'workshop_parts_warranty_months', 0, 24, 6);
$function$;

create or replace function public.workshop_reception_terms_internal(p_tenant_id uuid)
returns jsonb
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'free_days', public.company_setting_whole_internal(p_tenant_id, 'workshop_pickup_free_days', 0, 90, 15),
    'daily_amount', public.company_setting_whole_internal(p_tenant_id, 'workshop_storage_daily_amount', 0, 20000, 1000),
    'cap_amount', public.company_setting_whole_internal(p_tenant_id, 'workshop_storage_cap_amount', 0, 500000, 30000),
    'service_warranty_days', policy.service_days,
    'parts_warranty_months', policy.parts_months)
    from public.workshop_warranty_policy_v1(p_tenant_id) policy;
$function$;

-- `on`, `off` o los celulares con que se prueba, como `workshop_quote_review_step`.
create or replace function public.workshop_reception_on_internal(p_tenant_id uuid, p_phone text)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce((
    select case
      when lower(btrim(coalesce(setting.value, ''))) = 'on' then true
      else public.normalize_whatsapp_phone(p_phone) = any (
        select public.normalize_whatsapp_phone(btrim(phone.value))
          from unnest(regexp_split_to_array(coalesce(setting.value, ''), '[,;\n]+')) as phone(value)
         where btrim(phone.value) ~ '[0-9]{8}')
    end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id
       and setting.key = 'workshop_reception_mode'
     order by setting.updated_at desc nulls last
     limit 1), false);
$function$;

-- Lo que entró desde que se encendió. Las bicis que ya estaban en el taller, no.
create or replace function public.job_reception_applies_internal(p_job public.mechanic_jobs)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce(
    p_job.id is not null
    and p_job.deleted_at is null
    and p_job.intake_kind in ('bike', 'component')
    and p_job.workflow_kind <> 'sale'
    and exists (
      select 1
        from public.mechanic_job_creations creation
        join public.company_settings started
          on started.tenant_id = creation.tenant_id
         and started.key = 'workshop_reception_started_at'
         and btrim(started.value) ~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}'
       where creation.tenant_id = p_job.tenant_id
         and creation.job_id = p_job.id
         and creation.completed_at >= btrim(started.value)::timestamptz)
    and public.workshop_reception_on_internal(p_job.tenant_id, (
      select customer.phone from public.customers customer
       where customer.id = p_job.customer_id and customer.tenant_id = p_job.tenant_id)),
    false);
$function$;

-- ---------------------------------------------------------------------------
-- 2. Cómo llegó, el documento por versiones y la aceptación
-- ---------------------------------------------------------------------------

create table public.mechanic_job_arrivals (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  -- Nula cuando se dejó un componente.
  bike_id uuid references public.bikes(id) on delete cascade,
  -- «Rayón en el tubo superior».
  marks text[] not null default '{}' check (cardinality(marks) <= 8),
  -- «Luces», «caramayola».
  stays text[] not null default '{}' check (cardinality(stays) <= 12),
  noted_by uuid,
  noted_at timestamptz not null default clock_timestamp()
);
create unique index mechanic_job_arrivals_one
  on public.mechanic_job_arrivals (job_id, coalesce(bike_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index mechanic_job_arrivals_tenant on public.mechanic_job_arrivals (tenant_id);
comment on table public.mechanic_job_arrivals is
  'Cómo llegó cada bici de un trabajo y qué queda con ella: lo dice el documento de recepción.';

create table public.mechanic_job_reception_documents (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete restrict,
  job_id uuid not null references public.mechanic_jobs(id) on delete restrict,
  version integer not null check (version >= 1),
  -- Lo que dice, con sus palabras (`job_reception_content_internal`).
  document jsonb not null check (jsonb_typeof(document) = 'object'),
  content_hash text not null check (content_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default clock_timestamp(),
  created_by uuid,
  constraint mechanic_job_reception_documents_version unique (tenant_id, job_id, version)
);
create index mechanic_job_reception_documents_job on public.mechanic_job_reception_documents (job_id);
comment on table public.mechanic_job_reception_documents is
  'El documento de recepción de cada trabajo, por versiones. Una versión no se edita ni se borra.';

create table public.mechanic_job_reception_acceptances (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete restrict,
  job_id uuid not null references public.mechanic_jobs(id) on delete restrict,
  document_id uuid not null references public.mechanic_job_reception_documents(id) on delete restrict,
  content_hash text not null check (content_hash ~ '^[0-9a-f]{64}$'),
  method text not null check (method in ('whatsapp_button', 'quote_button', 'signature')),
  accepted_at timestamptz not null,
  -- Con un botón: el número, lo que decía y los mensajes que lo prueban.
  phone text,
  button_text text,
  external_message_id text,
  message_id uuid,
  card_message_id uuid,
  -- Con el dedo: los trazos y quién tenía el teléfono.
  signature jsonb check (signature is null or jsonb_typeof(signature) = 'object'),
  signer_name text,
  taken_by uuid,
  evidence_hash text not null check (evidence_hash ~ '^[0-9a-f]{64}$'),
  -- `7F3A-91C2`: lo dice el documento y lo encuentra en el sistema.
  code text not null check (code ~ '^[0-9A-F]{4}-[0-9A-F]{4}$'),
  created_at timestamptz not null default clock_timestamp(),
  constraint mechanic_job_reception_acceptances_once unique (document_id, method),
  constraint mechanic_job_reception_acceptances_proof check (
    case when method = 'signature' then signature is not null
         else phone is not null and external_message_id is not null end)
);
create index mechanic_job_reception_acceptances_job on public.mechanic_job_reception_acceptances (job_id);
create index mechanic_job_reception_acceptances_tenant on public.mechanic_job_reception_acceptances (tenant_id, accepted_at desc);
comment on table public.mechanic_job_reception_acceptances is
  'El sí del cliente a una versión exacta de su recepción: con un botón de WhatsApp o con su firma. No se edita ni se borra.';

-- El PDF tal como salió, guardado aparte.
create table public.mechanic_job_reception_files (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete restrict,
  job_id uuid not null references public.mechanic_jobs(id) on delete restrict,
  document_id uuid not null references public.mechanic_job_reception_documents(id) on delete restrict,
  accepted boolean not null,
  storage_path text not null unique,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  size_bytes integer not null check (size_bytes > 0),
  created_at timestamptz not null default clock_timestamp()
);
create index mechanic_job_reception_files_job on public.mechanic_job_reception_files (job_id);
create index mechanic_job_reception_files_document on public.mechanic_job_reception_files (document_id);
create index mechanic_job_reception_files_tenant on public.mechanic_job_reception_files (tenant_id);
comment on table public.mechanic_job_reception_files is
  'Cada PDF de recepción que se le mandó al cliente, con su huella. El archivo está en el almacenamiento privado `customer-papers`.';

alter table public.mechanic_job_arrivals enable row level security;
alter table public.mechanic_job_reception_documents enable row level security;
alter table public.mechanic_job_reception_acceptances enable row level security;
alter table public.mechanic_job_reception_files enable row level security;
revoke all on table public.mechanic_job_arrivals, public.mechanic_job_reception_documents,
  public.mechanic_job_reception_acceptances, public.mechanic_job_reception_files
  from public, anon, authenticated, service_role;
grant select on table public.mechanic_job_arrivals, public.mechanic_job_reception_documents,
  public.mechanic_job_reception_acceptances, public.mechanic_job_reception_files to service_role;
-- El equipo del taller lee lo suyo, también cuando le pregunta al asistente. Los trazos de la
-- firma se ven sólo en el documento (`job_reception_v1`).
grant select on table public.mechanic_job_arrivals, public.mechanic_job_reception_documents,
  public.mechanic_job_reception_files to authenticated;
grant select (id, tenant_id, job_id, document_id, content_hash, method, accepted_at, phone, button_text,
  external_message_id, message_id, card_message_id, signer_name, taken_by, evidence_hash, code, created_at)
  on table public.mechanic_job_reception_acceptances to authenticated;
create policy mechanic_job_arrivals_select on public.mechanic_job_arrivals for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));
create policy mechanic_job_reception_documents_select on public.mechanic_job_reception_documents for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));
create policy mechanic_job_reception_acceptances_select on public.mechanic_job_reception_acceptances for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));
create policy mechanic_job_reception_files_select on public.mechanic_job_reception_files for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));

create or replace function public.keep_reception_record_internal()
returns trigger
language plpgsql
set search_path to 'pg_catalog', 'pg_temp'
as $function$
begin
  raise exception 'El registro de la recepción no se cambia: nace otra versión'
    using errcode = '55000';
end;
$function$;

create trigger mechanic_job_reception_documents_kept
  before update or delete on public.mechanic_job_reception_documents
  for each row execute function public.keep_reception_record_internal();
create trigger mechanic_job_reception_acceptances_kept
  before update or delete on public.mechanic_job_reception_acceptances
  for each row execute function public.keep_reception_record_internal();
create trigger mechanic_job_reception_files_kept
  before update or delete on public.mechanic_job_reception_files
  for each row execute function public.keep_reception_record_internal();

-- El computador ve la firma apenas se hace en el celular.
create trigger table_changes_broadcast_insert
  after insert on public.mechanic_job_reception_acceptances
  referencing new table as changed_rows for each statement
  when (not public.workshop_restore_effect_suppressed('public.mechanic_job_reception_acceptances'::regclass, 'table_changes_broadcast_insert'))
  execute function public.broadcast_table_changes('job_id');

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'included(rel, capture_at, merge_at, action, parent, link, why) as (values';
begin
  if source like '%mechanic_job_reception_documents%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('mechanic_job_arrivals', 208, 53, 'member', 'mechanic_jobs', 'job_id',
     'Cómo llegó la bici. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_reception_documents', 209, 54, 'member', 'mechanic_jobs', 'job_id',
     'Lo que se le entregó al cliente al recibir su bici. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_reception_acceptances', 210, 55, 'member', 'mechanic_jobs', 'job_id',
     'El sí del cliente a sus condiciones. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_reception_files', 211, 56, 'member', 'mechanic_jobs', 'job_id',
     'Los PDF que recibió el cliente. Sólo vuelven junto al trabajo perdido.'),$more$);
end
$policy$;

-- Sólo el servidor escribe; el equipo de la tienda lee lo suyo.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('customer-papers', 'customer-papers', false, 10485760, array['application/pdf'])
on conflict (id) do nothing;
create policy customer_papers_select on storage.objects for select to authenticated
  using (bucket_id = 'customer-papers' and split_part(name, '/', 1) = (select public.user_tenant_id())::text);

-- ---------------------------------------------------------------------------
-- 3. Lo que dice
-- ---------------------------------------------------------------------------

-- Lo que pidió el cliente, dicho como lo dice el catálogo del taller: «Cambio de cámara
-- trasera», «Regulación de frenos». El papel no copia lo escrito al ingresar: ahí van también
-- notas del taller («conseguir adaptador», «presupuesto del cliente»), y sólo sale lo que se
-- reconoce como un pedido.
create or replace function public.job_asked_for_customer_internal(p_text text)
returns text[]
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with words(key, one, many, feminine) as (values
    ('tube:tubes', 'cámara', 'cámaras', true),
    ('tubeless:tubes', 'tubeless', 'tubeless', false),
    ('tire:tires', 'neumático', 'neumáticos', false),
    ('chain:chain', 'cadena', 'cadena', true),
    ('sprockets:sprockets', 'piñón', 'piñón', false),
    ('chainrings:chainrings', 'volante', 'volante', false),
    ('pads:brakes', 'pastillas', 'pastillas', true),
    ('rotor:brakes', 'disco de freno', 'discos de freno', false),
    ('caliper:brakes', 'cáliper', 'cálipers', false),
    ('adapter:brakes', 'adaptador de freno', 'adaptadores de freno', false),
    ('brake_cables:brakes', 'piolas de freno', 'piolas de freno', true),
    ('lever:brakes', 'manilla de freno', 'manillas de freno', true),
    ('brake:brakes', 'freno', 'frenos', false),
    ('bearing:hubs', 'maza', 'mazas', true),
    ('axle:hubs', 'eje', 'ejes', false),
    ('wheel:truing', 'rueda', 'ruedas', true),
    ('spokes:truing', 'rayos', 'rayos', false),
    ('bearing:headset', 'dirección', 'dirección', true),
    ('bearing:bottom_bracket', 'motor', 'motor', false),
    ('derailleur:shifting', 'cambio trasero', 'cambio trasero', false),
    ('front_derailleur:shifting', 'cambio delantero', 'cambio delantero', false),
    ('shifter:shifting', 'manilla de cambio', 'manillas de cambio', true),
    ('cables:shifting', 'cambios', 'cambios', false),
    ('drivetrain:drivetrain', 'transmisión', 'transmisión', true),
    ('fork:suspension', 'suspensión', 'suspensión', true),
    ('hanger:shifting', 'postiza', 'postiza', true),
    ('grips:cockpit', 'puños', 'puños', false),
    ('pedals:drivetrain', 'pedales', 'pedales', false),
    ('saddle:cockpit', 'asiento', 'asiento', false),
    ('seatpost:cockpit', 'tija', 'tija', true),
    ('stem:cockpit', 'tee', 'tee', false),
    ('handlebar:cockpit', 'manubrio', 'manubrio', false),
    ('frame:frame', 'cuadro', 'cuadro', false)
  ), asked as (
    select a.ord, a.key, a.side, a.kind, a.said, w.one, w.many, w.feminine,
           -- La pieza con la palabra que usó: patines, cassette, llanta.
           case
             when a.key = 'pads:brakes' and a.said ~ '\m(patin|zapata)' then 'patines'
             when a.key = 'sprockets:sprockets' and a.said ~ '\m(cassette|casete)' then 'cassette'
             when a.key = 'chainrings:chainrings' and a.said ~ '\mbiela' then 'bielas'
             when a.key = 'chainrings:chainrings' and a.said ~ '\mplato' then 'plato'
             when a.key = 'wheel:truing' and a.kind = 'change' and a.said ~ '\mllanta' then 'llanta'
             when a.key = 'fork:suspension' and a.said ~ '\mhorquilla' then 'horquilla'
             when a.key = 'fork:suspension' and a.said ~ '\m(amortiguador|shock)' then 'amortiguador'
             when a.key = 'cables:shifting' and a.said ~ '\m(piola|funda)' then 'piolas de cambio'
             when a.key = 'bearing:hubs' and a.said ~ '\mnucleo' then 'núcleo'
             when a.key = 'spokes:truing' and a.kind <> 'change' then case a.side when 'both' then 'ruedas' else 'rueda' end
             when a.key = 'accessory:accessories' then (
               select part.name from (values
                 ('tapabarro', 'tapabarros'), ('luz', 'luz'), ('luces', 'luces'), ('parrilla', 'parrilla'), ('canasto', 'canasto'),
                 ('timbre', 'timbre'), ('campanilla', 'campanilla'), ('candado', 'candado'), ('caramayola', 'caramayola'),
                 ('portabotella', 'portabotella'), ('bombin', 'bombín'), ('pata lateral', 'pata lateral'), ('parador', 'pata lateral'),
                 ('espejo', 'espejo'), ('portaequipaje', 'portaequipaje')) part(root, name)
                where strpos(a.said, part.root) > 0 limit 1)
             when a.side = 'both' then w.many
             else w.one end as piece,
           case
             when a.key = 'accessory:accessories' and a.kind = 'change' then 'Instalación de'
             when a.kind = 'change' then case
               when a.said ~ '\mreinstal' then 'Reinstalación de'
               when a.said ~ '\minstal' then 'Instalación de'
               when a.said ~ '\m(repon|reposici)' then 'Reposición de'
               when a.said ~ '\mcotiz' then 'Cotización de'
               when a.key in ('derailleur:shifting', 'front_derailleur:shifting') then 'Reemplazo de'
               else 'Cambio de' end
             when a.kind = 'service' then case
               when a.key = 'spokes:truing' then 'Enrayado de'
               when a.key = 'wheel:truing' then 'Centrado de'
               when a.said ~ '\m(limpi|lavad|lavar)' then 'Limpieza de'
               when a.said ~ '\mlubric' then 'Lubricación de'
               when a.said ~ '\mparch' then 'Parchado de'
               when a.said ~ '\minfl' then 'Inflado de'
               when a.said ~ '\m(recarg|rellen)' then 'Recarga de'
               when a.said ~ '\mrectific' then 'Rectificado de'
               when a.said ~ '\m(apret|apriet)' then 'Apriete de'
               when a.said ~ '\mengras' then 'Engrase de'
               when a.said ~ '\m(arregl|soluciona)' then 'Reparación de'
               when a.said ~ '\m(regul|ajust|agust)' then 'Regulación de'
               when a.key in ('brake:brakes', 'cables:shifting', 'derailleur:shifting', 'front_derailleur:shifting')
                    and a.said !~ '\m(manten|mantecion)' then 'Regulación de'
               else 'Mantención de' end
             else 'Revisión de' end as verb
      from public.job_request_asks_internal(p_text) a
      left join words w on w.key = a.key
     -- Lo que el lector agrega solo (con el eje se abre la maza) no lo pidió el cliente.
     where not (a.kind = 'service' and a.said in ('mantencion de maza', 'enrayado', 'regular cambios')
                and translate(lower(p_text), 'áéíóúüñ', 'aeiouun') !~ ('\m' || a.said || '\s*($|[+.,;:/()\[\]\n\r]|\s(y|mas|con)\s)'))
  ), named as (
    select ord, case
             when kind = 'full' then 'Diagnóstico completo'
             when key = 'wash:cleaning' then 'Limpieza general'
             when key = 'dirt:cleaning' then 'Limpieza de transmisión'
             when key = 'bleed:brakes' then case side when 'rear' then 'Purgado de freno trasero' when 'front' then 'Purgado de freno delantero' else 'Purgado de frenos' end
             when key = 'build:assembly' then 'Armado de bicicleta'
             when key = 'tubeless:tubes' and kind = 'service' then 'Recarga de líquido tubeless'
             when key = 'tubeless:tubes' and kind = 'change' then 'Conversión a tubeless'
             when piece is null then null
             else verb || ' ' || piece || case
               when key in ('derailleur:shifting', 'front_derailleur:shifting', 'tubeless:tubes') or side not in ('front', 'rear') then ''
               -- Los rayos y las pastillas van en plural; el lado concuerda con la pieza.
               when piece in ('rayos', 'patines') then case side when 'rear' then ' traseros' else ' delanteros' end
               when piece in ('pastillas', 'piolas de freno') then case side when 'rear' then ' traseras' else ' delanteras' end
               when coalesce(feminine, false) and piece <> 'núcleo' or piece in ('llanta', 'rueda') then case side when 'rear' then ' trasera' else ' delantera' end
               else case side when 'rear' then ' trasero' else ' delantero' end end
           end as said
      from asked
  )
  select coalesce(array_agg(one.said order by one.ord), '{}')
    from (select said, min(ord) as ord from named where said is not null group by said) one;
$function$;

-- «está lista», «están listos»: cómo concuerda lo que se dejó.
create or replace function public.job_item_ending_internal(p_job public.mechanic_jobs, p_item text, p_bikes integer)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select case
    when p_bikes > 1 then 'as'
    when p_job.intake_kind is distinct from 'component' then 'a'
    when word.first ~ '^(frenos|pedales|neumaticos|discos|aros|rayos|cambios|amortiguadores)$' then 'os'
    when word.first ~ '^(componente|cambio|freno|cuadro|marco|pedal|motor|pinon|cassette|disco|neumatico|amortiguador|aro|andador|carro|coche|manubrio|manillar|asiento|sillin|desviador|plato|volante|tee|eje|scooter|monopatin|triciclo|caliper)$' then 'o'
    when word.first ~ '^(ruedas|pastillas|mazas|camaras|bielas|llantas|manillas|cubiertas)$' then 'as'
    else 'a' end
    from (select substring(translate(lower(btrim(coalesce(p_item, ''))), 'áéíóúüñ', 'aeiouun') from '^[a-z]+') as first) word;
$function$;

-- Lo que encontró el Diagnóstico rápido al recibirla: «Freno trasero: frena poco».
create or replace function public.job_bike_found_internal(p_job_bike public.mechanic_job_bikes)
returns text[]
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select coalesce(array_agg(found.name
           || case when found.side in ('front', 'rear') then
                case found.side when 'front' then ' delanter' else ' traser' end
                || case when found.name like 'Pastillas de%' then 'as'
                        when found.name like 'Patines%' or found.name like 'Pastillas o%' then 'os'
                        when found.name in ('Rueda', 'Maza', 'Cámara') then 'a'
                        else 'o' end
              else '' end
           || ': ' || lower(left(found.reason, 1)) || substr(found.reason, 2) order by found.ord), '{}')
    from (
      -- «Pastillas o patines delanteros: gastados».
      select seen.ord, seen.name, seen.side,
             case when seen.name like 'Pastillas o%' then regexp_replace(btrim(seen.reason), '^(Gastad|Contaminad)as$', '\1os')
                  else btrim(seen.reason) end as reason
        from public.quick_review_sheet_internal(
               coalesce(p_job_bike.diagnosis_sheet_data, '{}'::jsonb),
               public.job_bike_has_rim_brakes_internal(
                 p_job_bike.tenant_id, p_job_bike.bike_id, '[]', coalesce(p_job_bike.diagnosis_sheet_data, '{}'::jsonb))) seen
       where nullif(btrim(seen.reason), '') is not null
       order by seen.ord
       limit 4) found;
$function$;

-- El documento de un trabajo como se diría ahora, con sus palabras exactas: es lo que se
-- congela en cada versión. La foto, el logo y los datos de la tienda se ponen al leerlo.
create or replace function public.job_reception_content_internal(p_job public.mechanic_jobs)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_customer public.customers%rowtype;
  v_terms jsonb := public.workshop_reception_terms_internal(p_job.tenant_id);
  v_free integer := (v_terms->>'free_days')::integer;
  v_daily integer := (v_terms->>'daily_amount')::integer;
  v_cap integer := (v_terms->>'cap_amount')::integer;
  v_service integer := (v_terms->>'service_warranty_days')::integer;
  v_parts integer := (v_terms->>'parts_warranty_months')::integer;
  v_received timestamptz;
  v_unclaimed date;
  v_item text := public.workshop_notice_item_internal(p_job);
  v_bikes jsonb;
  v_request text;
  v_ending text;
  v_warranty text;
begin
  select * into v_customer
    from public.customers customer
   where customer.id = p_job.customer_id and customer.tenant_id = p_job.tenant_id;

  v_received := coalesce(
    (select min(creation.completed_at) from public.mechanic_job_creations creation
      where creation.tenant_id = p_job.tenant_id and creation.job_id = p_job.id),
    p_job.arrival_date, p_job.created_at);
  -- Un año completo desde el documento (Ley 19.496, art. 42).
  v_unclaimed := ((v_received at time zone public.workshop_time_zone_internal(p_job.tenant_id))::date + interval '1 year')::date;

  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'name', coalesce(public.bike_name_for_customer_internal(bike.brand, bike.model), 'bicicleta'),
           'color', nullif(btrim(bike.color), ''),
           'frame_size', nullif(btrim(bike.frame_size), ''),
           'serial_number', nullif(btrim(bike.serial_number), ''),
           'state', nullif(to_jsonb(coalesce(arrival.marks, '{}') || public.job_bike_found_internal(job_bike)), '[]'::jsonb),
           'stays', nullif(to_jsonb(coalesce(arrival.stays, '{}')), '[]'::jsonb)))
           order by job_bike.order_index, job_bike.created_at), '[]'::jsonb),
         nullif(btrim(string_agg(nullif(btrim(job_bike.work_requested), ''), E'\n' order by job_bike.order_index, job_bike.created_at)), '')
    into v_bikes, v_request
    from public.mechanic_job_bikes job_bike
    join public.bikes bike on bike.id = job_bike.bike_id and bike.tenant_id = job_bike.tenant_id
    left join public.mechanic_job_arrivals arrival
      on arrival.job_id = job_bike.job_id and arrival.bike_id = job_bike.bike_id
   where job_bike.tenant_id = p_job.tenant_id and job_bike.job_id = p_job.id;

  v_ending := public.job_item_ending_internal(p_job, v_item, jsonb_array_length(v_bikes));
  v_warranty := btrim(concat_ws(' ',
    case when v_service > 0 then 'Trabajo, ' || v_service || case when v_service = 1 then ' día.' else ' días.' end end,
    case when v_parts > 0 then 'Repuestos nuevos, ' || v_parts || case when v_parts = 1 then ' mes.' else ' meses.' end end));

  return jsonb_strip_nulls(jsonb_build_object(
    'format', 1,
    'job_number', p_job.job_number,
    'received_at', to_jsonb(v_received),
    'customer', jsonb_build_object(
      'name', nullif(btrim(v_customer.name), ''),
      'phone', nullif(coalesce(public.normalize_whatsapp_phone(v_customer.phone), ''), '')),
    'item', v_item,
    'bikes', nullif(v_bikes, '[]'::jsonb),
    'asked', nullif(to_jsonb(public.job_asked_for_customer_internal(coalesce(v_request, p_job.client_request))), '[]'::jsonb),
    'terms', v_terms,
    'unclaimed_on', to_jsonb(v_unclaimed),
    -- Los plazos de retiro, del aviso en adelante.
    'steps', (
      select jsonb_agg(step.said order by step.ord)
        from (values
          (1, jsonb_build_object('kind', 'free',
                'title', case when v_daily > 0 then v_free || case when v_free = 1 then ' día sin costo' else ' días sin costo' end else 'Sin costo' end,
                'body', 'Desde el aviso de que ' || case when length(v_ending) = 2 then 'están list' else 'está list' end || v_ending || '.')),
          (2, case when v_daily > 0 then jsonb_build_object('kind', 'storage',
                'title', public.workshop_notice_money_internal(v_daily) || ' por día',
                'body', 'Desde el día ' || (v_free + 1)
                        || case when v_cap > 0 then ', con tope de ' || public.workshop_notice_money_internal(v_cap) else '' end || '.') end),
          (3, jsonb_build_object('kind', 'unclaimed',
                'title', extract(day from v_unclaimed)::integer || ' ' || left(public.month_name_internal(v_unclaimed), 3) || ' ' || extract(year from v_unclaimed)::integer,
                'body', 'Al año sin retiro se entiende abandonad' || v_ending || ' (art. 42, Ley 19.496). Con aviso previo.'))
        ) step(ord, said)
       where step.said is not null),
    'conditions', (
      select jsonb_agg(one.said order by one.ord)
        from (values
          (1, jsonb_build_object('title', 'Presupuesto previo', 'body', 'Ningún trabajo parte sin tu aprobación.')),
          (2, case when v_warranty <> '' then jsonb_build_object('title', 'Garantía', 'body', v_warranty || ' Sin perjuicio de la garantía legal.') end)
        ) one(ord, said)
       where one.said is not null)));
end;
$function$;

-- La versión que vale para este trabajo: la aceptada si la hay; si no, la última si todavía
-- dice lo mismo; y si no, una nueva.
create or replace function public.job_reception_current_internal(p_job public.mechanic_jobs, p_actor uuid)
returns public.mechanic_job_reception_documents
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_document public.mechanic_job_reception_documents%rowtype;
  v_content jsonb;
  v_hash text;
begin
  perform pg_advisory_xact_lock(hashtextextended('job-reception:' || p_job.id::text, 0));
  select document.* into v_document
    from public.mechanic_job_reception_documents document
   where document.tenant_id = p_job.tenant_id
     and document.job_id = p_job.id
     and exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                  where acceptance.document_id = document.id)
   order by document.version desc
   limit 1;
  if found then
    return v_document;
  end if;

  v_content := public.job_reception_content_internal(p_job);
  v_hash := encode(extensions.digest(convert_to(v_content::text, 'UTF8'), 'sha256'), 'hex');
  select document.* into v_document
    from public.mechanic_job_reception_documents document
   where document.tenant_id = p_job.tenant_id and document.job_id = p_job.id
   order by document.version desc
   limit 1;
  if found and v_document.content_hash = v_hash then
    return v_document;
  end if;

  insert into public.mechanic_job_reception_documents (tenant_id, job_id, version, document, content_hash, created_by)
  values (p_job.tenant_id, p_job.id, coalesce(v_document.version, 0) + 1, v_content, v_hash, p_actor)
  returning * into v_document;
  return v_document;
end;
$function$;

-- Lo que dibujan el PDF, la cuenta y el celular: la versión congelada más la imagen de la
-- bici, la tienda y lo que se aceptó de ella.
create or replace function public.job_reception_json_internal(
  p_document public.mechanic_job_reception_documents, p_accept_button text default null
) returns jsonb
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select p_document.document || jsonb_strip_nulls(jsonb_build_object(
    'id', p_document.id,
    'job_id', p_document.job_id,
    'version', p_document.version,
    'content_hash', p_document.content_hash,
    'issued_at', p_document.created_at,
    'bike_image_url', public.job_bike_image_internal(job),
    'city', public.shop_city_internal(job.tenant_id),
    'accept_button', p_accept_button,
    'acceptances', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'method', acceptance.method,
               'accepted_at', acceptance.accepted_at,
               'phone', acceptance.phone,
               'button_text', acceptance.button_text,
               'code', acceptance.code,
               'signature', acceptance.signature)) order by acceptance.accepted_at)
        from public.mechanic_job_reception_acceptances acceptance
       where acceptance.document_id = p_document.id),
    'storefront', public.storefront_identity_internal(job.tenant_id)
      || jsonb_strip_nulls(jsonb_build_object('storeUrl', public.workshop_notice_store_url_internal(job.tenant_id)))))
    from public.mechanic_jobs job
   where job.id = p_document.job_id and job.tenant_id = p_document.tenant_id;
$function$;

-- ---------------------------------------------------------------------------
-- 4. El sí
-- ---------------------------------------------------------------------------

-- Una vez por versión y por forma: el mismo toque dos veces es el mismo sí.
create or replace function public.accept_job_reception_internal(
  p_document_id uuid,
  p_method text,
  p_accepted_at timestamptz,
  p_phone text default null,
  p_button_text text default null,
  p_external_message_id text default null,
  p_message_id uuid default null,
  p_card_message_id uuid default null,
  p_signature jsonb default null,
  p_taken_by uuid default null
) returns public.mechanic_job_reception_acceptances
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_document public.mechanic_job_reception_documents%rowtype;
  v_said public.mechanic_job_reception_acceptances%rowtype;
  v_hash text;
begin
  select * into v_document
    from public.mechanic_job_reception_documents document
   where document.id = p_document_id;
  if not found then
    raise exception 'La recepción no existe' using errcode = 'P0002';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('job-reception:' || v_document.job_id::text, 0));
  select * into v_said
    from public.mechanic_job_reception_acceptances acceptance
   where acceptance.document_id = v_document.id and acceptance.method = p_method;
  if found then
    return v_said;
  end if;

  v_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'document_id', v_document.id, 'content_hash', v_document.content_hash, 'method', p_method,
    'accepted_at', p_accepted_at, 'phone', p_phone, 'button_text', p_button_text,
    'external_message_id', p_external_message_id, 'signature', p_signature)::text, 'UTF8'), 'sha256'), 'hex');
  insert into public.mechanic_job_reception_acceptances (
    tenant_id, job_id, document_id, content_hash, method, accepted_at, phone, button_text,
    external_message_id, message_id, card_message_id, signature, signer_name, taken_by, evidence_hash, code
  ) values (
    v_document.tenant_id, v_document.job_id, v_document.id, v_document.content_hash, p_method, p_accepted_at,
    public.normalize_whatsapp_phone(p_phone), left(nullif(btrim(p_button_text), ''), 80),
    p_external_message_id, p_message_id, p_card_message_id, p_signature,
    v_document.document #>> '{customer,name}', p_taken_by, v_hash,
    upper(substr(v_hash, 1, 4) || '-' || substr(v_hash, 5, 4))
  ) returning * into v_said;
  return v_said;
end;
$function$;

-- Un dibujo con forma de firma: trazos dentro del recuadro, sin exceso ni un toque suelto.
create or replace function public.hand_signature_internal(p_signature jsonb)
returns jsonb
language plpgsql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
declare
  v_width numeric;
  v_height numeric;
  v_stroke jsonb;
  v_value jsonb;
  v_at integer;
  v_points integer := 0;
  v_left numeric := 'infinity';
  v_right numeric := '-infinity';
begin
  if jsonb_typeof(p_signature) is distinct from 'object'
     or jsonb_typeof(p_signature->'width') is distinct from 'number'
     or jsonb_typeof(p_signature->'height') is distinct from 'number'
     or jsonb_typeof(p_signature->'strokes') is distinct from 'array'
     or octet_length(p_signature::text) > 60000 then
    return null;
  end if;
  v_width := (p_signature->>'width')::numeric;
  v_height := (p_signature->>'height')::numeric;
  if v_width not between 80 and 4000 or v_height not between 40 and 4000
     or jsonb_array_length(p_signature->'strokes') not between 1 and 80 then
    return null;
  end if;
  for v_stroke in select value from jsonb_array_elements(p_signature->'strokes') loop
    if jsonb_typeof(v_stroke) <> 'array' or jsonb_array_length(v_stroke) < 2 or jsonb_array_length(v_stroke) % 2 <> 0 then
      return null;
    end if;
    v_at := 0;
    for v_value in select value from jsonb_array_elements(v_stroke) loop
      if jsonb_typeof(v_value) <> 'number' or (v_value::text)::numeric not between -50 and 4050 then
        return null;
      end if;
      if v_at % 2 = 0 then
        v_left := least(v_left, (v_value::text)::numeric);
        v_right := greatest(v_right, (v_value::text)::numeric);
        v_points := v_points + 1;
      end if;
      v_at := v_at + 1;
    end loop;
  end loop;
  if v_points < 8 or v_right - v_left < v_width * .08 then
    return null;
  end if;
  return jsonb_build_object('width', round(v_width), 'height', round(v_height), 'strokes', p_signature->'strokes');
end;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Lo que piden las pantallas del taller
-- ---------------------------------------------------------------------------

-- La recepción de un trabajo, tal como está: qué versión vale, si se aceptó y en qué va su
-- mensaje. `applies` es falso en lo que entró antes de encenderla.
create or replace function public.job_reception_state_internal(p_job public.mechanic_jobs)
returns jsonb
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'applies', latest.id is not null or public.job_reception_applies_internal(p_job),
    'accepted', exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                         where acceptance.document_id = latest.id),
    'document', case when latest.id is not null then public.job_reception_json_internal(latest) end,
    'terms', coalesce(latest.document->'terms', public.workshop_reception_terms_internal(p_job.tenant_id)),
    'notice', (
      select jsonb_build_object('state', case when message.external_status = 'failed' then 'failed' else notice.state end,
                                'reason', notice.reason, 'sent_at', notice.sent_at,
                                'template', notice.template_name, 'message_id', notice.message_id,
                                'conversation_id', message.conversation_id)
        from public.workshop_customer_notices notice
        left join public.messages message on message.id = notice.message_id and message.tenant_id = notice.tenant_id
       where notice.tenant_id = p_job.tenant_id and notice.job_id = p_job.id
         and notice.kind in ('received', 'reception_copy') and notice.channel = 'whatsapp'
       order by coalesce(notice.sent_at, notice.available_at) desc
       limit 1))
    from (select 1) one
    left join lateral (
      select candidate.*
        from public.mechanic_job_reception_documents candidate
       where candidate.tenant_id = p_job.tenant_id and candidate.job_id = p_job.id
       order by exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                         where acceptance.document_id = candidate.id) desc, candidate.version desc
       limit 1) latest on true;
$function$;

create or replace function public.job_for_staff_internal(p_job_id uuid)
returns public.mechanic_jobs
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_job public.mechanic_jobs%rowtype;
begin
  select * into v_job from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = public.user_tenant_id() and job.deleted_at is null;
  if not found or auth.uid() is null or public.messaging_is_staff_in_tenant(v_job.tenant_id) is not true then
    raise exception 'job_reception_not_found' using errcode = 'P0002';
  end if;
  return v_job;
end;
$function$;

create or replace function public.job_reception_v1(p_job_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  return public.job_reception_state_internal(public.job_for_staff_internal(p_job_id));
end;
$function$;

-- Lo mismo, dejando lista la versión que se va a mostrar para firmar.
create or replace function public.open_job_reception_v1(p_job_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_job public.mechanic_jobs := public.job_for_staff_internal(p_job_id);
begin
  if public.job_reception_applies_internal(v_job) then
    perform public.job_reception_current_internal(v_job, auth.uid());
  end if;
  return public.job_reception_state_internal(v_job);
end;
$function$;

-- Cómo llegó y qué queda con ella. Después de aceptada no se cambia: queda como se aceptó.
create or replace function public.note_job_arrival_v1(p_job_id uuid, p_bike_id uuid, p_marks text[], p_stays text[])
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_job public.mechanic_jobs := public.job_for_staff_internal(p_job_id);
  v_marks text[];
  v_stays text[];
begin
  if p_bike_id is not null and not exists (
       select 1 from public.mechanic_job_bikes job_bike
        where job_bike.tenant_id = v_job.tenant_id and job_bike.job_id = v_job.id and job_bike.bike_id = p_bike_id) then
    raise exception 'job_reception_not_found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.mechanic_job_reception_acceptances acceptance
              where acceptance.tenant_id = v_job.tenant_id and acceptance.job_id = v_job.id) then
    raise exception 'job_reception_already_accepted' using errcode = '55000';
  end if;
  select coalesce(array_agg(said.text order by said.ord), '{}') into v_marks
    from (select min(raw.ord) as ord, one.text from unnest(p_marks) with ordinality raw(value, ord)
           cross join lateral (select left(btrim(regexp_replace(coalesce(raw.value, ''), '\s+', ' ', 'g')), 60) as text) one
           where one.text <> '' group by one.text order by 1 limit 8) said;
  select coalesce(array_agg(said.text order by said.ord), '{}') into v_stays
    from (select min(raw.ord) as ord, one.text from unnest(p_stays) with ordinality raw(value, ord)
           cross join lateral (select left(btrim(regexp_replace(coalesce(raw.value, ''), '\s+', ' ', 'g')), 60) as text) one
           where one.text <> '' group by one.text order by 1 limit 12) said;
  insert into public.mechanic_job_arrivals as arrival (tenant_id, job_id, bike_id, marks, stays, noted_by)
  values (v_job.tenant_id, v_job.id, p_bike_id, v_marks, v_stays, auth.uid())
  on conflict (job_id, coalesce(bike_id, '00000000-0000-0000-0000-000000000000'::uuid)) do update
    set marks = excluded.marks, stays = excluded.stays, noted_by = excluded.noted_by, noted_at = clock_timestamp();
  return public.open_job_reception_v1(p_job_id);
end;
$function$;

-- La firma en el celular o en el computador del taller, sobre la versión que se mostró.
create or replace function public.sign_job_reception_v1(p_document_id uuid, p_content_hash text, p_signature jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_document public.mechanic_job_reception_documents%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_signature jsonb := public.hand_signature_internal(p_signature);
begin
  select * into v_document from public.mechanic_job_reception_documents document where document.id = p_document_id;
  v_job := public.job_for_staff_internal(v_document.job_id);
  if v_signature is null then
    raise exception 'job_reception_signature_invalid' using errcode = '22023';
  end if;
  if v_document.content_hash is distinct from p_content_hash then
    raise exception 'job_reception_changed' using errcode = '55000';
  end if;
  perform public.accept_job_reception_internal(
    p_document_id => v_document.id, p_method => 'signature', p_accepted_at => clock_timestamp(),
    p_signature => v_signature, p_taken_by => auth.uid());
  perform public.job_reception_send_copy_internal(v_document.id);
  return public.job_reception_state_internal(v_job);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. El retiro sin costo y el bodegaje
-- ---------------------------------------------------------------------------

-- El último día sin costo. Si cae con el taller cerrado, el siguiente abierto.
create or replace function public.job_pickup_free_until_internal(p_tenant_id uuid, p_told_at timestamptz, p_free_days integer)
returns date
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select coalesce(
    (select min(period.open_day)
       from public.workshop_open_periods_internal(p_tenant_id, day.free_until, day.free_until + 14) period),
    day.free_until)
    from (select (p_told_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date + p_free_days as free_until) day;
$function$;

-- El bodegaje de un trabajo a la fecha. Nulo sin condiciones aceptadas o sin el aviso de que
-- está lista: a quien no aceptó no le corre. Es una cifra para que alguien decida; nada la
-- cobra (`docs/architecture/documentos-para-el-cliente.md`).
create or replace function public.job_storage_internal(p_job public.mechanic_jobs, p_at timestamptz)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'ready_told_at', told.at,
    'free_until', free.until,
    'starts_on', free.until + 1,
    'days', counted.days,
    'daily_amount', terms.daily,
    'cap_amount', terms.cap,
    'amount', case when terms.cap > 0 then least(counted.days * terms.daily, terms.cap) else counted.days * terms.daily end,
    'capped', terms.cap > 0 and counted.days * terms.daily >= terms.cap and counted.days > 0,
    'warned_at', (
      select notice.sent_at from public.workshop_customer_notices notice
       where notice.tenant_id = p_job.tenant_id and notice.job_id = p_job.id
         and notice.kind = 'storage_notice' and notice.state = 'sent'
       order by notice.sent_at desc limit 1))
    from (
      select (document.document #>> '{terms,free_days}')::integer as free_days,
             (document.document #>> '{terms,daily_amount}')::integer as daily,
             (document.document #>> '{terms,cap_amount}')::integer as cap
        from public.mechanic_job_reception_documents document
       where document.tenant_id = p_job.tenant_id and document.job_id = p_job.id
         and exists (select 1 from public.mechanic_job_reception_acceptances acceptance where acceptance.document_id = document.id)
       order by document.version desc
       limit 1) terms
    cross join lateral (
      select min(notice.sent_at) as at
        from public.workshop_customer_notices notice
       where notice.tenant_id = p_job.tenant_id and notice.job_id = p_job.id
         and notice.kind = 'ready' and notice.state = 'sent') told
    cross join lateral (select public.job_pickup_free_until_internal(p_job.tenant_id, told.at, terms.free_days) as until) free
    cross join lateral (
      select greatest((p_at at time zone public.workshop_time_zone_internal(p_job.tenant_id))::date - free.until, 0) as days) counted
   where told.at is not null and terms.daily > 0;
$function$;

-- El de un trabajo, para la pantalla de la entrega: hasta hoy, o hasta que se la llevaron.
create or replace function public.job_storage_v1(p_job_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_job public.mechanic_jobs := public.job_for_staff_internal(p_job_id);
begin
  return public.job_storage_internal(v_job, coalesce((
    select min(delivery.occurred_at) from public.mechanic_job_standing_deliveries delivery
     where delivery.tenant_id = v_job.tenant_id and delivery.job_id = v_job.id and delivery.event_kind = 'delivered'),
    clock_timestamp()));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 7. Por WhatsApp
-- ---------------------------------------------------------------------------

alter table public.workshop_customer_notices drop constraint workshop_customer_notices_kind;
alter table public.workshop_customer_notices add constraint workshop_customer_notices_kind check (kind = any (array[
  'received', 'quote_ready', 'ready', 'delivered', 'released', 'quote_reminder', 'pickup_reminder',
  'change_approval', 'change_notice', 'maintenance_reminder', 'part_ordered', 'part_late',
  -- La copia firmada, cuando el mensaje de la recepción ya había salido; y el aviso antes del bodegaje.
  'reception_copy', 'storage_notice'])) not valid;
alter table public.workshop_customer_notices validate constraint workshop_customer_notices_kind;

-- El código de un solo uso también dibuja una versión de la recepción. La copia que contesta
-- un toque no cuelga de ningún aviso.
alter table public.workshop_notice_document_tokens add column reception_document_id uuid
  references public.mechanic_job_reception_documents(id) on delete cascade;
alter table public.workshop_notice_document_tokens alter column notice_id drop not null;
alter table public.workshop_notice_document_tokens drop constraint workshop_notice_document_tokens_kind;
alter table public.workshop_notice_document_tokens add constraint workshop_notice_document_tokens_kind check (
  (kind in ('quote', 'delivery') and notice_id is not null) or (kind = 'reception' and reception_document_id is not null));

create or replace function public.job_reception_document_token_internal(p_document public.mechanic_job_reception_documents, p_notice_id uuid)
returns text
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_raw text := rtrim(translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/', '-_'), '=');
begin
  insert into public.workshop_notice_document_tokens (
    tenant_id, notice_id, job_id, kind, token_sha256, expires_at, reception_document_id
  ) values (
    p_document.tenant_id, p_notice_id, p_document.job_id, 'reception',
    encode(extensions.digest(convert_to(v_raw, 'UTF8'), 'sha256'), 'hex'),
    clock_timestamp() + interval '2 days', p_document.id);
  return v_raw;
end;
$function$;

-- La recepción que el cliente todavía no acepta: va en el presupuesto, que es la segunda
-- oportunidad.
create or replace function public.job_reception_waiting_internal(p_job public.mechanic_jobs)
returns public.mechanic_job_reception_documents
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select document.*
    from public.mechanic_job_reception_documents document
   where document.tenant_id = p_job.tenant_id
     and document.job_id = p_job.id
     and public.job_reception_applies_internal(p_job)
     and not exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                      where acceptance.tenant_id = p_job.tenant_id and acceptance.job_id = p_job.id)
   order by document.version desc
   limit 1;
$function$;

-- El PDF que salió, guardado por whatsapp-send en `customer-papers`.
create or replace function public.job_reception_file_kept_v1(
  p_tenant_id uuid, p_document_id uuid, p_accepted boolean, p_storage_path text, p_sha256 text, p_size_bytes integer
) returns boolean
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  insert into public.mechanic_job_reception_files (tenant_id, job_id, document_id, accepted, storage_path, sha256, size_bytes)
  select document.tenant_id, document.job_id, document.id, p_accepted, p_storage_path, p_sha256, p_size_bytes
    from public.mechanic_job_reception_documents document
   where document.id = p_document_id and document.tenant_id = p_tenant_id
     and split_part(p_storage_path, '/', 1) = document.tenant_id::text
  on conflict (storage_path) do nothing;
  return found;
end;
$function$;

-- La copia con la aceptación puesta, dentro de las 24 horas que abre el toque del cliente.
create or replace function public.job_reception_reply_copy_internal(
  p_conversation_id uuid, p_customer_id uuid, p_phone text, p_document_id uuid, p_caption text, p_key text
) returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_document public.mechanic_job_reception_documents%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_actor uuid;
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
  v_result jsonb;
begin
  select * into v_document from public.mechanic_job_reception_documents document where document.id = p_document_id;
  select * into v_job from public.mechanic_jobs job where job.id = v_document.job_id and job.tenant_id = v_document.tenant_id;
  select * into v_customer from public.customers customer where customer.id = p_customer_id and customer.tenant_id = v_document.tenant_id;
  v_actor := public.workshop_notice_actor_internal(v_document.tenant_id, null, v_job.created_by);
  if v_job.id is null or v_customer.id is null or v_actor is null then
    return null;
  end if;
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_actor, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_actor::text, true);
    v_result := public.enqueue_whatsapp_message_v1(jsonb_build_object(
      'conversationId', p_conversation_id,
      'phoneNumber', p_phone,
      'contactName', v_customer.name,
      'customerId', v_customer.id,
      'contextType', 'job',
      'contextId', v_job.id,
      'type', 'document',
      'caption', p_caption,
      'documentFilename', 'Recepción ' || coalesce(nullif(btrim(v_job.job_number), ''), 'de taller') || ', aceptada.pdf',
      'templateDocumentToken', public.job_reception_document_token_internal(v_document, null),
      'metadata', jsonb_build_object(
        'source', 'workshop_card_reply',
        'client_message_id', p_key,
        'card_reply_kind', 'reception_accepted',
        'reception_document_id', v_document.id,
        'job_id', v_job.id)));
    perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    return nullif(v_result->>'message_id', '')::uuid;
  exception when others then
    -- La copia nunca deshace el sí que la pidió.
    raise warning 'job_reception_reply_copy_internal(%): %', p_document_id, sqlerrm;
    return null;
  end;
end;
$function$;

-- La copia de una firma hecha en el taller va por el mensaje de la recepción si todavía no
-- sale (se adelanta), y si ya salió, en uno propio.
create or replace function public.job_reception_send_copy_internal(p_document_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_document public.mechanic_job_reception_documents%rowtype;
  v_notice public.workshop_customer_notices%rowtype;
  v_now timestamptz := clock_timestamp();
begin
  select * into v_document from public.mechanic_job_reception_documents document where document.id = p_document_id;
  if v_document.id is null then
    return;
  end if;
  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.tenant_id = v_document.tenant_id and notice.job_id = v_document.job_id
     and notice.kind = 'received' and notice.channel = 'whatsapp'
   for update;
  if not found then
    -- Se arma solo a los dos minutos de creado el trabajo, y ya encuentra la firma.
    return;
  end if;
  if v_notice.state = 'pending' then
    update public.workshop_customer_notices
       set available_at = least(available_at, v_now), updated_at = v_now
     where id = v_notice.id;
    return;
  end if;
  if v_notice.recipient is null then
    return;
  end if;
  insert into public.workshop_customer_notices (
    tenant_id, job_id, customer_id, kind, channel, source_id, source_at, actor_id, recipient, state,
    available_at, expires_at, requested_by, requested_at
  ) values (
    v_document.tenant_id, v_document.job_id, v_notice.customer_id, 'reception_copy', 'whatsapp', v_document.id, v_now,
    coalesce(auth.uid(), v_notice.actor_id), v_notice.recipient, 'pending',
    v_now, v_now + interval '24 hours', auth.uid(), v_now)
  on conflict on constraint workshop_customer_notices_once do nothing;
end;
$function$;

-- «Enviar por WhatsApp» desde el paso de la firma o desde el trabajo.
create or replace function public.send_job_reception_v1(p_job_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_job public.mechanic_jobs := public.job_for_staff_internal(p_job_id);
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_phone text;
  v_notice public.workshop_customer_notices%rowtype;
  v_state text;
begin
  if not public.job_reception_applies_internal(v_job) then
    return public.job_reception_state_internal(v_job) || jsonb_build_object('sent', false, 'reason', 'not_applicable');
  end if;
  select public.normalize_whatsapp_phone(customer.phone) into v_phone
    from public.customers customer where customer.id = v_job.customer_id and customer.tenant_id = v_job.tenant_id;
  if v_phone is null or v_phone !~ '^569[0-9]{8}$' then
    return public.job_reception_state_internal(v_job) || jsonb_build_object('sent', false, 'reason', 'no_mobile');
  end if;
  perform public.job_reception_current_internal(v_job, v_actor);

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.tenant_id = v_job.tenant_id and notice.job_id = v_job.id
     and notice.kind = 'received' and notice.channel = 'whatsapp'
   for update;
  if found then
    -- Dos toques seguidos son uno.
    if v_notice.state = 'sent' and v_notice.sent_at > v_now - interval '2 minutes' then
      return public.job_reception_state_internal(v_job) || jsonb_build_object('sent', true);
    end if;
    update public.workshop_customer_notices
       set state = 'pending', reason = null, sent_at = null, message_id = null, provider_message_id = null,
           lease_owner = null, lease_until = null, customer_id = v_job.customer_id, recipient = v_phone,
           actor_id = v_actor, requested_by = v_actor, requested_at = v_now, source_at = v_now,
           available_at = v_now, expires_at = v_now + interval '24 hours', updated_at = v_now
     where id = v_notice.id;
  else
    insert into public.workshop_customer_notices (
      tenant_id, job_id, customer_id, kind, channel, source_id, source_at, actor_id, recipient, state,
      available_at, expires_at, requested_by, requested_at
    ) values (
      v_job.tenant_id, v_job.id, v_job.customer_id, 'received', 'whatsapp', gen_random_uuid(), v_now, v_actor, v_phone,
      'pending', v_now, v_now + interval '24 hours', v_actor, v_now)
    returning * into v_notice;
  end if;
  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);
  return public.job_reception_state_internal(v_job) || jsonb_build_object(
    'sent', v_state = 'sent',
    'reason', case when v_state = 'sent' then null
                   when v_state = 'pending' then 'waiting_template'
                   else (select notice.reason from public.workshop_customer_notices notice where notice.id = v_notice.id) end);
end;
$function$;


-- ---------------------------------------------------------------------------
-- 8. Lo que ya existía y ahora sabe de la recepción
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.workshop_notice_document_v1(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_hash text;
  v_row public.workshop_notice_document_tokens%rowtype;
  v_order_token public.supplier_order_document_tokens%rowtype;
  v_notice public.workshop_customer_notices%rowtype;
  v_document_id uuid;
  v_quote jsonb;
  v_order jsonb;
  v_job public.mechanic_jobs%rowtype;
  v_reception public.mechanic_job_reception_documents%rowtype;
begin
  if coalesce(p_token, '') !~ '^[A-Za-z0-9_-]{43}$' then
    return null;
  end if;
  v_hash := encode(extensions.digest(convert_to(p_token, 'UTF8'), 'sha256'), 'hex');

  select * into v_row
    from public.workshop_notice_document_tokens token
   where token.token_sha256 = v_hash
   for update;
  if not found then
    -- El pedido de la mañana a un proveedor.
    select * into v_order_token
      from public.supplier_order_document_tokens token
     where token.token_sha256 = v_hash
     for update;
    if not found or v_order_token.expires_at <= clock_timestamp() or v_order_token.reads >= 10 then
      return null;
    end if;
    update public.supplier_order_document_tokens
       set reads = reads + 1, last_read_at = clock_timestamp()
     where id = v_order_token.id;
    v_order := public.purchase_order_document_projection_internal(
      v_order_token.purchase_invoice_id, v_order_token.tenant_id, v_order_token.created_at);
    if v_order is null or jsonb_array_length(v_order -> 'lines') = 0 then
      return null;
    end if;
    return jsonb_build_object('kind', 'supplier_order', 'document', v_order);
  end if;

  if v_row.expires_at <= clock_timestamp() or v_row.reads >= 10 then
    return null;
  end if;
  update public.workshop_notice_document_tokens
     set reads = reads + 1, last_read_at = clock_timestamp()
   where id = v_row.id;

  if v_row.kind = 'delivery' then
    select document.id into v_document_id
      from public.mechanic_job_standing_delivery_documents document
     where document.tenant_id = v_row.tenant_id
       and document.job_id = v_row.job_id;
    if v_document_id is null then
      return null;
    end if;
    return jsonb_build_object(
      'kind', 'delivery',
      'document', public.job_delivery_document_projection_internal(v_document_id));
  end if;

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = v_row.notice_id
     and notice.tenant_id = v_row.tenant_id;
  if v_row.kind = 'reception' then
    select * into v_reception
      from public.mechanic_job_reception_documents document
     where document.id = v_row.reception_document_id and document.tenant_id = v_row.tenant_id;
    return jsonb_build_object(
      'kind', 'reception',
      'document', public.job_reception_json_internal(v_reception,
        -- El botón con que este aviso se acepta, para que el PDF lo nombre.
        case when v_notice.template_name = 'taller_recepcion_pdf_v1' then 'Acepto las condiciones' end));
  end if;
  select * into v_job from public.mechanic_jobs job where job.id = v_row.job_id and job.tenant_id = v_row.tenant_id;
  v_reception := public.job_reception_waiting_internal(v_job);
  v_quote := public.job_quote_document_projection_internal(v_row.job_id, v_row.tenant_id);
  if v_quote is null then
    return null;
  end if;
  return jsonb_build_object(
    'kind', 'quote',
    'document', v_quote || jsonb_build_object(
      -- El texto de la ficha y el lugar de cada línea son para comparar versiones.
      'lines', (select jsonb_agg(line.value - 'catalog_name' - 'position' order by line.ordinality)
                  from jsonb_array_elements(v_quote->'lines') with ordinality line),
      'issued_at', coalesce(v_notice.source_at, v_row.created_at),
      -- El botón con que este aviso se aprueba, para que el PDF lo nombre.
      'approve_button', case
        when v_notice.template_name in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4')
          then 'Revisar y aprobar'
        when v_notice.template_name in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2')
          then 'Aprobar presupuesto'
      end)
      -- La segunda oportunidad de aceptar las condiciones con que dejó la bici.
      || case when v_reception.id is null then '{}'::jsonb else jsonb_build_object('reception', jsonb_build_object(
           'steps', v_reception.document->'steps', 'conditions', v_reception.document->'conditions')) end);
end;
$function$;

CREATE OR REPLACE FUNCTION public.job_sheet_piece_reason_internal(p_piece text, p_seen jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  with read as (
    select case when p_seen->>'pad_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'pad_wear_percent')::numeric end as pads,
           case when p_seen->>'rotor_thickness_mm' ~ '^[0-9.]+$' then (p_seen->>'rotor_thickness_mm')::numeric end as rotor,
           case when p_seen->>'chain_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'chain_wear_percent')::numeric end as chain,
           case when jsonb_typeof(p_seen->'symptom_keys') = 'array' then p_seen->'symptom_keys' else '[]'::jsonb end as signs,
           coalesce(p_seen->>'hub_bearing_condition', p_seen->>'headset_bearing_condition', p_seen->>'bearing_condition') as bearing,
           coalesce(p_seen->>'headset_noise_status', p_seen->>'noise_status') as noise
  ), seen as (
    -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
    select case when read.pads <= 1 then read.pads * 100 else read.pads end as pads,
           read.rotor,
           case when read.chain <= 1 then read.chain * 100 else read.chain end as chain,
           read.signs, read.bearing, read.noise
      from read
  )
  select case p_piece
    when 'pads' then case
      when seen.pads >= 75 then 'Cambio urgente'
      when p_seen->>'pad_contamination_status' = 'replace' then 'Para cambiar'
      when seen.pads >= 60 then 'Gastadas'
      when p_seen->>'pad_contamination_status' = 'contaminated' then 'Contaminadas' end
    when 'rotor' then case
      when p_seen->>'rotor_trueness_status' = 'replace' or p_seen->>'rotor_contamination_status' = 'replace' then 'Para cambiar'
      -- El espesor sí se mide.
      when seen.rotor between 0.5 and 1.55 then 'Delgado, ' || replace(seen.rotor::text, '.', ',') || ' mm'
      when p_seen->>'rotor_trueness_status' in ('attention', 'misaligned') then 'Desviado'
      when p_seen->>'rotor_contamination_status' = 'contaminated' then 'Contaminado' end
    when 'brake' then case
      when seen.signs ? 'low_power' then 'Frena poco'
      when seen.signs ? 'spongy_lever' then 'Manilla esponjosa'
      when seen.signs ? 'intermittent' then 'Frena a ratos'
      when seen.signs ? 'rubbing' then 'Roza'
      when seen.signs ? 'vibration' then 'Vibra'
      when seen.signs ? 'noise' then 'Suena' end
    when 'bearing' then case
      when seen.bearing = 'replace' then 'Para cambiar'
      when seen.bearing = 'play' then 'Con juego'
      when seen.bearing = 'rough' then 'Gira áspero'
      when seen.bearing = 'service' then 'Pide mantención'
      when seen.noise in ('creaking', 'clicking', 'knocking', 'service') then 'Suena' end
    when 'wheel' then case
      when p_seen->>'rim_condition' = 'cracked' then 'Llanta trizada'
      when p_seen->>'rim_condition' = 'replace' then 'Llanta para cambiar'
      when p_seen->>'rim_condition' = 'bent' then 'Llanta doblada'
      when p_seen->>'spoke_condition' = 'broken' then 'Rayo cortado'
      when p_seen->>'spoke_condition' = 'loose' then 'Rayos sueltos'
      when p_seen->>'spoke_condition' = 'uneven' then 'Descentrada' end
    when 'tire' then case p_seen->>'tire_condition'
      when 'replace' then 'Para cambiar' when 'damaged' then 'Dañado' when 'worn' then 'Gastado' end
    when 'tube' then case when p_seen->>'tube_condition' = 'flat' then 'Pinchada' end
    when 'chain' then case when seen.chain >= 75 then 'Muy gastada' when seen.chain >= 50 then 'Gastada' when seen.chain is not null then null
      when p_seen->>'chain_wear_band' = 'over_75' then 'Muy gastada' when p_seen->>'chain_wear_band' = '50_to_75' then 'Gastada' end
    when 'sprockets' then case p_seen->>'cassette_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'chainrings' then case p_seen->>'chainring_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'derailleur' then case p_seen->>'rear_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end
    when 'front_derailleur' then case p_seen->>'front_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end
    when 'shifter' then case p_seen->>'shifter_condition' when 'replace' then 'Para cambiar' when 'sticky' then 'Pegado' end
    when 'cables' then case
      when p_seen->>'cable_condition' = 'frayed' then 'Piola deshilachada'
      when p_seen->>'cable_condition' = 'replace' then 'Piolas para cambiar'
      when p_seen->>'cable_condition' = 'housing_damaged' then 'Funda dañada'
      when p_seen->>'cable_condition' = 'corroded' then 'Piola oxidada'
      when p_seen->>'rear_derailleur_condition' = 'bent' then 'Cambio trasero doblado'
      when p_seen->>'cable_condition' = 'high_friction' then 'Piola dura' end
    when 'dirt' then case p_seen->>'chain_lubrication_status'
      when 'contaminated' then 'Transmisión sucia' when 'dirty' then 'Transmisión sucia' when 'dry' then 'Transmisión seca' end
    when 'fork' then case p_seen->>'fork_condition'
      when 'replace' then 'Para cambiar' when 'leaking' then 'Con fuga' when 'play' then 'Con juego'
      when 'sticky' then 'Pegada' when 'rough' then 'Áspera' when 'service' then 'Pide mantención' end
  end
  from seen
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_phase_facts_internal(p_tenant_id uuid, p_job_ids uuid[])
 RETURNS TABLE(job_id uuid, facts jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select
    job.id,
    jsonb_strip_nulls(jsonb_build_object(
      'workflow_kind', job.workflow_kind,
      'intake_kind', job.intake_kind,
      'quotation_status', job.quotation_status,
      'covered_warranty', case
        when job.workflow_kind = 'warranty'
         and coalesce(job.warranty_outcome, '') = 'covered' then true end,
      'received_at', coalesce(job.arrival_date, job.created_at),
      'diagnosed_at', moves.diagnosed_at,
      'queued_at', moves.queued_at,
      'started_at', moves.started_at,
      'finished_at', moves.finished_at,
      'delivered_at', moves.delivered_at,
      'quote_version', version.number,
      -- La recepción que se le entregó y si la aceptó (20261224020000). Sin documento, pero de
      -- las que lo llevan, va vacía: también está por aceptar.
      'reception', case when reception.id is not null then jsonb_strip_nulls(jsonb_build_object(
          'id', reception.id, 'version', reception.version, 'at', reception.created_at,
          'accepted_at', reception.accepted_at, 'method', reception.method))
        when asked.reception and public.job_reception_applies_internal(job) then '{}'::jsonb end,
      'storage', case when reception.accepted_at is not null and moves.finished_at is not null
        then public.job_storage_internal(job, coalesce(moves.delivered_at, clock_timestamp())) end,
      'approval', case when approval.id is not null then jsonb_build_object(
        'id', approval.id,
        'channel', approval.channel,
        'at', approval.approved_at) end,
      'invoice', case when invoice.id is not null then jsonb_strip_nulls(jsonb_build_object(
        'number', invoice.invoice_number,
        'status', lower(invoice.status),
        'total', invoice.total,
        'paid', invoice.paid_amount,
        'paid_at', payment.at)) end))
  from public.mechanic_jobs job
  cross join (
    -- Apagada, no se mira trabajo por trabajo.
    select exists (
      select 1 from public.company_settings setting
       where setting.tenant_id = p_tenant_id and setting.key = 'workshop_reception_mode'
         and lower(btrim(coalesce(setting.value, ''))) not in ('', 'off')) as reception
  ) asked
  left join lateral (
    select document.id, document.version, document.created_at, said.accepted_at, said.method
      from public.mechanic_job_reception_documents document
      left join lateral (
        select acceptance.accepted_at, acceptance.method
          from public.mechanic_job_reception_acceptances acceptance
         where acceptance.document_id = document.id
         order by acceptance.accepted_at
         limit 1) said on true
     where document.tenant_id = job.tenant_id
       and document.job_id = job.id
     order by (said.accepted_at is not null) desc, document.version desc
     limit 1
  ) reception on true
  left join lateral (
    select
      min(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'DIAGNOSTICO') as diagnosed_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'COMENZAR') as queued_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'EN_CURSO') as started_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'FINALIZADO') as finished_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'ENTREGADO') as delivered_at
    from public.mechanic_job_standing_moves t
    where t.tenant_id = job.tenant_id
      and t.job_id = job.id
  ) moves on true
  left join lateral (
    select a.id, a.channel, a.approved_at
    from public.mechanic_job_approvals a
    where a.tenant_id = job.tenant_id
      and a.job_id = job.id
      and a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ) approval on true
  left join lateral (
    select max(v.version) as number
    from public.mechanic_job_quote_versions v
    where v.tenant_id = job.tenant_id
      and v.job_id = job.id
      and v.last_sent_at is not null
  ) version on true
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
   and lower(coalesce(invoice.status, '')) not in ('cancelled', 'cancelado')
  left join lateral (
    select max(coalesce(p.date::timestamptz, p.created_at)) as at
    from public.sales_payments p
    where p.tenant_id = job.tenant_id
      and p.invoice_id = invoice.id
      and p.deleted_at is null
  ) payment on true
  where job.tenant_id = p_tenant_id
    and job.id = any (p_job_ids)
    and job.deleted_at is null;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_template_v2_internal(p_tenant_id uuid, p_kind text, p_intake_kind text, p_document_ready boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_choices text[] := case p_kind
    when 'received' then array['taller_recibida_v3', 'taller_recibida_v2', 'taller_recibida_v1']
    when 'quote_ready' then array['taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1',
                                  'taller_presupuesto_v2', 'taller_presupuesto_v1',
                                  'seguimiento_presupuesto_bicicleta']
    when 'ready' then array['taller_lista_v4', 'taller_lista_v3', 'taller_lista_v2',
                            'taller_lista_v1', 'bicicleta_lista_retiro']
    when 'delivered' then array['taller_entregada_pdf_v2', 'taller_entregada_pdf_v1',
                                'taller_entregada_v2', 'taller_entregada_v1']
    when 'released' then array['taller_puede_retirar_v1']
    when 'quote_reminder' then array['taller_presupuesto_recordatorio_v1']
    when 'pickup_reminder' then array['taller_retiro_recordatorio_v1']
    when 'change_approval' then array['taller_cambio_aprobacion_v1']
    when 'change_notice' then array['taller_cambio_aviso_v1']
    when 'maintenance_reminder' then array['taller_mantencion_v1']
    when 'part_ordered' then array['taller_repuesto_pedido_v1']
    when 'part_late' then array['taller_repuesto_atraso_v1']
    when 'reception_copy' then array['taller_recepcion_firmada_v1']
    when 'storage_notice' then array['taller_bodegaje_aviso_v1']
  end;
  v_name text;
begin
  foreach v_name in array coalesce(v_choices, array[]::text[])
  loop
    -- El PDF, sólo cuando el trabajo puede llevarlo.
    continue when v_name in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                             'taller_entregada_pdf_v1', 'taller_entregada_pdf_v2')
      and p_document_ready is not true;
    -- El mapa necesita el punto del taller.
    continue when v_name in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4',
                             'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1')
      and public.workshop_notice_location_internal(p_tenant_id) is null;
    -- «tu bicicleta está lista»: sólo cuando lo que dejó es una bici.
    continue when v_name = 'bicicleta_lista_retiro'
      and coalesce(p_intake_kind, 'bike') = 'component';
    if public.workshop_notice_template_usable_internal(p_tenant_id, v_name) then
      return v_name;
    end if;
  end loop;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_stale_reason_internal(p_kind text, p_job mechanic_jobs)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_status text := upper(btrim(coalesce(p_job.status, '')));
  v_completion boolean := false;
  v_delivery boolean := false;
begin
  if p_job.id is null or p_job.deleted_at is not null then
    return 'job_deleted';
  end if;
  select coalesce(status.triggers_completion, false), coalesce(status.triggers_delivery, false)
    into v_completion, v_delivery
    from public.job_statuses status
   where status.id = p_job.status_id
     and status.tenant_id = p_job.tenant_id;
  v_completion := public.workshop_notice_ready_status_internal(
    p_job.tenant_id, p_job.status_id, v_status, null, v_completion);
  v_delivery := coalesce(v_delivery, false) or v_status = 'ENTREGADO';

  if p_kind in ('received', 'reception_copy') then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'quote_ready' then
    -- Un trabajo en `quotation` decide su presupuesto en `quotation_status`;
    -- `approved_by_customer` se marca recién al pasar a `service`.
    if v_status <> 'ESPERANDO_APROBACION'
       or p_job.approved_by_customer is true
       or coalesce(p_job.quotation_status, '') in ('approved', 'rejected', 'expired') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'ready' then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'already_delivered';
    end if;
    if not v_completion then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'delivered' then
    if not v_delivery then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'released' then
    -- «Puede retirarla» (B6.1): mientras siga en Retiro sin servicio.
    if v_delivery then
      return 'already_delivered';
    end if;
    if v_status <> 'RETIRO_SIN_SERVICIO' then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'quote_reminder' then
    -- El presupuesto sigue por decidir y el trabajo no entró al taller: uno
    -- que ya se está trabajando tiene su sí, aunque no esté anotado.
    if p_job.approved_by_customer is true
       or coalesce(p_job.quotation_status, '') in ('approved', 'rejected', 'expired')
       or p_job.quotation_valid_until < clock_timestamp()
       or v_delivery
       or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO')
       or coalesce((
            select status.stage
              from public.job_statuses status
             where status.id = p_job.status_id
               and status.tenant_id = p_job.tenant_id
          ), '') not in ('recepcion', 'con_cliente') then
      return 'job_moved_on';
    end if;
  elsif p_kind in ('change_approval', 'change_notice') then
    -- Un cambio se pide o se cuenta mientras la bici sigue en el taller o
    -- esperando el retiro.
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'job_moved_on';
    end if;
  elsif p_kind in ('pickup_reminder', 'storage_notice') then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'already_delivered';
    end if;
    if not v_completion then
      return 'job_moved_on';
    end if;
  elsif p_kind in ('part_ordered', 'part_late') then
    -- Llegó, se lo dijo una persona o ya no tiene fecha: no hay nada que decir.
    if not exists (select 1 from public.job_parts_tell_due_internal(p_job.tenant_id, clock_timestamp(), p_job.id) due where due.kind = p_kind) then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'maintenance_reminder' then
    -- El aviso que pidió: si la bicicleta ya volvió, no hay nada que avisar.
    if public.bike_in_workshop_internal(p_job.tenant_id, p_job.bike_id) then
      return 'bike_in_workshop';
    end if;
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_dispatch_whatsapp_internal(p_notice_id uuid, p_now timestamp with time zone, p_in_hours boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_reason text;
  v_template text;
  v_actor uuid;
  v_channel uuid;
  v_link text;
  v_code text;
  v_location jsonb;
  v_hours text;
  v_name text;
  v_greeting text;
  v_item text;
  v_number text;
  v_until text;
  v_params text[];
  v_caption text;
  v_components jsonb;
  v_binding jsonb;
  v_conversation uuid;
  v_result jsonb;
  v_message uuid;
  v_document_ready boolean := false;
  v_document_token text;
  v_total numeric;
  v_amount text;
  v_request jsonb;
  v_session_claims text;
  v_session_sub text;
  v_change_text text;
  v_change_amount text;
  v_ask_on date;
  v_part_on date;
  v_part_said text;
  v_reception public.mechanic_job_reception_documents%rowtype;
  v_signed boolean;
  v_free_until date;
  v_storage jsonb;
begin
  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = p_notice_id
     and notice.channel = 'whatsapp'
     and notice.state = 'pending'
   for update skip locked;
  if not found then
    return null;
  end if;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = v_notice.job_id and job.tenant_id = v_notice.tenant_id;
  v_reason := public.workshop_notice_stale_reason_internal(v_notice.kind, v_job);
  -- Un recordatorio se calla si el cliente escribió o dejó de recibir
  -- avisos después de armarlo (B6.2).
  if v_reason is null and v_notice.kind in ('quote_reminder', 'pickup_reminder', 'storage_notice') then
    v_reason := public.workshop_notice_reminder_hold_internal(
      v_notice.tenant_id, v_notice.kind, v_notice.source_id, p_now);
  end if;
  -- «Enviar presupuesto» (2026-12-03): lo pidió una persona, así que no
  -- depende de que el trabajo esté en «Esperando aprobación». Sí de que el
  -- presupuesto siga por decidir.
  if v_reason = 'job_moved_on' and v_notice.kind = 'quote_ready'
     and v_notice.requested_at is not null
     and v_job.approved_by_customer is not true
     and coalesce(v_job.quotation_status, '') not in ('approved', 'rejected', 'expired') then
    v_reason := null;
  end if;
  if v_reason is null then
    v_document_ready := public.workshop_notice_document_ready_internal(v_notice.kind, v_job);
    v_template := public.workshop_notice_template_v2_internal(
      v_notice.tenant_id, v_notice.kind, v_job.intake_kind, v_document_ready);
    -- El presupuesto en dos toques (2026-12-02), sólo donde está encendido
    -- y una vez que Meta aprobó la plantilla.
    if v_template in ('taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1')
       and public.workshop_quote_review_step_internal(v_notice.tenant_id, v_notice.recipient) then
      -- La v4 dice dónde está el PDF (dueño, 2026-12-02); mientras Meta la
      -- revisa, sale la v3.
      if public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v4') then
        v_template := 'taller_presupuesto_pdf_v4';
      elsif public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v3') then
        v_template := 'taller_presupuesto_pdf_v3';
      end if;
    end if;
    -- La recepción con su PDF (20261224020000): con el botón que la acepta, o firmada si ya
    -- firmó en el taller. Mientras alguien la tiene abierta para firmar, espera unos minutos.
    if v_notice.kind = 'received' and v_template is not null
       and public.workshop_notice_documents_enabled_internal(v_notice.tenant_id)
       and public.job_reception_applies_internal(v_job) then
      select document.* into v_reception
        from public.mechanic_job_reception_documents document
       where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id
       order by document.version desc limit 1;
      v_signed := exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                           where acceptance.tenant_id = v_job.tenant_id and acceptance.job_id = v_job.id);
      if v_reception.id is not null and not v_signed and v_reception.created_by is not null
         and v_notice.requested_at is null and v_reception.created_at > p_now - interval '10 minutes' then
        update public.workshop_customer_notices
           set available_at = least(v_reception.created_at + interval '10 minutes', expires_at - interval '1 minute'),
               updated_at = clock_timestamp()
         where id = v_notice.id;
        return 'pending';
      end if;
      if public.workshop_notice_template_usable_internal(v_notice.tenant_id,
           case when v_signed then 'taller_recepcion_firmada_v1' else 'taller_recepcion_pdf_v1' end) then
        v_template := case when v_signed then 'taller_recepcion_firmada_v1' else 'taller_recepcion_pdf_v1' end;
        v_reception := public.job_reception_current_internal(v_job, v_notice.actor_id);
      else
        v_reception := null;
      end if;
    elsif v_notice.kind = 'reception_copy' and v_template is not null then
      select document.* into v_reception
        from public.mechanic_job_reception_documents document
       where document.id = v_notice.source_id and document.tenant_id = v_notice.tenant_id;
    end if;
    -- «Lista» dice hasta cuándo es sin costo a quien aceptó sus condiciones.
    if v_template = 'taller_lista_v4' then
      select public.job_pickup_free_until_internal(v_job.tenant_id, p_now, (document.document #>> '{terms,free_days}')::integer)
        into v_free_until
        from public.mechanic_job_reception_documents document
       where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id
         and (document.document #>> '{terms,daily_amount}')::integer > 0
         and exists (select 1 from public.mechanic_job_reception_acceptances acceptance where acceptance.document_id = document.id)
       order by document.version desc limit 1;
      if v_free_until is not null and public.workshop_notice_template_usable_internal(v_notice.tenant_id, 'taller_lista_v5') then
        v_template := 'taller_lista_v5';
      end if;
    end if;
    -- El comprobante le pregunta si quiere que le avisen cuando le toque la
    -- próxima mantención (20261218015000), donde está encendido.
    if v_template = 'taller_entregada_pdf_v2' then
      v_ask_on := public.maintenance_question_internal(v_notice, v_job);
      if v_ask_on is not null then
        v_template := 'taller_entregada_pdf_v3';
      end if;
    end if;
  end if;

  if v_reason is null and p_now >= v_notice.expires_at then
    v_reason := case when v_template is null then 'template_not_approved' else 'expired' end;
  end if;
  if v_reason is not null then
    update public.workshop_customer_notices
       set state = 'skipped', reason = v_reason, updated_at = clock_timestamp()
     where id = v_notice.id;
    return 'skipped';
  end if;
  -- De noche, o sin plantilla aprobada todavía: espera la siguiente pasada.
  -- Lo que pidió una persona sale a la hora que lo pide.
  if (not p_in_hours and v_notice.requested_at is null) or v_template is null then
    return 'pending';
  end if;

  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_job.tenant_id;
  v_name := nullif(btrim(coalesce(v_customer.name, '')), '');
  v_greeting := public.customer_greeting_internal(v_customer);
  v_actor := public.workshop_notice_actor_internal(v_notice.tenant_id, v_notice.actor_id, v_job.created_by);
  select channel.id into v_channel
    from public.whatsapp_channels channel
   where channel.tenant_id = v_notice.tenant_id and channel.is_active
   order by channel.created_at
   limit 1;

  v_reason := case
    when v_name is null then 'no_customer'
    when v_actor is null then 'no_actor'
    when v_channel is null then 'no_channel'
  end;

  if v_reason is null then
    v_number := coalesce(nullif(btrim(v_job.job_number), ''), 'de taller');
    v_item := public.workshop_notice_item_internal(v_job);
  end if;

  if v_reason is null and v_template in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4', 'taller_lista_v5',
                                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
    v_location := public.workshop_notice_location_internal(v_notice.tenant_id);
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
    if v_location is null then
      v_reason := 'no_store_location';
    end if;
  elsif v_reason is null and v_template = 'taller_mantencion_v1' then
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
  end if;

  if v_reason is null
     and v_template in ('taller_entregada_v1', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                        'taller_entregada_pdf_v2', 'taller_entregada_pdf_v3') then
    select public.workshop_notice_date_internal(document.service_warranty_expires_at)
      into v_until
      from public.mechanic_job_delivery_documents document
     where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id;
    if v_until is null then
      select public.workshop_notice_date_internal(event.warranty_expires_at)
        into v_until
        from public.mechanic_job_delivery_events event
       where event.id = v_notice.source_id;
    end if;
    if v_until is null then
      v_reason := 'no_warranty';
    end if;
  end if;

  -- El link o el código, al final: cada uno deja un código de cuenta nuevo,
  -- y un aviso que no sale no debe dejar códigos sueltos.
  if v_reason is null then
    if v_template in ('taller_recibida_v1', 'taller_presupuesto_v1', 'taller_lista_v1', 'taller_entregada_v1') then
      v_link := public.workshop_notice_link_internal(v_job, v_notice.kind, v_actor);
      if v_link is null then
        v_reason := 'no_store_url';
      end if;
    elsif v_template in ('taller_recibida_v2', 'taller_presupuesto_v2', 'taller_lista_v2',
                         'taller_lista_v3', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                         'taller_recibida_v3', 'taller_lista_v4', 'taller_entregada_pdf_v2',
                         'taller_lista_v5', 'taller_recepcion_firmada_v1',
                         'taller_entregada_pdf_v3',
                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
      v_code := public.workshop_notice_claim_code_internal(v_job, v_notice.kind, v_actor);
      if v_code is null then
        v_reason := 'no_customer';
      end if;
    end if;
  end if;

  -- El PDF: el código de un solo uso con que la tienda lo dibuja al enviar.
  if v_reason is null and v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                                         'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4') then
    v_total := public.workshop_notice_quote_total_internal(v_job);
    v_amount := public.workshop_notice_money_internal(v_total);
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'quote');
  elsif v_reason is null and v_template in ('taller_entregada_pdf_v1', 'taller_entregada_pdf_v2',
                                            'taller_entregada_pdf_v3') then
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'delivery');
  elsif v_reason is null and v_template in ('taller_recepcion_pdf_v1', 'taller_recepcion_firmada_v1') then
    if v_reception.id is null then
      v_reason := 'no_reception';
    else
      v_document_token := public.job_reception_document_token_internal(v_reception, v_notice.id);
    end if;
  elsif v_reason is null and v_template = 'taller_bodegaje_aviso_v1' then
    v_storage := public.job_storage_internal(v_job, p_now);
    if v_storage is null or (v_storage->>'days')::integer > 0 then
      v_reason := 'job_moved_on';
    end if;
  elsif v_reason is null and v_template = 'taller_presupuesto_recordatorio_v1' then
    -- El recordatorio no dice el monto; la tarjeta del resumen sí lo lleva.
    v_total := public.workshop_notice_quote_total_internal(v_job);
  elsif v_reason is null and v_template in ('taller_cambio_aprobacion_v1', 'taller_cambio_aviso_v1') then
    -- Lo escribió quien pidió el cambio (B3.3): qué se encontró o se hizo,
    -- y la plata que se le dijo. El total con el cambio es el que aprueba
    -- «Sí, háganlo».
    v_change_text := nullif(btrim(coalesce(v_notice.details->>'description', '')), '');
    v_total := nullif(v_notice.details->>'total', '')::numeric;
    v_change_amount := public.workshop_notice_money_internal(case
      when v_template = 'taller_cambio_aprobacion_v1'
        then nullif(v_notice.details->>'amount', '')::numeric
      else v_total
    end);
    if v_change_text is null or v_total is null or v_change_amount is null then
      v_reason := 'no_change_details';
    end if;
  end if;

  if v_reason is null then
    -- Trato humano (2026-11-08): la bici o el componente en vez del número
    -- de trabajo, y el presupuesto sin el monto, que va en el PDF.
    if v_template = 'taller_recepcion_pdf_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Revísalo con calma y, si tienes alguna duda, la vemos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_recepcion_firmada_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Arriba va tu copia del comprobante que firmaste, con el estado en que llegó y las condiciones del servicio. Te iremos contando por aquí cómo va el trabajo y, si tienes alguna duda, la vemos en este mismo chat.',
        v_greeting, v_item);
    elsif v_template = 'taller_lista_v5' then
      v_params := array[v_greeting, v_item, v_hours,
        extract(day from v_free_until)::integer || ' de ' || public.month_name_internal(v_free_until)];
      v_caption := format(
        'Hola %s, terminamos el trabajo en tu %s y ya está todo listo para el retiro. Puedes pasar %s. El retiro es sin costo hasta el %s. Si necesitas coordinarlo, avísanos por aquí.',
        v_params[1], v_params[2], v_params[3], v_params[4]);
    elsif v_template = 'taller_bodegaje_aviso_v1' then
      v_free_until := (v_storage->>'free_until')::date;
      v_params := array[v_greeting, v_item,
        'list' || public.job_item_ending_internal(v_job, v_item, (
          select count(*)::integer from public.mechanic_job_bikes job_bike
           where job_bike.tenant_id = v_job.tenant_id and job_bike.job_id = v_job.id)),
        extract(day from v_free_until)::integer || ' de ' || public.month_name_internal(v_free_until),
        extract(day from v_free_until + 1)::integer
          || case when extract(month from v_free_until + 1) <> extract(month from v_free_until)
               then ' de ' || public.month_name_internal(v_free_until + 1) else '' end,
        public.workshop_notice_money_internal((v_storage->>'daily_amount')::numeric)];
      v_caption := format(
        'Hola %s, tu %s sigue %s para el retiro. Puedes pasar sin costo hasta el %s; desde el %s se aplica el bodegaje del comprobante, %s por día. Si necesitas más tiempo, cuéntanos y lo conversamos.',
        v_params[1], v_params[2], v_params[3], v_params[4], v_params[5], v_params[6]);
    elsif v_template = 'taller_recibida_v3' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Te iremos contando por aquí cómo va el trabajo, y si te surge cualquier duda, respóndenos en este mismo chat.',
        v_greeting, v_item);
    elsif v_template = 'taller_presupuesto_pdf_v4' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, en la parte de arriba de este mensaje te dejamos el presupuesto para tu %s: %s. Al tocar el PDF verás el detalle de cada trabajo. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v3' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s: %s, con el detalle de cada trabajo en el PDF. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v2' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s en el PDF adjunto. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos. Si está todo en orden, puedes aprobarlo directamente desde este mensaje.',
        v_greeting, v_item);
    elsif v_template = 'taller_lista_v4' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, terminamos el trabajo en tu %s y ya está todo listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_puede_retirar_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, tu %s ya está disponible para el retiro en el taller. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_presupuesto_recordatorio_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te escribimos por el presupuesto de tu %s que te enviamos hace unos días y que todavía está pendiente. Si tienes dudas o quieres ajustar algo, lo conversamos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_retiro_recordatorio_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, te recordamos que el trabajo de tu %s está terminado y listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_cambio_aprobacion_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, durante el servicio de tu %s encontramos %s. Este cambio tiene un valor de %s y necesitamos tu confirmación antes de hacerlo.',
        v_greeting, v_item, v_change_text, v_change_amount);
    elsif v_template = 'taller_cambio_aviso_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, hicimos un cambio en el servicio de tu %s y te lo contamos: %s. Con esto, el total queda en %s. Si tienes alguna duda, lo conversamos por aquí.',
        v_greeting, v_item, v_change_text, v_change_amount);
    elsif v_template = 'taller_entregada_pdf_v2' then
      v_params := array[v_greeting, v_item, v_until];
      v_caption := format(
        'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.',
        v_greeting, v_item, v_until);
    elsif v_template = 'taller_entregada_pdf_v3' then
      v_params := array[v_greeting, v_item, v_until, public.month_name_internal(v_ask_on)];
      v_caption := format(
        E'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.\n\n¿Quieres que te avisemos en %s, cuando le toque la próxima mantención?',
        v_greeting, v_item, v_until, public.month_name_internal(v_ask_on));
    elsif v_template = 'taller_mantencion_v1' then
      v_params := array[v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours];
      v_caption := format(
        'Hola %s, nos pediste que te avisáramos cuando a tu %s le tocara mantención, y ya llegó la fecha. %s. Puedes traerla %s. Si prefieres otro momento, respóndenos por aquí.',
        v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours);
    elsif v_template in ('taller_repuesto_pedido_v1', 'taller_repuesto_atraso_v1') then
      -- La fecha de ahora, no la de cuando se armó el aviso.
      select due.promised_on, due.said into v_part_on, v_part_said
        from public.job_parts_tell_due_internal(v_notice.tenant_id, p_now, v_job.id) due;
      v_params := array[v_greeting, v_item, v_part_said,
        public.customer_day_internal(v_part_on, public.tenant_business_date(v_notice.tenant_id, p_now))];
      v_caption := format(case v_template
        when 'taller_repuesto_pedido_v1' then
          'Hola %s, para seguir con tu %s estamos esperando %s. Ya hicimos el pedido y llega a más tardar el %s. Apenas terminemos te avisamos por aquí.'
        else
          'Hola %s, tenemos un atraso con tu %s: seguimos esperando %s. La nueva fecha es a más tardar el %s. Disculpa la espera; apenas terminemos te avisamos por aquí.'
        end, v_params[1], v_params[2], v_params[3], v_params[4]);
      if v_part_on is null then
        v_reason := 'job_moved_on';
      end if;
    elsif v_template = 'taller_presupuesto_pdf_v1' then
      v_params := array[v_greeting, v_number, v_amount];
      v_caption := format(
        'Hola %s, te enviamos el presupuesto de tu trabajo %s por %s. ¿Lo apruebas?',
        v_greeting, v_number, v_amount);
    elsif v_template = 'taller_entregada_pdf_v1' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. Te dejamos tu comprobante; la garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v2' then
      v_params := array[v_greeting, v_item, v_number];
      v_caption := format(
        'Hola %s, recibimos tu %s. Tu número de trabajo es %s y te avisaremos por aquí cuando esté listo.',
        v_greeting, v_item, v_number);
    elsif v_template = 'taller_presupuesto_v2' then
      v_params := array[v_greeting, v_number];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Revísalo y respóndenos por aquí para aprobarlo o hacer una consulta.',
        v_greeting, v_number);
    elsif v_template = 'taller_lista_v3' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo. Puedes retirarlo %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_lista_v2' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar. Te esperamos %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_entregada_v2' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. La garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v1' then
      v_params := array[v_greeting, v_item, v_number, v_link];
      v_caption := format(
        'Hola %s, recibimos tu %s en Viñabike. Tu número de trabajo es %s y aquí puedes seguir su estado: %s Te avisaremos por este medio cuando esté listo.',
        v_greeting, v_item, v_number, v_link);
    elsif v_template = 'taller_presupuesto_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Puedes verlo aquí: %s Para aprobarlo o hacer una consulta, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_lista_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar en Viñabike. El detalle está aquí: %s Si necesitas coordinar el retiro, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_entregada_v1' then
      v_params := array[v_greeting, v_number, v_until, v_link];
      v_caption := format(
        'Hola %s, gracias por retirar tu trabajo %s. La garantía del servicio vale hasta el %s y tu comprobante está aquí: %s Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until, v_link);
    elsif v_template = 'seguimiento_presupuesto_bicicleta' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, necesitamos tu respuesta sobre un presupuesto o aprobación pendiente en %s. Responde este mensaje para continuar.',
        v_greeting, 'Viñabike');
    elsif v_template = 'bicicleta_lista_retiro' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, tu bicicleta está lista para retiro en %s. Responde este mensaje si necesitas coordinar algo.',
        v_greeting, 'Viñabike');
    end if;

    v_components := jsonb_build_array(jsonb_build_object(
      'type', 'body',
      'parameters', (
        select jsonb_agg(jsonb_build_object('type', 'text', 'text', value) order by ord)
          from unnest(v_params) with ordinality as param(value, ord)
      )));
    if v_location is not null then
      v_components := jsonb_build_array(jsonb_build_object(
        'type', 'header',
        'parameters', jsonb_build_array(jsonb_build_object(
          'type', 'location', 'location', v_location)))) || v_components;
    end if;
    if v_code is not null then
      v_components := v_components || jsonb_build_array(jsonb_build_object(
        'type', 'button',
        'sub_type', 'url',
        -- En el que pregunta, «Sí, avísame» va primero.
        'index', case when v_template = 'taller_entregada_pdf_v3' then '1' else '0' end,
        'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_code))));
    end if;
  end if;

  if v_reason is null then
    -- La sesión de quien llamó se guarda y vuelve tal como estaba.
    v_session_claims := current_setting('request.jwt.claims', true);
    v_session_sub := current_setting('request.jwt.claim.sub', true);
    begin
      -- Como quien hizo el cambio: la cola, la conversación y la bandeja
      -- aplican sus reglas de equipo y de tienda a esa persona.
      perform set_config('request.jwt.claims', jsonb_build_object(
        'sub', v_actor, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_actor::text, true);

      v_binding := public.ensure_whatsapp_conversation_binding(
        p_tenant_id => v_notice.tenant_id,
        p_channel_id => v_channel,
        p_wa_id => v_notice.recipient,
        p_phone_number => v_notice.recipient,
        p_contact_name => v_name,
        p_customer_id => v_customer.id,
        p_context_type => 'job',
        p_context_id => v_job.id,
        p_conversation_id => null);
      v_conversation := (v_binding->>'conversation_id')::uuid;

      v_request := jsonb_build_object(
        'conversationId', v_conversation,
        'phoneNumber', v_notice.recipient,
        'contactName', v_name,
        'customerId', v_customer.id,
        'contextType', 'job',
        'contextId', v_job.id,
        'type', 'template',
        'templateName', v_template,
        'templateLanguage', 'es_CL',
        'caption', v_caption,
        'templateComponents', v_components,
        'metadata', jsonb_build_object(
          'source', 'workshop_notice',
          -- Un reenvío es otro mensaje: lleva su número de intento para
          -- no chocar con la clave del anterior.
          'client_message_id', 'workshop-notice:' || v_notice.id
            || case when v_notice.attempt_count > 0
                 then ':' || v_notice.attempt_count else '' end,
          'greeting_name_source', 'contact_preference',
          'template_purpose', 'workshop_' || v_notice.kind,
          'template_name', v_template,
          'template_language', 'es_CL',
          'message_category', 'utility',
          'workshop_notice_id', v_notice.id,
          'job_id', v_job.id));
      if v_document_token is not null then
        v_request := v_request || jsonb_build_object('templateDocumentToken', v_document_token);
      end if;
      -- «Aprobar presupuesto» aprueba de verdad: whatsapp-send verifica el
      -- trabajo, pone la clave de un solo uso en la respuesta rápida y deja
      -- la tarjeta del presupuesto en la conversación
      -- (`apply_whatsapp_job_action`).
      -- En la v3, «Revisar y aprobar» pide el resumen (`review_quote`).
      -- El recordatorio del presupuesto lleva el mismo «Revisar y aprobar».
      if v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                        'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                        'taller_presupuesto_recordatorio_v1') then
        v_request := v_request || jsonb_build_object(
          'actionType', case when v_template in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                                                 'taller_presupuesto_recordatorio_v1')
            then 'review_quote' else 'approve_quote' end,
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          'amount', v_total);
      end if;
      -- «Acepto las condiciones» acepta la versión que va en este mismo mensaje.
      if v_template = 'taller_recepcion_pdf_v1' then
        v_request := v_request || jsonb_build_object(
          'actionType', 'accept_reception',
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          -- Reenviado con otra versión, el mensaje anterior sigue aceptando la suya.
          'metadata', v_request->'metadata' || jsonb_build_object('reception_document_id', v_reception.id));
      end if;
      -- «Sí, háganlo» y «No, gracias» llevan su clave (B3.3); el monto de la
      -- tarjeta es el total con el cambio, el que queda aprobado.
      if v_template = 'taller_cambio_aprobacion_v1' then
        v_request := v_request || jsonb_build_object(
          'actionType', 'approve_change',
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          'amount', v_total);
      end if;
      v_result := public.enqueue_whatsapp_message_v1(v_request);
      v_message := nullif(v_result->>'message_id', '')::uuid;
      if v_message is null then
        v_reason := 'send_not_accepted';
      end if;
    exception when others then
      v_reason := left('send_failed: ' || sqlerrm, 280);
    end;
    perform set_config('request.jwt.claims', coalesce(v_session_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_session_sub, ''), true);
  end if;

  if v_message is not null then
    update public.workshop_customer_notices
       set state = 'sent', sent_at = clock_timestamp(), template_name = v_template,
           message_id = v_message, attempt_count = attempt_count + 1,
           reason = null, updated_at = clock_timestamp(),
           -- Lo que se le preguntó, tal cual, y para cuándo: es lo que acepta
           -- al tocar «Sí, avísame».
           details = case
             -- Qué versión de la recepción llevaba: es la que acepta su botón.
             when v_reception.id is not null then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('reception_document_id', v_reception.id)
             when v_template = 'taller_lista_v5' then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('free_until', v_free_until)
             -- Para cuándo se le dijo: si cambia, se le avisa.
             when v_part_on is not null then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('promised_on', v_part_on, 'part', v_part_said)
             when v_ask_on is null then details
             else coalesce(details, '{}'::jsonb) || jsonb_build_object(
               'maintenance_on', v_ask_on, 'maintenance_question', v_caption) end
     where id = v_notice.id;
    return 'sent';
  end if;

  update public.workshop_customer_notices
     set state = case when v_reason like 'send_%' then 'failed' else 'skipped' end,
         reason = v_reason, template_name = v_template,
         attempt_count = attempt_count + 1, updated_at = clock_timestamp()
   where id = v_notice.id;
  return case when v_reason like 'send_%' then 'failed' else 'skipped' end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_reminders_due_internal(p_tenant_id uuid, p_since timestamp with time zone, p_until timestamp with time zone)
 RETURNS TABLE(tenant_id uuid, kind text, occurrence smallint, source_id uuid, job_id uuid, due_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- Los recordatorios que vencen entre [p_since] y [p_until] y todavía no
  -- tienen su fila. Un trabajo que ya siguió de largo no entra: no hay nada
  -- que recordar. Cada vez se mira sola: la de los 10 días no espera a que
  -- haya salido la de los 3. La misma lista arma los recordatorios y le dice
  -- a la pasada cuándo volver (`workshop_notices_next_due_internal`).
  with tenant as (
    select tenant.id as tenant_id, settings.started_at
      from public.tenants tenant
      cross join lateral public.workshop_notice_settings_internal(tenant.id) settings
     where (p_tenant_id is null or tenant.id = p_tenant_id)
       and settings.started_at is not null
       and settings.whatsapp_enabled
       and public.workshop_notice_reminders_mode_internal(tenant.id) <> 'off'
  ), plan(kind, occurrence, source_kind, after) as (
    values ('quote_reminder', 1::smallint, 'quote_ready', interval '2 days'),
           ('pickup_reminder', 1::smallint, 'ready', interval '3 days'),
           ('pickup_reminder', 2::smallint, 'ready', interval '10 days'),
           ('pickup_reminder', 3::smallint, 'ready', interval '30 days')
  ), storage as (
    -- El aviso de que empieza el bodegaje, tres días antes, a quien aceptó sus condiciones.
    select source.id as source_id,
           greatest((document.document #>> '{terms,free_days}')::integer - 3, 1) as after_days,
           (document.document #>> '{terms,free_days}')::integer as free_days
      from tenant
      join public.workshop_customer_notices source
        on source.tenant_id = tenant.tenant_id and source.kind = 'ready' and source.channel = 'whatsapp'
       and source.state = 'sent' and source.occurrence = 1
      join lateral (
        select candidate.document
          from public.mechanic_job_reception_documents candidate
         where candidate.tenant_id = source.tenant_id and candidate.job_id = source.job_id
           and exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                        where acceptance.document_id = candidate.id)
         order by candidate.version desc
         limit 1) document on true
     where (document.document #>> '{terms,daily_amount}')::integer > 0
       and (document.document #>> '{terms,free_days}')::integer > 0
  )
  select source.tenant_id, plan.kind, plan.occurrence, source.id, source.job_id,
         source.sent_at + plan.after
    from tenant
    join public.workshop_customer_notices source on source.tenant_id = tenant.tenant_id
    join plan on plan.source_kind = source.kind
    join public.mechanic_jobs job on job.id = source.job_id and job.tenant_id = source.tenant_id
   where source.channel = 'whatsapp'
     and source.state = 'sent'
     and source.occurrence = 1
     and source.sent_at >= tenant.started_at
     and source.sent_at + plan.after > p_since
     and source.sent_at + plan.after <= p_until
     and not exists (
       select 1 from public.workshop_customer_notices done
        where done.tenant_id = source.tenant_id
          and done.job_id = source.job_id
          and done.kind = plan.kind
          and done.channel = 'whatsapp'
          and done.occurrence = plan.occurrence)
     -- Cerca del aviso del bodegaje, ese dice lo mismo y algo más.
     and not (plan.kind = 'pickup_reminder' and exists (
       select 1 from storage
        where storage.source_id = source.id
          and plan.after between make_interval(days => storage.after_days - 4) and make_interval(days => storage.free_days)))
     and public.workshop_notice_stale_reason_internal(plan.kind, job) is null
  union all
  select source.tenant_id, 'storage_notice', 1::smallint, source.id, source.job_id,
         source.sent_at + make_interval(days => storage.after_days)
    from storage
    join public.workshop_customer_notices source on source.id = storage.source_id
    join tenant on tenant.tenant_id = source.tenant_id
    join public.mechanic_jobs job on job.id = source.job_id and job.tenant_id = source.tenant_id
   where source.sent_at >= tenant.started_at
     and source.sent_at + make_interval(days => storage.after_days) > p_since
     and source.sent_at + make_interval(days => storage.after_days) <= p_until
     and not exists (
       select 1 from public.workshop_customer_notices done
        where done.tenant_id = source.tenant_id
          and done.job_id = source.job_id
          and done.kind = 'storage_notice'
          and done.channel = 'whatsapp')
     and public.workshop_notice_stale_reason_internal('storage_notice', job) is null;
$function$;

CREATE OR REPLACE FUNCTION public.whatsapp_card_question_reply_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_message jsonb := new.metadata #> '{raw_payload,message}';
  v_card public.messages%rowtype;
  v_binding public.whatsapp_conversation_bindings%rowtype;
begin
  if coalesce(v_message #>> '{button,payload}', v_message #>> '{interactive,button_reply,id}')
       is distinct from 'respuesta:1'
     or nullif(v_message #>> '{context,id}', '') is null then
    return null;
  end if;
  select * into v_card
    from public.messages card
   where card.tenant_id = new.tenant_id
     and card.conversation_id = new.conversation_id
     and card.external_provider = 'whatsapp'
     and card.message_direction = 'outbound'
     and card.external_message_id = v_message #>> '{context,id}'
     and card.type = 'action_request'
     and (
       card.metadata->>'template_name' in (
         'taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v3',
         'taller_presupuesto_pdf_v4', 'taller_recepcion_pdf_v1')
       or card.metadata->>'card_kind' = 'quote_confirmation'
     )
   limit 1;
  if v_card.id is null then
    return null;
  end if;
  select * into v_binding
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = new.tenant_id
     and binding.conversation_id = new.conversation_id
   order by binding.created_at
   limit 1;
  if v_binding.id is null then
    return null;
  end if;
  perform public.whatsapp_card_reply_internal(
    new.tenant_id, new.conversation_id, v_binding.customer_id,
    v_binding.external_wa_id,
    nullif(coalesce(nullif(v_card.metadata->>'target_id', ''), v_card.metadata->>'jobId'), '')::uuid,
    'question', 'card-reply:' || new.external_message_id);
  return null;
exception when others then
  raise warning 'whatsapp_card_question_reply_v1: %', sqlerrm;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_quote_review_summary_internal(p_job mechanic_jobs, p_first text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_item record;
  v_lines text[] := array[]::text[];
  v_used integer := 0;
  v_more integer := 0;
  v_line text;
  v_discount numeric := round(coalesce(p_job.discount_amount, 0));
  v_ready text;
begin
  for v_item in
    select line.says, line.amount from public.job_quote_lines_internal(p_job.tenant_id, p_job.id) line order by line.ord
  loop
    v_line := '• ' || v_item.says || ': '
      || case when v_item.amount > 0 then public.workshop_notice_money_internal(v_item.amount) else 'sin costo' end;
    if v_used + length(v_line) > 700 then
      v_more := v_more + 1;
    else
      v_lines := v_lines || v_line;
      v_used := v_used + length(v_line) + 1;
    end if;
  end loop;

  if v_more > 0 then
    v_lines := v_lines || ('• ' || v_more || case when v_more = 1 then ' trabajo más' else ' trabajos más' end || ', en el PDF');
  end if;

  if p_job.deadline is not null and p_job.deadline > clock_timestamp() then
    v_ready := case when p_job.intake_kind = 'component' then 'Listo' else 'Lista' end
      || ' aprox. el '
      || (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[
           extract(isodow from (p_job.deadline at time zone 'America/Santiago'))::integer]
      || ' ' || public.workshop_notice_date_internal(p_job.deadline) || '.';
  end if;

  return 'Este es el resumen antes de aprobar, ' || p_first || ':'
    || E'\n\n' || array_to_string(v_lines, E'\n')
    || E'\n\n'
    || case when v_discount > 0 then 'Descuento: -' || public.workshop_notice_money_internal(v_discount) || E'\n' else '' end
    || 'Total: ' || public.workshop_notice_money_internal(public.workshop_notice_quote_total_internal(p_job))
    || coalesce(E'\n' || v_ready, '')
    || case when (public.job_reception_waiting_internal(p_job)).id is not null
         then E'\n\n' || 'Al aprobar aceptas también las condiciones de retiro, bodegaje y garantía que van en el PDF.' else '' end
    || E'\n\n' || '¿Confirmas que apruebas el presupuesto?';
end;
$function$;

CREATE OR REPLACE FUNCTION public.whatsapp_quote_confirmation_internal(p_tenant_id uuid, p_conversation_id uuid, p_customer_id uuid, p_phone text, p_job_id uuid, p_parent_message_id uuid, p_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_first text;
  v_actor uuid;
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
  v_result jsonb;
begin
  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = p_tenant_id;
  select * into v_customer
    from public.customers customer
   where customer.id = p_customer_id and customer.tenant_id = p_tenant_id;
  v_first := public.customer_greeting_internal(v_customer);
  v_actor := public.workshop_notice_actor_internal(p_tenant_id, null, v_job.created_by);
  if v_job.id is null or v_first is null or v_actor is null
     or nullif(btrim(coalesce(p_phone, '')), '') is null then
    return null;
  end if;

  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_actor, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_actor::text, true);
  v_result := public.enqueue_whatsapp_message_v1(jsonb_build_object(
    'conversationId', p_conversation_id,
    'phoneNumber', p_phone,
    'contactName', v_customer.name,
    'customerId', v_customer.id,
    'contextType', 'job',
    'contextId', v_job.id,
    'type', 'interactive',
    'text', public.workshop_quote_review_summary_internal(v_job, v_first),
    'actionType', 'confirm_quote',
    'actionKind', 'job',
    'actionTargetId', v_job.id,
    'amount', public.workshop_notice_quote_total_internal(v_job),
    'metadata', jsonb_build_object(
      'source', 'workshop_quote_confirmation',
      'client_message_id', p_key,
      'card_kind', 'quote_confirmation',
      'parent_card_message_id', p_parent_message_id,
      'job_id', v_job.id)
      || jsonb_strip_nulls(jsonb_build_object(
           'reception_document_id', (public.job_reception_waiting_internal(v_job)).id))));
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  return nullif(v_result->>'message_id', '')::uuid;
end;
$function$;

CREATE OR REPLACE FUNCTION public.enqueue_whatsapp_message_v1(p_request jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid := public.user_tenant_id();
  v_conversation uuid;
  v_channel public.whatsapp_channels%rowtype;
  v_job public.whatsapp_outbox%rowtype;
  v_message public.messages%rowtype;
  v_attachment public.messaging_attachments%rowtype;
  v_key text := nullif(btrim(p_request #>> '{metadata,client_message_id}'), '');
  v_hash text := encode(extensions.digest(p_request::text, 'sha256'), 'hex');
  v_phone text := public.normalize_whatsapp_phone(p_request->>'phoneNumber');
  v_type text := p_request->>'type';
  v_id uuid := gen_random_uuid();
  v_binding jsonb;
  v_metadata jsonb;
  -- Una plantilla con archivo (`documento_adjunto_v1`) trae su PDF reservado
  -- igual que un documento. Qué plantilla lo admite lo decide el catálogo de
  -- whatsapp-send; acá sólo se exige y se ata la reserva.
  -- Un documento con su código de un solo uso lo dibuja la tienda al enviar: no trae archivo.
  v_has_attachment boolean := (p_request->>'type' in ('image', 'document', 'audio')
      and not (p_request->>'type' = 'document' and nullif(p_request->>'templateDocumentToken', '') is not null))
    or (p_request->>'type' = 'template'
      and nullif(p_request->>'attachmentId', '') is not null);
begin
  if not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'Active messaging staff required' using errcode = '42501';
  end if;
  if jsonb_typeof(p_request) is distinct from 'object'
     or octet_length(p_request::text) > 65536
     or v_key is null or length(v_key) > 128
     or v_phone is null or v_phone !~ '^[0-9]{8,15}$'
     or v_type is null or v_type not in ('text', 'template', 'image', 'document', 'audio', 'interactive') then
    raise exception 'Invalid WhatsApp outbox request' using errcode = '22023';
  end if;
  v_conversation := (p_request->>'conversationId')::uuid;
  -- Serialize only the idempotency key, not every message in the conversation.
  perform pg_advisory_xact_lock(hashtextextended(v_actor::text || ':' || v_key, 0));
  select * into v_job from public.whatsapp_outbox
  where tenant_id = v_tenant and actor_id = v_actor and client_message_id = v_key;
  if found then
    if v_job.request_hash <> v_hash then
      raise exception 'Idempotency key reused for a different message' using errcode = '22023';
    end if;
    select * into strict v_message from public.messages where id = v_job.message_id;
    return jsonb_build_object('ok', true, 'accepted', true, 'queued', true,
      'message_id', v_message.id, 'external_message_id', v_message.external_message_id,
      'external_status', coalesce(v_message.external_status, v_message.metadata->>'whatsapp_status'),
      'delivery_strategy', v_message.metadata->>'delivery_strategy', 'retry_safe', false);
  end if;

  if v_conversation is null or not public.messaging_can_write_conversation(v_conversation)
     or not exists (select 1 from public.conversations
       where id = v_conversation and tenant_id = v_tenant and channel = 'whatsapp') then
    raise exception 'Writable WhatsApp conversation required' using errcode = '42501';
  end if;
  if (v_type = 'text' and nullif(btrim(p_request->>'text'), '') is null)
     or (v_type = 'template' and nullif(btrim(p_request->>'templateName'), '') is null) then
    raise exception 'Message content is required' using errcode = '22023';
  end if;
  select * into v_channel from public.whatsapp_channels
  where tenant_id = v_tenant and is_active
    and (nullif(p_request->>'phoneNumberId', '') is null
      or phone_number_id = p_request->>'phoneNumberId')
  order by created_at limit 1;
  if not found then
    raise exception 'Active WhatsApp channel required' using errcode = '22023';
  end if;
  -- Existing conversation identity cannot be rebound by changing the request.
  if exists (select 1 from public.whatsapp_conversation_bindings
    where conversation_id = v_conversation
      and (channel_id <> v_channel.id or external_wa_id <> v_phone)) then
    raise exception 'WhatsApp recipient does not match conversation' using errcode = '42501';
  end if;
  -- The binding upkeep (contact name, customer context, participants and the
  -- conversation stamp) costs 150-350 ms of this transaction in production,
  -- and the delivery worker repeats it in the background on every send. On
  -- the acceptance path only the identity matters: a binding of this tenant
  -- that already names this conversation, channel and recipient is proof.
  -- Only a conversation without a binding pays for creating one here.
  if exists (select 1 from public.whatsapp_conversation_bindings
    where tenant_id = v_tenant and conversation_id = v_conversation
      and channel_id = v_channel.id and external_wa_id = v_phone) then
    v_binding := jsonb_build_object('conversation_id', v_conversation);
  else
    v_binding := public.ensure_whatsapp_conversation_binding(
      p_tenant_id => v_tenant, p_channel_id => v_channel.id, p_wa_id => v_phone,
      p_phone_number => v_phone, p_contact_name => p_request->>'contactName',
      p_customer_id => nullif(p_request->>'customerId', '')::uuid,
      p_conversation_id => v_conversation);
  end if;
  if (v_binding->>'conversation_id')::uuid is distinct from v_conversation then
    raise exception 'WhatsApp binding does not match conversation' using errcode = '42501';
  end if;

  -- Do not trust caller-supplied receipt/action/provider fields in the first
  -- durable row. The existing delivery handler reconstructs them later.
  v_metadata := jsonb_build_object('client_message_id', v_key,
    'channel', 'whatsapp', 'provider', 'whatsapp', 'outbound_type', v_type,
    'status', 'queued', 'pending', false, 'server_ack_durable', true);
  if nullif(btrim(p_request->>'replyToMessageId'), '') is not null then
    v_metadata := v_metadata || jsonb_build_object(
      'reply_to_external_message_id', btrim(p_request->>'replyToMessageId'));
  end if;
  if v_type = 'document' and not v_has_attachment then
    v_metadata := v_metadata || jsonb_strip_nulls(jsonb_build_object(
      'filename', nullif(btrim(p_request->>'documentFilename'), ''), 'content_type', 'application/pdf'));
  end if;
  if v_has_attachment then
    select * into v_attachment from public.messaging_attachments
    where id = nullif(p_request->>'attachmentId', '')::uuid
      and tenant_id = v_tenant and conversation_id = v_conversation
      and created_by = v_actor and status = 'reserved' for update;
    if not found then
      raise exception 'Sendable private attachment required' using errcode = '42501';
    end if;
    v_metadata := v_metadata || jsonb_build_object(
      'attachment_id', v_attachment.id, 'storage_bucket', v_attachment.storage_bucket,
      'storage_path', v_attachment.storage_path, 'filename', v_attachment.original_filename,
      'content_type', v_attachment.declared_mime_type, 'size_bytes', v_attachment.size_bytes);
  end if;
  insert into public.messages(id, conversation_id, tenant_id, sender_id, content,
    type, metadata, external_provider, message_direction, external_status)
  values (v_id, v_conversation, v_tenant, v_actor,
    coalesce(nullif(p_request->>'text', ''), nullif(p_request->>'caption', ''),
      p_request->>'templateName', v_attachment.original_filename, ''),
    case when v_type = 'image' then 'image'
      when v_type in ('document', 'audio') or v_attachment.id is not null then 'file'
      else 'text' end,
    v_metadata, 'whatsapp', 'outbound', 'queued');
  if v_attachment.id is not null then
    update public.messaging_attachments set status = 'attached', message_id = v_id,
      attached_at = now(), updated_at = now() where id = v_attachment.id;
  end if;
  insert into public.whatsapp_outbox(message_id, tenant_id, actor_id, client_message_id,
    request, request_hash)
  values (v_id, v_tenant, v_actor, v_key,
    p_request || jsonb_build_object('phoneNumber', v_phone, 'phoneNumberId', v_channel.phone_number_id), v_hash);
  -- pg_net runs after commit. A scheduler outage cannot undo the accepted row.
  begin
    perform public.dispatch_whatsapp_outbox_v1();
  exception when others then
    update public.whatsapp_outbox set last_error = 'dispatch_deferred'
    where message_id = v_id;
  end;
  return jsonb_build_object('ok', true, 'accepted', true, 'queued', true,
    'message_id', v_id, 'external_status', 'queued', 'retry_safe', false);
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_whatsapp_job_action(p_job_id uuid, p_action text, p_external_message_id text DEFAULT NULL::text, p_payload jsonb DEFAULT '{}'::jsonb, p_reply_to_external_message_id text DEFAULT NULL::text, p_action_revision_ms bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_action text := lower(btrim(coalesce(p_action, '')));
  v_event record;
  v_job record;
  v_outbound record;
  v_action_token text;
  v_sender_wa_id text;
  v_expected_token text;
  v_action_family text;
  v_terminal_status text;
  v_quotation_status text;
  v_reason text;
  v_operation_key uuid;
  v_transition_result jsonb;
  v_action_response jsonb;
  v_status_code text;
  v_status_id uuid;
  v_previous_status text;
  v_reply_id uuid;
  v_approval jsonb;
  v_invoice jsonb;
  v_change_notice public.workshop_customer_notices%rowtype;
  v_change_job public.mechanic_jobs%rowtype;
  v_change_result jsonb;
  v_line jsonb;
  v_reception_id uuid;
  v_reception public.mechanic_job_reception_acceptances%rowtype;
begin
  if nullif(btrim(coalesce(p_external_message_id, '')), '') is null then
    raise exception 'WhatsApp external_message_id is required'
      using errcode = '22023';
  end if;

  if v_action not in (
    'approve_quote', 'approve_budget', 'approve_estimate',
    'reject_quote', 'reject_budget', 'reject_estimate',
    'review_quote', 'defer_quote',
    'approve_change', 'decline_change',
    'accept_reception',
    'confirm_delivery', 'cancel_delivery'
  ) then
    raise exception 'Unsupported WhatsApp job action: %', p_action
      using errcode = '22023';
  end if;

  -- Do not trust caller-supplied payload. Prove the operation from the raw,
  -- uniquely keyed event plus the canonical inbound message and binding.
  select
    event.id as event_id,
    event.tenant_id,
    event.channel_id,
    event.payload as event_payload,
    message.id as message_id,
    coalesce(message.metadata, '{}'::jsonb) as message_metadata,
    message.conversation_id,
    binding.id as binding_id,
    binding.customer_id,
    binding.external_wa_id,
    binding.external_phone_number,
    conversation.status as conversation_status,
    event.payload #>> '{message,context,id}' as reply_to_external_message_id
  into v_event
  from public.whatsapp_webhook_events event
  join public.messages message
    on message.external_provider = 'whatsapp'
   and message.external_message_id = p_external_message_id
   and message.message_direction = 'inbound'
   and message.tenant_id = event.tenant_id
  join public.conversations conversation
    on conversation.id = message.conversation_id
   and conversation.tenant_id = event.tenant_id
   and conversation.type = 'support'
  join public.whatsapp_conversation_bindings binding
    on binding.conversation_id = conversation.id
   and binding.channel_id = event.channel_id
   and binding.tenant_id = event.tenant_id
  join public.whatsapp_channels channel
    on channel.id = binding.channel_id
   and channel.tenant_id = binding.tenant_id
   and channel.is_active
  join public.customers customer
    on customer.id = binding.customer_id
   and customer.tenant_id = event.tenant_id
   and coalesce(customer.is_active, true)
  where event.event_key = 'message:' || p_external_message_id
    and event.event_type = 'message'
    and event.direction = 'inbound'
    and event.payload #>> '{message,id}' = p_external_message_id
  for update of event, message, conversation;

  if not found then
    raise exception 'WhatsApp message, binding, customer, and tenant are not linked'
      using errcode = '42501';
  end if;

  v_action_token := coalesce(
    v_event.event_payload #>> '{message,interactive,button_reply,id}',
    v_event.event_payload #>> '{message,interactive,list_reply,id}',
    v_event.event_payload #>> '{message,button,payload}'
  );
  if p_action_revision_ms is null or p_action_revision_ms <= 0
     or nullif(btrim(coalesce(p_reply_to_external_message_id, '')), '') is null then
    raise exception 'WhatsApp job action requires a bound request revision'
      using errcode = '42501';
  end if;

  v_expected_token := format(
    'job:%s:%s:%s',
    p_job_id,
    v_action,
    p_action_revision_ms
  );
  if v_action_token is distinct from v_expected_token then
    raise exception 'WhatsApp action token does not match the requested job action'
      using errcode = '42501';
  end if;

  if v_event.reply_to_external_message_id
       is distinct from p_reply_to_external_message_id then
    raise exception 'WhatsApp reply is not bound to the action request'
      using errcode = '42501';
  end if;

  v_sender_wa_id := nullif(
    v_event.event_payload #>> '{message,from}',
    ''
  );
  if v_sender_wa_id is null
     or (
       public.normalize_whatsapp_phone(v_sender_wa_id)
         is distinct from public.normalize_whatsapp_phone(v_event.external_wa_id)
       and public.normalize_whatsapp_phone(v_sender_wa_id)
         is distinct from public.normalize_whatsapp_phone(v_event.external_phone_number)
     ) then
    raise exception 'WhatsApp sender does not match the bound customer'
      using errcode = '42501';
  end if;

  -- The canonical inbound message carries the atomic automation receipt. A
  -- terminal replay returns before mutable current-state checks, preserving
  -- the exact committed result after a lost acknowledgement.
  if v_event.message_metadata #>> '{whatsapp_job_action,external_message_id}'
       = p_external_message_id
     and v_event.message_metadata #>> '{whatsapp_job_action,job_id}'
       = p_job_id::text
     and v_event.message_metadata #>> '{whatsapp_job_action,action}'
       = v_action
     and v_event.message_metadata #>> '{whatsapp_job_action,reply_to_external_message_id}'
       = p_reply_to_external_message_id
     and v_event.message_metadata #>> '{whatsapp_job_action,action_revision_ms}'
       = p_action_revision_ms::text then
    return coalesce(
      v_event.message_metadata #> '{whatsapp_job_action,response}',
      '{}'::jsonb
    ) || jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'duplicate', true
    );
  end if;

  if coalesce(v_event.conversation_status, '')
       not in ('pending', 'active') then
    raise exception 'WhatsApp action request conversation is closed'
      using errcode = '23514';
  end if;

  v_action_family := case
    when v_action in (
      'approve_quote', 'approve_budget', 'approve_estimate',
      'reject_quote', 'reject_budget', 'reject_estimate',
      'review_quote', 'defer_quote'
    ) then 'quote'
    when v_action in ('approve_change', 'decline_change') then 'change'
    when v_action = 'accept_reception' then 'reception'
    else 'delivery'
  end;
  v_terminal_status := case
    when v_action in (
      'approve_quote', 'approve_budget', 'approve_estimate',
      'review_quote', 'defer_quote',
      'approve_change',
      'accept_reception',
      'confirm_delivery'
    ) then 'accepted'
    else 'declined'
  end;

  -- The reply must point at the exact outbound card and its server nonce. It
  -- must also still be the latest pending request for this job/action family.
  select
    outbound.id,
    outbound.created_at,
    coalesce(outbound.metadata, '{}'::jsonb) as metadata
  into v_outbound
  from public.messages outbound
  where outbound.conversation_id = v_event.conversation_id
    and outbound.tenant_id = v_event.tenant_id
    and outbound.type = 'action_request'
    and outbound.message_direction = 'outbound'
    and outbound.external_provider = 'whatsapp'
    and coalesce(outbound.external_status, 'accepted') <> 'failed'
    and outbound.external_message_id = p_reply_to_external_message_id
    and coalesce(
      nullif(outbound.metadata->>'target_id', ''),
      nullif(outbound.metadata->>'jobId', '')
    ) = p_job_id::text
    and outbound.metadata->>'action_revision_ms' = p_action_revision_ms::text
    and (
      outbound.metadata->>'action_token' = v_action_token
      or outbound.metadata->>'action_reject_token' = v_action_token
    )
    and coalesce(outbound.metadata->'action_allowed_actions', '[]'::jsonb)
      @> jsonb_build_array(v_action)
  for update;

  if not found then
    raise exception 'WhatsApp action request does not match its outbound card'
      using errcode = '42501';
  end if;
  if lower(coalesce(v_outbound.metadata->>'status', 'pending')) <> 'pending' then
    -- Tocar otra vez el botón que ya se aplicó es la misma decisión, no un
    -- rechazo: se responde como repetida, con su recibo, sin tocar el trabajo.
    -- Sólo una respuesta real deja `responded_at`.
    if lower(v_outbound.metadata->>'status') = v_terminal_status
       and v_outbound.metadata ? 'responded_at' then
      v_action_response := jsonb_build_object(
        'job_id', p_job_id,
        'action', v_action,
        'external_message_id', p_external_message_id,
        'message_id', v_event.message_id,
        'event_id', v_event.event_id,
        'duplicate', true,
        'repeated_answer', true,
        'answered_by_external_message_id',
          v_outbound.metadata->>'response_external_message_id'
      );

      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'whatsapp_job_action', jsonb_build_object(
          'external_message_id', p_external_message_id,
          'reply_to_external_message_id', p_reply_to_external_message_id,
          'action_revision_ms', p_action_revision_ms,
          'job_id', p_job_id,
          'action', v_action,
          'applied_at', clock_timestamp(),
          'response', v_action_response
        )
      )
      where id = v_event.message_id;

      return v_action_response;
    end if;
    raise exception 'WhatsApp action request already has a terminal response'
      using errcode = '23514';
  end if;
  if exists (
    select 1
    from public.messages newer
    where newer.conversation_id = v_event.conversation_id
      and newer.tenant_id = v_event.tenant_id
      and newer.type = 'action_request'
      and newer.message_direction = 'outbound'
      and newer.external_provider = 'whatsapp'
      and coalesce(newer.external_status, 'accepted') <> 'failed'
      -- El resumen que pidió esta misma tarjeta no la reemplaza: «Revisar y
      -- aprobar» se puede tocar de nuevo y manda otro resumen.
      and not (
        v_action = 'review_quote'
        and newer.metadata->>'card_kind' = 'quote_confirmation'
      )
      and coalesce(
        nullif(newer.metadata->>'target_id', ''),
        nullif(newer.metadata->>'jobId', '')
      ) = p_job_id::text
      and case v_action_family
        when 'quote' then
          coalesce(newer.metadata->'action_allowed_actions', '[]'::jsonb)
            ?| array[
              'approve_quote', 'approve_budget', 'approve_estimate',
              'reject_quote', 'reject_budget', 'reject_estimate',
              'review_quote'
            ]
        when 'change' then
          coalesce(newer.metadata->'action_allowed_actions', '[]'::jsonb)
            ?| array['approve_change', 'decline_change']
        -- Cada tarjeta de la recepción acepta su propia versión: una nueva no la reemplaza.
        when 'reception' then false
        else
          coalesce(newer.metadata->'action_allowed_actions', '[]'::jsonb)
            ?| array['confirm_delivery', 'cancel_delivery']
      end
      and (newer.created_at, newer.id) > (v_outbound.created_at, v_outbound.id)
  ) then
    raise exception 'WhatsApp action request was superseded by a newer card'
      using errcode = '23514';
  end if;

  select
    job.id,
    job.tenant_id,
    job.customer_id,
    job.status,
    job.status_id,
    job.job_type,
    job.workflow_kind,
    job.quotation_status,
    job.quotation_valid_until
  into v_job
  from public.mechanic_jobs job
  where job.id = p_job_id
    and job.tenant_id = v_event.tenant_id
    and job.customer_id = v_event.customer_id
    and job.deleted_at is null
    and (
      exists (
        select 1
        from public.conversations conversation
        where conversation.id = v_event.conversation_id
          and conversation.tenant_id = job.tenant_id
          and conversation.context_type = 'job'
          and conversation.context_id = job.id
      )
      or exists (
        select 1
        from public.conversation_contexts context
        where context.conversation_id = v_event.conversation_id
          and context.tenant_id = job.tenant_id
          and context.context_type = 'job'
          and context.context_id = job.id
      )
    );

  if not found then
    raise exception 'WhatsApp message, customer, tenant, and job are not linked'
      using errcode = '42501';
  end if;

  -- El presupuesto en dos toques (dueño, 2026-12-02). «Revisar y aprobar»
  -- no toca el trabajo: manda el resumen con «Sí, apruebo», «Todavía no» y
  -- «Tengo una consulta». «Todavía no» tampoco: contesta y deja el resumen
  -- abierto, para aprobar después desde el mismo mensaje.
  if v_action in ('review_quote', 'defer_quote') then
    select
      job.id,
      job.tenant_id,
      job.customer_id,
      job.status,
      job.status_id,
      job.job_type,
      job.workflow_kind,
      job.quotation_status,
      job.quotation_valid_until
    into v_job
    from public.mechanic_jobs job
    where job.id = p_job_id
      and job.tenant_id = v_event.tenant_id
      and job.customer_id = v_event.customer_id
      and job.deleted_at is null
    for update;

    if v_job.workflow_kind <> 'quotation'
       or v_job.job_type <> 'quotation' then
      raise exception 'El trabajo no es una cotización.'
        using errcode = '23514';
    end if;
    if v_job.quotation_status is distinct from 'pending' then
      raise exception 'La cotización ya no está pendiente'
        using errcode = '23514';
    end if;
    if v_job.quotation_valid_until is not null
       and v_job.quotation_valid_until < clock_timestamp() then
      raise exception 'La cotización venció y requiere revisión del taller'
        using errcode = '23514';
    end if;

    if v_action = 'review_quote' then
      -- Sin el resumen el toque no sirve. Una falla pasajera al encolar sube
      -- tal cual y Meta lo vuelve a entregar; si falta un dato (el nombre del
      -- cliente, quien atiende el trabajo), es un rechazo que el taller ve.
      v_reply_id := public.whatsapp_quote_confirmation_internal(
        v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
        v_event.external_wa_id, p_job_id, v_outbound.id,
        'quote-review:' || p_external_message_id);
      if v_reply_id is null then
        raise exception 'No se pudo preparar el resumen del presupuesto'
          using errcode = '23514';
      end if;
      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'reviewed_at', clock_timestamp(),
        'review_external_message_id', p_external_message_id,
        'review_message_id', v_reply_id
      )
      where id = v_outbound.id;
    else
      v_reply_id := public.whatsapp_card_reply_internal(
        v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
        v_event.external_wa_id, p_job_id, 'quote_deferred',
        'card-reply:' || p_external_message_id);
      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'deferred_at', clock_timestamp(),
        'defer_external_message_id', p_external_message_id
      )
      where id = v_outbound.id;
    end if;

    v_action_response := jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'quotation_status', v_job.quotation_status,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'reply_message_id', v_reply_id,
      'duplicate', false
    );

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'whatsapp_job_action', jsonb_build_object(
        'external_message_id', p_external_message_id,
        'reply_to_external_message_id', p_reply_to_external_message_id,
        'action_revision_ms', p_action_revision_ms,
        'job_id', p_job_id,
        'action', v_action,
        'applied_at', clock_timestamp(),
        'response', v_action_response
      )
    )
    where id = v_event.message_id;

    return v_action_response;
  end if;

  -- «Acepto las condiciones» (20261224020000): el sí a la versión que llevaba ese mensaje, a la
  -- hora en que lo tocó. No mueve el trabajo; le contesta con su copia.
  if v_action = 'accept_reception' then
    select document.id into v_reception_id
      from public.mechanic_job_reception_documents document
     where document.id = nullif(v_outbound.metadata->>'reception_document_id', '')::uuid
       and document.tenant_id = v_event.tenant_id and document.job_id = p_job_id;
    if v_reception_id is null then
      raise exception 'WhatsApp reception card has no document'
        using errcode = '42501';
    end if;
    v_reception := public.accept_job_reception_internal(
      p_document_id => v_reception_id,
      p_method => 'whatsapp_button',
      p_accepted_at => coalesce(
        case when v_event.event_payload #>> '{message,timestamp}' ~ '^[0-9]{10}$'
          then to_timestamp((v_event.event_payload #>> '{message,timestamp}')::bigint) end,
        clock_timestamp()),
      p_phone => v_sender_wa_id,
      p_button_text => coalesce(
        v_event.event_payload #>> '{message,button,text}',
        v_event.event_payload #>> '{message,interactive,button_reply,title}'),
      p_external_message_id => p_external_message_id,
      p_message_id => v_event.message_id,
      p_card_message_id => v_outbound.id);

    v_action_response := jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'reception_document_id', v_reception_id,
      'acceptance_id', v_reception.id,
      'code', v_reception.code,
      'duplicate', false);

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'status', v_terminal_status,
      'responded_at', clock_timestamp(),
      'responded_via', 'whatsapp',
      'response_external_message_id', p_external_message_id
    )
    where id = v_outbound.id;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'whatsapp_job_action', jsonb_build_object(
        'external_message_id', p_external_message_id,
        'reply_to_external_message_id', p_reply_to_external_message_id,
        'action_revision_ms', p_action_revision_ms,
        'job_id', p_job_id,
        'action', v_action,
        'applied_at', clock_timestamp(),
        'response', v_action_response
      )
    )
    where id = v_event.message_id;

    perform public.job_reception_reply_copy_internal(
      v_event.conversation_id, v_event.customer_id, v_event.external_wa_id, v_reception_id,
      format('Gracias, %s. Te dejamos tu copia con la aceptación.', (
        select public.customer_greeting_internal(customer) from public.customers customer
         where customer.id = v_event.customer_id and customer.tenant_id = v_event.tenant_id)),
      'card-reply:' || p_external_message_id);

    return v_action_response;
  end if;

  -- Un cambio después de la aprobación (B3.3). «Sí, háganlo» anota el sí al
  -- cambio con el total que vio el cliente; «No, gracias» deja como no
  -- aceptadas las líneas nuevas que el aviso nombraba, tal como estaban
  -- cuando se pidió. Una que alguien cambió después se queda por aprobar.
  if v_action in ('approve_change', 'decline_change') then
    select * into v_change_notice
      from public.workshop_customer_notices notice
     where notice.tenant_id = v_event.tenant_id
       and notice.job_id = p_job_id
       and notice.kind = 'change_approval'
       and notice.id = nullif(v_outbound.metadata->>'workshop_notice_id', '')::uuid;
    if not found then
      raise exception 'WhatsApp change card has no change request'
        using errcode = '42501';
    end if;

    select * into v_change_job
      from public.mechanic_jobs job
     where job.id = p_job_id
       and job.tenant_id = v_event.tenant_id
       and job.deleted_at is null
     for update;
    if public.workshop_notice_stale_reason_internal('change_approval', v_change_job) is not null then
      raise exception 'El trabajo ya está entregado o cancelado'
        using errcode = '23514';
    end if;

    if v_action = 'approve_change' then
      v_approval := public.mechanic_job_register_messaging_approval_internal(
        p_job_id,
        'whatsapp_button',
        v_change_notice.details->>'total',
        jsonb_strip_nulls(jsonb_build_object(
          'inbound_message_id', v_event.message_id,
          'external_message_id', p_external_message_id,
          'card_message_id', v_outbound.id,
          'workshop_notice_id', v_change_notice.id,
          'change', v_change_notice.details->>'description')),
        'whatsapp-button:' || p_external_message_id
      );
      v_change_result := jsonb_build_object('approval', v_approval);
      v_invoice := public.mechanic_job_invoice_late_approval_internal(
        v_event.tenant_id, p_job_id, 'whatsapp-button:' || p_external_message_id);
      if v_invoice is not null then
        v_change_result := v_change_result || jsonb_build_object('invoice', v_invoice);
      end if;
    else
      v_change_result := jsonb_build_object('declined', '[]'::jsonb);
      for v_line in
        select line.value
          from jsonb_array_elements(coalesce(v_change_notice.details->'lines', '[]'::jsonb)) line
         where line.value->>'state' = 'pending'
      loop
        begin
          v_change_result := jsonb_set(v_change_result, '{declined}',
            (v_change_result->'declined') || jsonb_build_array(
              public.decline_mechanic_job_line_internal(
                (v_line->>'id')::uuid,
                v_line->>'version',
                'No, gracias (WhatsApp)',
                'whatsapp_button',
                null,
                'whatsapp-change-decline:' || p_external_message_id || ':' || (v_line->>'id'))));
        exception when others then
          -- Una línea que cambió o se borró después del aviso se queda como
          -- está; el taller la ve en la barra.
          v_change_result := jsonb_set(v_change_result, '{declined}',
            (v_change_result->'declined') || jsonb_build_array(jsonb_build_object(
              'item_id', v_line->>'id', 'kept', left(sqlerrm, 200))));
        end;
      end loop;
    end if;

    v_action_response := jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'workshop_notice_id', v_change_notice.id,
      'duplicate', false
    ) || v_change_result;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'status', v_terminal_status,
      'responded_at', clock_timestamp(),
      'responded_via', 'whatsapp',
      'response_external_message_id', p_external_message_id
    )
    where id = v_outbound.id;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'whatsapp_job_action', jsonb_build_object(
        'external_message_id', p_external_message_id,
        'reply_to_external_message_id', p_reply_to_external_message_id,
        'action_revision_ms', p_action_revision_ms,
        'job_id', p_job_id,
        'action', v_action,
        'applied_at', clock_timestamp(),
        'response', v_action_response
      )
    )
    where id = v_event.message_id;

    perform public.whatsapp_card_reply_internal(
      v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
      v_event.external_wa_id, p_job_id,
      case when v_action = 'approve_change' then 'change_approved' else 'change_declined' end,
      'card-reply:' || p_external_message_id);

    return v_action_response;
  end if;

  if v_action in (
    'approve_quote', 'approve_budget', 'approve_estimate',
    'reject_quote', 'reject_budget', 'reject_estimate'
  ) then
    -- Serialize quotation currency before entering its canonical command, then
    -- fail closed instead of using the command's privileged manual-expiry
    -- override reason.
    select
      job.id,
      job.tenant_id,
      job.customer_id,
      job.status,
      job.status_id,
      job.job_type,
      job.workflow_kind,
      job.quotation_status,
      job.quotation_valid_until
    into v_job
    from public.mechanic_jobs job
    where job.id = p_job_id
      and job.tenant_id = v_event.tenant_id
      and job.customer_id = v_event.customer_id
      and job.deleted_at is null
    for update;

    if v_job.workflow_kind <> 'quotation'
       or v_job.job_type <> 'quotation' then
      raise exception 'El trabajo no es una cotización.'
        using errcode = '23514';
    end if;
    if v_job.quotation_status is distinct from 'pending' then
      raise exception 'La cotización ya no está pendiente'
        using errcode = '23514';
    end if;
    if v_job.quotation_valid_until is not null
       and v_job.quotation_valid_until < clock_timestamp() then
      raise exception 'La cotización venció y requiere revisión del taller'
        using errcode = '23514';
    end if;

    v_quotation_status := case
      when v_action in (
        'approve_quote', 'approve_budget', 'approve_estimate'
      ) then 'approved'
      else 'rejected'
    end;
    v_reason := case v_quotation_status
      when 'approved' then 'Cotización aprobada por cliente vía WhatsApp ('
        || p_external_message_id || ')'
      else 'Cotización rechazada por cliente vía WhatsApp ('
        || p_external_message_id || ')'
    end;
    v_operation_key := md5(
      'whatsapp-job-quotation:' || p_external_message_id
    )::uuid;

    -- B1.2 (R-25): el sí del botón queda como hecho, con el monto que vio el
    -- cliente en la tarjeta. Si no se pudo anotar, la aprobación sigue igual.
    if v_quotation_status = 'approved' then
      v_approval := public.mechanic_job_register_messaging_approval_internal(
        p_job_id,
        'whatsapp_button',
        v_outbound.metadata->>'amount',
        jsonb_strip_nulls(jsonb_build_object(
          'inbound_message_id', v_event.message_id,
          'external_message_id', p_external_message_id,
          'card_message_id', v_outbound.id,
          'parent_card_message_id',
            nullif(v_outbound.metadata->>'parent_card_message_id', '')
        )),
        'whatsapp-button:' || p_external_message_id
      );
    end if;

    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      v_event.tenant_id::text,
      true
    );
    v_transition_result := public.transition_mechanic_job_quotation(
      p_job_id,
      v_quotation_status,
      v_reason,
      v_operation_key
    );
    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      '',
      true
    );

    -- El sí que llega con el trabajo ya terminado deja su factura en este
    -- momento, cuando el presupuesto ya quedó aprobado (bloque 4, tramo 1b).
    if v_quotation_status = 'approved' then
      v_invoice := public.mechanic_job_invoice_late_approval_internal(
        v_event.tenant_id, p_job_id, 'whatsapp-button:' || p_external_message_id);
    end if;

    v_action_response := jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'quotation_status', v_quotation_status,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'operation_key', v_operation_key,
      'duplicate', false,
      'canonical_result', v_transition_result,
      'approval', v_approval
    );
    if v_invoice is not null then
      v_action_response := v_action_response || jsonb_build_object('invoice', v_invoice);
    end if;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'status', v_terminal_status,
      'responded_at', clock_timestamp(),
      'responded_via', 'whatsapp',
      'response_external_message_id', p_external_message_id
    )
    where id = v_outbound.id;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'whatsapp_job_action', jsonb_build_object(
        'external_message_id', p_external_message_id,
        'reply_to_external_message_id', p_reply_to_external_message_id,
        'action_revision_ms', p_action_revision_ms,
        'job_id', p_job_id,
        'action', v_action,
        'quotation_status', v_quotation_status,
        'operation_key', v_operation_key,
        'applied_at', clock_timestamp(),
        'response', v_action_response
      )
    )
    where id = v_event.message_id;

    -- El resumen aprueba también la tarjeta del presupuesto que lo pidió,
    -- para que el chat del ERP la muestre aprobada.
    if nullif(v_outbound.metadata->>'parent_card_message_id', '') is not null then
      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'status', v_terminal_status,
        'responded_at', clock_timestamp(),
        'responded_via', 'whatsapp',
        'response_external_message_id', p_external_message_id,
        'confirmed_by_message_id', v_outbound.id
      )
      where id = (v_outbound.metadata->>'parent_card_message_id')::uuid
        and tenant_id = v_event.tenant_id
        and conversation_id = v_event.conversation_id;
    end if;

    -- Lo primero que ve el cliente después de aprobar (dueño, 2026-11-08):
    -- un gracias con su bici, no un silencio. Va dentro de la ventana de
    -- 24 horas que abre su toque, así que es un mensaje normal.
    if v_quotation_status = 'approved' then
      perform public.whatsapp_card_reply_internal(
        v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
        v_event.external_wa_id, p_job_id,
        case when v_outbound.metadata->>'card_kind' = 'quote_confirmation'
          then 'quote_approved_confirmed' else 'quote_approved' end,
        'card-reply:' || p_external_message_id);
      -- El resumen le decía que al aprobar aceptaba también las condiciones con que dejó la
      -- bici. Si algo falla aquí, el presupuesto queda aprobado igual.
      begin
        select document.id into v_reception_id
          from public.mechanic_job_reception_documents document
         where document.id = nullif(v_outbound.metadata->>'reception_document_id', '')::uuid
           and document.tenant_id = v_event.tenant_id and document.job_id = p_job_id;
        if v_reception_id is not null then
          perform public.accept_job_reception_internal(
            p_document_id => v_reception_id,
            p_method => 'quote_button',
            p_accepted_at => coalesce(
              case when v_event.event_payload #>> '{message,timestamp}' ~ '^[0-9]{10}$'
                then to_timestamp((v_event.event_payload #>> '{message,timestamp}')::bigint) end,
              clock_timestamp()),
            p_phone => v_sender_wa_id,
            p_button_text => coalesce(
              v_event.event_payload #>> '{message,interactive,button_reply,title}',
              v_event.event_payload #>> '{message,button,text}'),
            p_external_message_id => p_external_message_id,
            p_message_id => v_event.message_id,
            p_card_message_id => v_outbound.id);
          perform public.job_reception_reply_copy_internal(
            v_event.conversation_id, v_event.customer_id, v_event.external_wa_id, v_reception_id,
            'Y aquí va tu copia de la recepción, con las condiciones aceptadas.',
            'card-reply:' || p_external_message_id || ':recepcion');
        end if;
      exception when others then
        raise warning 'reception acceptance with quote %: %', p_external_message_id, sqlerrm;
      end;
    end if;

    return v_action_response;
  end if;

  -- A positive delivery acknowledgement uses the same audited canonical
  -- status command as Jobs Table. A negative reply records the customer
  -- decision but deliberately does not move the work backwards.
  v_previous_status := v_job.status;
  if v_action = 'confirm_delivery' then
    if not public.mechanic_job_resolves_completion(
      v_job.status,
      v_job.status_id
    ) then
      raise exception 'El trabajo aún no está terminado para confirmar entrega'
        using errcode = '23514';
    end if;

    v_status_code := 'ENTREGADO';
    select status.id
    into v_status_id
    from public.job_statuses status
    where status.tenant_id = v_event.tenant_id
      and upper(btrim(status.code)) = v_status_code
      and status.is_active
    order by status.sort_order
    limit 1;

    if v_status_id is null then
      raise exception 'Status % not found for tenant %',
        v_status_code, v_event.tenant_id;
    end if;

    v_transition_result := public.transition_mechanic_job_status(
      p_job_id,
      v_status_id,
      'whatsapp-job-status:' || p_external_message_id
    );
    v_status_code := coalesce(
      v_transition_result->>'status',
      v_status_code
    );
  else
    v_status_code := v_previous_status;
    v_status_id := v_job.status_id;
    v_transition_result := null;
  end if;

  v_action_response := jsonb_build_object(
    'job_id', p_job_id,
    'action', v_action,
    'previous_status', v_previous_status,
    'status_code', v_status_code,
    'status_id', v_status_id,
    'external_message_id', p_external_message_id,
    'message_id', v_event.message_id,
    'event_id', v_event.event_id,
    'duplicate', false,
    'canonical_result', v_transition_result
  );

  update public.messages
  set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
    'status', v_terminal_status,
    'responded_at', clock_timestamp(),
    'responded_via', 'whatsapp',
    'response_external_message_id', p_external_message_id
  )
  where id = v_outbound.id;

  update public.messages
  set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
    'whatsapp_job_action', jsonb_build_object(
      'external_message_id', p_external_message_id,
      'reply_to_external_message_id', p_reply_to_external_message_id,
      'action_revision_ms', p_action_revision_ms,
      'job_id', p_job_id,
      'action', v_action,
      'previous_status', v_previous_status,
      'status_code', v_status_code,
      'applied_at', clock_timestamp(),
      'response', v_action_response
    )
  )
  where id = v_event.message_id;

  return v_action_response;
exception
  when others then
    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      '',
      true
    );
    raise;
end;
$function$;

CREATE OR REPLACE FUNCTION public.capture_mechanic_job_delivery_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_old_delivered boolean := false;
  v_new_delivered boolean;
  v_has_delivery boolean;
  v_starts_warranty boolean;
  v_occurred_at timestamptz := clock_timestamp();
  v_service_days integer;
  v_parts_months integer;
  v_accepted_days integer;
  v_accepted_months integer;
  v_event_id uuid;
begin
  if tg_op = 'UPDATE' then
    v_old_delivered := public.mechanic_job_resolves_delivery(
      old.status,
      old.status_id
    );
  end if;

  v_new_delivered := public.mechanic_job_resolves_delivery(
    new.status,
    new.status_id
  );

  if v_old_delivered or not v_new_delivered then
    return new;
  end if;

  select exists (
    select 1
    from public.mechanic_job_standing_deliveries event
    where event.tenant_id = new.tenant_id
      and event.job_id = new.id
      and event.event_kind in ('delivered', 'redelivered')
  ) into v_has_delivery;

  v_starts_warranty := not v_has_delivery
    and new.workflow_kind <> 'sale';

  if v_starts_warranty then
    select policy.service_days, policy.parts_months
      into v_service_days, v_parts_months
      from public.workshop_warranty_policy_v1(new.tenant_id) policy;
    -- La que aceptó al dejarla vale aunque el ajuste haya cambiado después.
    select coalesce((document.document #>> '{terms,service_warranty_days}')::integer, v_service_days),
           coalesce((document.document #>> '{terms,parts_warranty_months}')::integer, v_parts_months)
      into v_accepted_days, v_accepted_months
      from public.mechanic_job_reception_documents document
     where document.tenant_id = new.tenant_id and document.job_id = new.id
       and exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                    where acceptance.document_id = document.id)
     order by document.version desc
     limit 1;
    v_service_days := coalesce(v_accepted_days, v_service_days);
    v_parts_months := coalesce(v_accepted_months, v_parts_months);
  end if;

  insert into public.mechanic_job_delivery_events (
    tenant_id,
    job_id,
    event_kind,
    occurred_at,
    actor_id,
    starts_warranty_window,
    warranty_days_snapshot,
    warranty_started_at,
    warranty_expires_at,
    parts_warranty_months_snapshot,
    parts_warranty_expires_at,
    source,
    operation_key,
    metadata
  ) values (
    new.tenant_id,
    new.id,
    case when v_has_delivery then 'redelivered' else 'delivered' end,
    v_occurred_at,
    auth.uid(),
    v_starts_warranty,
    case when v_starts_warranty then v_service_days else null end,
    case when v_starts_warranty then v_occurred_at else null end,
    case when v_starts_warranty
      then v_occurred_at + make_interval(days => v_service_days)
      else null
    end,
    case when v_starts_warranty then v_parts_months else null end,
    case when v_starts_warranty
      then v_occurred_at + make_interval(months => v_parts_months)
      else null
    end,
    'status_transition',
    format(
      'delivery:auto:%s:%s:%s',
      new.id,
      txid_current(),
      gen_random_uuid()
    ),
    jsonb_build_object(
      'legacy_status', new.status,
      'custom_status_id', new.status_id,
      'warranty_reset', v_starts_warranty,
      'workflow_kind', new.workflow_kind,
      'sale_collection', new.workflow_kind = 'sale'
    )
  )
  returning id into v_event_id;

  if v_starts_warranty then
    begin
      perform public.create_job_delivery_document_internal(v_event_id);
    exception when others then
      -- La bici ya se entregó: el comprobante se arma después, a pedido
      -- (ensure_job_delivery_document_v1).
      raise warning 'delivery document for job % not created: %', new.id, sqlerrm;
    end;
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.phone_handoff_json_internal(p_handoff phone_handoffs)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'id', p_handoff.id, 'kind', p_handoff.kind, 'bikeId', p_handoff.bike_id, 'customerId', p_handoff.customer_id,
    'customerName', (select c.name from public.customers c where c.id = p_handoff.customer_id and c.tenant_id = p_handoff.tenant_id),
    'canReview', p_handoff.can_review,
    -- El trabajo ya guardado: la firma se abre con él.
    'jobId', (select job_bike.job_id from public.mechanic_job_bikes job_bike
               where job_bike.id = p_handoff.job_bike_id and job_bike.tenant_id = p_handoff.tenant_id),
    'canSign', p_handoff.can_review and public.workshop_reception_on_internal(p_handoff.tenant_id,
      (select c.phone from public.customers c where c.id = p_handoff.customer_id and c.tenant_id = p_handoff.tenant_id)), 'setId', p_handoff.set_id, 'jobBikeId', p_handoff.job_bike_id,
    'toUser', p_handoff.to_user, 'createdAt', p_handoff.created_at, 'rang', p_handoff.rang, 'said', p_handoff.said,
    'state', case when p_handoff.state not in ('done', 'back') and p_handoff.created_at < clock_timestamp() - interval '12 hours'
                  then 'back' else p_handoff.state end)
$function$;

CREATE OR REPLACE FUNCTION public.update_workshop_customer_notice_settings_v1(p_tenant_id uuid, p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_service integer;
  v_parts integer;
  v_key text;
  v_value text;
  v_was text;
begin
  if not public.can_edit_tenant_settings(p_tenant_id) then
    raise exception 'workshop_notices_not_allowed' using errcode = '42501';
  end if;
  if p_settings is null or jsonb_typeof(p_settings) <> 'object' then
    raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'settings';
  end if;

  if p_settings ? 'email_enabled' then
    if jsonb_typeof(p_settings->'email_enabled') <> 'boolean' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'email_enabled';
    end if;
  end if;
  if p_settings ? 'whatsapp_enabled' then
    if jsonb_typeof(p_settings->'whatsapp_enabled') <> 'boolean' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'whatsapp_enabled';
    end if;
  end if;
  if p_settings ? 'reminders_mode' then
    if jsonb_typeof(p_settings->'reminders_mode') <> 'string'
       or p_settings->>'reminders_mode' not in ('shadow', 'on', 'off') then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'reminders_mode';
    end if;
  end if;
  if p_settings ? 'service_warranty_days' then
    if jsonb_typeof(p_settings->'service_warranty_days') <> 'number'
       or (p_settings->>'service_warranty_days') !~ '^[0-9]{1,3}$' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'service_warranty_days';
    end if;
    v_service := (p_settings->>'service_warranty_days')::integer;
    if v_service not between 0 and 365 then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'service_warranty_days';
    end if;
  end if;
  if p_settings ? 'parts_warranty_months' then
    if jsonb_typeof(p_settings->'parts_warranty_months') <> 'number'
       or (p_settings->>'parts_warranty_months') !~ '^[0-9]{1,2}$' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'parts_warranty_months';
    end if;
    v_parts := (p_settings->>'parts_warranty_months')::integer;
    if v_parts not between 0 and 24 then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'parts_warranty_months';
    end if;
  end if;

  -- Los plazos de la recepción (20261224020000): enteros en pesos y en días.
  for v_key, v_service in
    select bounds.key, bounds.high from (values
      ('pickup_free_days', 90), ('storage_daily_amount', 20000), ('storage_cap_amount', 500000)) bounds(key, high)
     where p_settings ? bounds.key
  loop
    if jsonb_typeof(p_settings->v_key) <> 'number'
       or (p_settings->>v_key) !~ '^[0-9]{1,6}$'
       or (p_settings->>v_key)::integer > v_service then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = v_key;
    end if;
  end loop;
  v_service := (p_settings->>'service_warranty_days')::integer;
  if p_settings ? 'reception_mode' and coalesce(p_settings->>'reception_mode', '') not in ('on', 'off') then
    raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'reception_mode';
  end if;
  -- Al encenderla parte de cero: lo que ya está en el taller no entra.
  select btrim(setting.value) into v_was from public.company_settings setting
   where setting.tenant_id = p_tenant_id and setting.key = 'workshop_reception_mode';

  for v_key, v_value in
    select key, value from (values
      ('workshop_notices_email_enabled', p_settings->>'email_enabled'),
      ('workshop_notices_whatsapp_enabled', p_settings->>'whatsapp_enabled'),
      ('workshop_service_warranty_days', v_service::text),
      ('workshop_parts_warranty_months', v_parts::text),
      ('workshop_notice_reminders_mode', p_settings->>'reminders_mode'),
      ('workshop_pickup_free_days', p_settings->>'pickup_free_days'),
      ('workshop_storage_daily_amount', p_settings->>'storage_daily_amount'),
      ('workshop_storage_cap_amount', p_settings->>'storage_cap_amount'),
      ('workshop_reception_mode', p_settings->>'reception_mode'),
      ('workshop_reception_started_at', case when p_settings->>'reception_mode' = 'on' and v_was is distinct from 'on'
        then to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') end)
    ) pair(key, value)
     where value is not null
  loop
    insert into public.company_settings (tenant_id, key, value, updated_at)
    values (p_tenant_id, v_key, v_value, clock_timestamp())
    on conflict (tenant_id, key) do update
       set value = excluded.value, updated_at = excluded.updated_at;
  end loop;

  -- Una tienda que los enciende por primera vez avisa desde ahora, nunca por
  -- lo de antes.
  if (p_settings->>'email_enabled' = 'true' or p_settings->>'whatsapp_enabled' = 'true') then
    insert into public.company_settings (tenant_id, key, value, updated_at)
    values (p_tenant_id, 'workshop_notices_started_at',
            to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
            clock_timestamp())
    on conflict (tenant_id, key) do nothing;
  end if;

  return public.workshop_customer_notice_overview_v1(p_tenant_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_customer_notice_overview_v1(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_settings record;
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'workshop_notices_not_allowed' using errcode = '42501';
  end if;
  select * into v_settings from public.workshop_notice_settings_internal(p_tenant_id);
  return jsonb_build_object(
    'started_at', v_settings.started_at,
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'email_switch', coalesce((
      select btrim(setting.value) <> 'false' from public.company_settings setting
       where setting.tenant_id = p_tenant_id and setting.key = 'workshop_notices_email_enabled'
    ), true),
    'whatsapp_switch', coalesce((
      select btrim(setting.value) <> 'false' from public.company_settings setting
       where setting.tenant_id = p_tenant_id and setting.key = 'workshop_notices_whatsapp_enabled'
    ), true),
    'email_ready', exists (
      select 1 from public.transactional_email_settings email
       where email.tenant_id = p_tenant_id and email.enabled
         and email.delivery_mode = 'send' and email.from_email is not null),
    'reminders_mode', public.workshop_notice_reminders_mode_internal(p_tenant_id),
    'whatsapp_ready', exists (
      select 1 from public.whatsapp_channels channel
       where channel.tenant_id = p_tenant_id and channel.is_active),
    'counts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'kind', kind, 'channel', channel, 'state', state, 'reason', reason, 'count', total)
             order by kind, channel, state, reason)
        from (
          select notice.kind, notice.channel,
                 case when undelivered.id is not null then 'failed' else notice.state end as state,
                 case when undelivered.id is not null then 'not_delivered' else notice.reason end as reason,
                 count(*) as total
            from public.workshop_customer_notices notice
            left join public.messages undelivered
              on notice.state = 'sent'
             and notice.channel = 'whatsapp'
             and undelivered.id = notice.message_id
             and undelivered.tenant_id = notice.tenant_id
             and undelivered.external_status = 'failed'
           where notice.tenant_id = p_tenant_id
             and notice.created_at > clock_timestamp() - interval '30 days'
           group by 1, 2, 3, 4
        ) grouped
    ), '[]'::jsonb),
    'last_sent_at', (
      select max(notice.sent_at) from public.workshop_customer_notices notice
       where notice.tenant_id = p_tenant_id and notice.state = 'sent'),
    'templates', coalesce((
      select jsonb_agg(jsonb_build_object(
               'name', review.template_name, 'status', review.status,
               'category', review.category,
               'rejected_reason', review.rejected_reason, 'checked_at', review.checked_at)
             order by review.template_name)
        from public.whatsapp_template_reviews review
       where review.tenant_id = p_tenant_id
         and review.template_language = 'es_CL'
         and (left(review.template_name, 7) = 'taller_'
              or review.template_name in ('seguimiento_presupuesto_bicicleta', 'bicicleta_lista_retiro'))
    ), '[]'::jsonb),
    'warranty', (
      select jsonb_build_object('service_days', policy.service_days, 'parts_months', policy.parts_months)
        from public.workshop_warranty_policy_v1(p_tenant_id) policy
    ),
    'reception', public.workshop_reception_terms_internal(p_tenant_id) || jsonb_build_object(
      'on', coalesce((
        select btrim(setting.value) = 'on' from public.company_settings setting
         where setting.tenant_id = p_tenant_id and setting.key = 'workshop_reception_mode'), false),
      'received', (
        select count(distinct document.job_id) from public.mechanic_job_reception_documents document
         where document.tenant_id = p_tenant_id and document.created_at > clock_timestamp() - interval '30 days'),
      'accepted', (
        select count(distinct acceptance.job_id) from public.mechanic_job_reception_acceptances acceptance
         where acceptance.tenant_id = p_tenant_id and acceptance.accepted_at > clock_timestamp() - interval '30 days'))
  );
end;
$function$;

create or replace function public.list_my_job_reception_documents_v1(p_tenant_id uuid)
returns jsonb
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  -- La recepción de cada trabajo del cliente: la que aceptó, o la última que se le entregó.
  select coalesce(jsonb_agg(public.job_reception_json_internal(mine) order by mine.created_at desc), '[]'::jsonb)
    from (
      select distinct on (document.job_id) document.*
        from public.mechanic_job_reception_documents document
        join public.mechanic_jobs job on job.id = document.job_id and job.tenant_id = document.tenant_id
        join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
       where document.tenant_id = p_tenant_id
         and auth.uid() is not null
         and customer.auth_user_id = auth.uid()
         and customer.is_active is true
         and public.is_tenant_active(customer.tenant_id)
         and job.deleted_at is null
       order by document.job_id,
                exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                         where acceptance.document_id = document.id) desc,
                document.version desc
    ) mine;
$function$;

-- ---------------------------------------------------------------------------
-- 9. Quién puede llamar qué
-- ---------------------------------------------------------------------------

revoke all on function
  public.company_setting_whole_internal(uuid, text, integer, integer, integer),
  public.workshop_reception_terms_internal(uuid),
  public.workshop_reception_on_internal(uuid, text),
  public.job_reception_applies_internal(public.mechanic_jobs),
  public.keep_reception_record_internal(),
  public.job_asked_for_customer_internal(text),
  public.job_item_ending_internal(public.mechanic_jobs, text, integer),
  public.job_bike_found_internal(public.mechanic_job_bikes),
  public.job_reception_content_internal(public.mechanic_jobs),
  public.job_reception_current_internal(public.mechanic_jobs, uuid),
  public.job_reception_json_internal(public.mechanic_job_reception_documents, text),
  public.accept_job_reception_internal(uuid, text, timestamptz, text, text, text, uuid, uuid, jsonb, uuid),
  public.hand_signature_internal(jsonb),
  public.job_reception_state_internal(public.mechanic_jobs),
  public.job_for_staff_internal(uuid),
  public.job_pickup_free_until_internal(uuid, timestamptz, integer),
  public.job_storage_internal(public.mechanic_jobs, timestamptz),
  public.job_reception_document_token_internal(public.mechanic_job_reception_documents, uuid),
  public.job_reception_waiting_internal(public.mechanic_jobs),
  public.job_reception_reply_copy_internal(uuid, uuid, text, uuid, text, text),
  public.job_reception_send_copy_internal(uuid),
  public.job_reception_v1(uuid),
  public.open_job_reception_v1(uuid),
  public.note_job_arrival_v1(uuid, uuid, text[], text[]),
  public.sign_job_reception_v1(uuid, text, jsonb),
  public.send_job_reception_v1(uuid),
  public.job_storage_v1(uuid),
  public.job_reception_file_kept_v1(uuid, uuid, boolean, text, text, integer),
  public.list_my_job_reception_documents_v1(uuid)
  from public, anon, authenticated, service_role;
grant execute on function
  public.job_reception_v1(uuid),
  public.open_job_reception_v1(uuid),
  public.note_job_arrival_v1(uuid, uuid, text[], text[]),
  public.sign_job_reception_v1(uuid, text, jsonb),
  public.send_job_reception_v1(uuid),
  public.job_storage_v1(uuid),
  public.list_my_job_reception_documents_v1(uuid)
  to authenticated;
grant execute on function public.job_reception_file_kept_v1(uuid, uuid, boolean, text, text, integer) to service_role;

commit;
