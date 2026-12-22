-- Nama panggilan siswa disimpan terpisah dari nama lengkap (kolom name).
ALTER TABLE public.students
ADD COLUMN IF NOT EXISTS nickname TEXT;

COMMENT ON COLUMN public.students.nickname IS 'Nama panggilan siswa, opsional. Ditampilkan sebagai "Nama Lengkap (Nama Panggilan)".';

NOTIFY pgrst, 'reload schema';
