-- Cada copia de toda la base deja dicho cuándo quedó.
--
-- Configuración decía «hace 10 días · sin respaldo automático», en naranjo, con una copia de hace dos: la de toda la base la
-- hace GitHub cada tres días (.github/workflows/database-backup.yml) y la guarda allá, y el ERP sólo miraba la que se hace a
-- mano. Ahora, al terminar, la copia lo anota aquí (`scripts/db/backup_note.sh`), y si no salió, también.
--
-- Se anota cuándo, si quedó y cuánto pesa. Ni dónde está ni con qué se abre. No lleva taller: es una sola, de toda la base.
--
-- Contrato: docs/runbooks/DATABASE_BACKUP_AND_RESTORE.md. Prueba: supabase/tests/a_copy_says_when_it_was_kept.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231227000_a_copy_says_when_it_was_kept.sql

begin;

set local lock_timeout = '3s';

create table public.whole_base_copies (
  at timestamptz primary key default clock_timestamp(),
  kept boolean not null,
  kilobytes integer check (kilobytes > 0),
  check (kept or kilobytes is null)
);
comment on table public.whole_base_copies is
  'Cuándo quedó cada copia de toda la base, y cuáles no salieron (20261231227000). Las copias están fuera de aquí.';
alter table public.whole_base_copies enable row level security;
revoke all on public.whole_base_copies from public, anon, authenticated, service_role;

-- La llama sólo quien hace la copia, que entra como dueño de la base.
create function public.whole_base_copy_note_internal(p_kept boolean, p_kilobytes integer default null)
returns timestamptz language sql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  insert into public.whole_base_copies (kept, kilobytes) values (p_kept, case when p_kept then nullif(p_kilobytes, 0) end) returning at
$$;
revoke all on function public.whole_base_copy_note_internal(boolean, integer) from public, anon, authenticated, service_role;

-- La última que quedó. La que no salió, sólo si después no hubo una buena.
create function public.whole_base_copies_v1()
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
  good public.whole_base_copies%rowtype;
begin
  if shop is null or not public.can_edit_tenant_settings(shop) then
    raise exception 'whole_base_copies_forbidden' using errcode = '42501';
  end if;
  select * into good from public.whole_base_copies c where c.kept order by c.at desc limit 1;
  return jsonb_strip_nulls(jsonb_build_object('last', good.at, 'kilobytes', good.kilobytes,
    'failed', (select max(c.at) from public.whole_base_copies c where not c.kept and (good.at is null or c.at > good.at))));
end
$$;
revoke all on function public.whole_base_copies_v1() from public, anon, authenticated, service_role;
grant execute on function public.whole_base_copies_v1() to authenticated;

-- Las diez que están guardadas en GitHub el 30-12-2026, con la hora y el tamaño que GitHub dice.
insert into public.whole_base_copies (at, kept, kilobytes) values
  ('2026-12-02 04:51:15+00', true, 47951), ('2026-12-04 16:14:46+00', true, 48645), ('2026-12-07 21:02:54+00', true, 49662),
  ('2026-12-11 00:31:13+00', true, 50636), ('2026-12-13 23:07:06+00', true, 52708), ('2026-12-16 18:17:19+00', true, 54113),
  ('2026-12-19 13:33:04+00', true, 57611), ('2026-12-22 15:17:02+00', true, 66357), ('2026-12-25 15:05:05+00', true, 68632),
  ('2026-12-28 18:11:00+00', true, 69259);

notify pgrst, 'reload schema';
commit;
