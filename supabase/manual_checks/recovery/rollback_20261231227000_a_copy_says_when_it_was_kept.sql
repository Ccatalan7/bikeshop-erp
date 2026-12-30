begin;
drop function if exists public.whole_base_copies_v1();
drop function if exists public.whole_base_copy_note_internal(boolean, integer);
drop table if exists public.whole_base_copies;
notify pgrst, 'reload schema';
commit;
