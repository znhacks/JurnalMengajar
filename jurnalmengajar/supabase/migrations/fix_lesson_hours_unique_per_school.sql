-- ====================================================================
-- PERBAIKAN: NOMOR JAM PELAJARAN HARUS UNIK PER SEKOLAH, BUKAN GLOBAL
-- ====================================================================
-- Masalah: constraint lama "lesson_hours_teaching_hour_key" unik pada
-- kolom teaching_hour saja. Akibatnya sekolah lain tidak bisa memiliki
-- jam pelajaran dengan nomor yang sama, dan muncul error:
--   duplicate key value violates unique constraint
--   "lesson_hours_teaching_hour_key"
-- ====================================================================

-- 1. Hapus constraint unik global yang sudah diketahui namanya.
ALTER TABLE public.lesson_hours
    DROP CONSTRAINT IF EXISTS lesson_hours_teaching_hour_key;

-- 2. Hapus unique index sisa, bila constraint dibuat manual dengan
--    CREATE UNIQUE INDEX (bukan sebagai constraint).
DROP INDEX IF EXISTS public.lesson_hours_teaching_hour_key;

-- 3. Sapu bersih constraint/index unik lain yang hanya berisi kolom
--    teaching_hour. Nama bisa berbeda tergantung cara tabel dibuat,
--    jadi dicari dinamis dari katalog Postgres.
DO $$
DECLARE
    con RECORD;
BEGIN
    FOR con IN
        SELECT c.conname
        FROM pg_constraint c
        JOIN pg_class t ON t.oid = c.conrelid
        JOIN pg_namespace n ON n.oid = t.relnamespace
        WHERE n.nspname = 'public'
          AND t.relname = 'lesson_hours'
          AND c.contype = 'u'
          AND (
              SELECT array_agg(a.attname::text ORDER BY a.attname)
              FROM pg_attribute a
              WHERE a.attrelid = c.conrelid
                AND a.attnum = ANY(c.conkey)
          ) = ARRAY['teaching_hour']::text[]
    LOOP
        EXECUTE format(
            'ALTER TABLE public.lesson_hours DROP CONSTRAINT %I',
            con.conname
        );
        RAISE NOTICE 'Dropped unique constraint %', con.conname;
    END LOOP;
END $$;

DO $$
DECLARE
    idx RECORD;
BEGIN
    FOR idx IN
        SELECT i.indexrelid AS index_oid
        FROM pg_index i
        JOIN pg_class t ON t.oid = i.indrelid
        JOIN pg_namespace n ON n.oid = t.relnamespace
        WHERE n.nspname = 'public'
          AND t.relname = 'lesson_hours'
          AND i.indisunique
          AND NOT i.indisprimary
          AND (
              SELECT array_agg(a.attname::text ORDER BY a.attname)
              FROM pg_attribute a
              WHERE a.attrelid = i.indrelid
                AND a.attnum = ANY(i.indkey)
          ) = ARRAY['teaching_hour']::text[]
    LOOP
        EXECUTE format('DROP INDEX IF EXISTS %s', idx.index_oid::regclass);
        RAISE NOTICE 'Dropped unique index %', idx.index_oid::regclass;
    END LOOP;
END $$;

-- 4. Buat ulang keunikan per sekolah: satu nomor jam hanya boleh ada
--    sekali di sekolah yang sama. COALESCE dipakai agar baris lama yang
--    school_id-nya masih NULL tetap tervalidasi.
CREATE UNIQUE INDEX IF NOT EXISTS lesson_hours_school_teaching_hour_key
    ON public.lesson_hours (
        COALESCE(school_id, '00000000-0000-0000-0000-000000000000'::uuid),
        teaching_hour
    );
