-- Mapel sekolah untuk halaman pendaftaran (sebelum pengguna login).
-- Tabel public.subjects dikunci RLS hanya untuk role authenticated, sehingga
-- query langsung dari halaman daftar (role anon) selalu mengembalikan kosong.
-- RPC ini hanya membuka daftar mapel aktif milik sekolah aktif tertentu.

create or replace function public.get_school_subjects_for_registration(
  p_school_id uuid
)
returns table (id text, name text, is_active boolean)
language sql
security definer
stable
set search_path = public, pg_temp
as $$
  select
    s.id::text,
    s.name::text,
    coalesce(s.is_active, true)
  from public.subjects s
  join public.schools sc on sc.id = s.school_id
  where s.school_id = p_school_id
    and lower(coalesce(sc.status, 'active')) = 'active'
  order by s.name asc;
$$;

revoke all on function public.get_school_subjects_for_registration(uuid) from public;
grant execute on function public.get_school_subjects_for_registration(uuid) to anon, authenticated;
