-- VitroCorp Academy — certificate lifecycle (ISSUE / REVOKE / REISSUE)
-- PRODUCTION RELEASE CANDIDATE — DO NOT APPLY until migration history is reconciled
-- and the Production change is explicitly authorized.
-- Generated with Supabase CLI 3.4.0 migration new on 2026-12-29.
-- Functional SQL body is derived from the Restore-Test candidate:
--   SHA-256 8e6cbc9f8eae7059470edd3cf1ceb7d2f87ad0b9601968f284ec3eaea27ab460
-- That candidate was applied and functionally tested only in isolated local Restore-Test.
-- Production compatibility was checked using read-only catalog queries on 2026-12-29;
-- this migration has NOT been applied there.
-- Does not modify courses, lessons, payments, enrollments, assignments, assessments,
-- Storage, or existing certificate rows.
--
-- Eligibility: active/current enrollment; published course; all published lessons;
-- latest submission per published assignment >=70%; latest attempt of each published
-- current assessment meets its configured passing_score.
-- Lifecycle: one issued certificate per student/course; preserve revoked history;
-- revoke with a reason; issue/reissue through admin-guarded RPCs only.
-- Project Final remains voluntary and is not a required assignment.

-- ---------------------------------------------------------------------------
-- 0. Preflight: required schema, authorization surface, and data consistency.
-- ---------------------------------------------------------------------------
DO $preflight$
DECLARE
  v_missing text;
BEGIN
  IF to_regclass('public.academy_certificates') IS NULL
     OR to_regclass('public.courses') IS NULL
     OR to_regclass('public.course_modules') IS NULL
     OR to_regclass('public.course_lessons') IS NULL
     OR to_regclass('public.enrollments') IS NULL
     OR to_regclass('public.lesson_progress') IS NULL
     OR to_regclass('public.lesson_assignments') IS NULL
     OR to_regclass('public.assignment_submissions') IS NULL
     OR to_regclass('public.lesson_assessments') IS NULL
     OR to_regclass('public.assessment_attempts') IS NULL THEN
    RAISE EXCEPTION 'Certificate preflight: one or more required Academy tables are missing.';
  END IF;

  IF to_regprocedure('private.is_admin()') IS NULL
     OR to_regprocedure('auth.uid()') IS NULL THEN
    RAISE EXCEPTION 'Certificate preflight: private.is_admin() or auth.uid() is missing.';
  END IF;

  IF NOT has_schema_privilege('authenticated', 'private', 'USAGE')
     OR has_schema_privilege('authenticated', 'private', 'CREATE')
     OR has_schema_privilege('anon', 'private', 'USAGE')
     OR has_schema_privilege('anon', 'private', 'CREATE')
     OR NOT has_function_privilege('authenticated', 'private.is_admin()', 'EXECUTE')
     OR has_function_privilege('anon', 'private.is_admin()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Certificate preflight: private schema/function privileges do not match the guarded RPC design.';
  END IF;

  IF to_regprocedure('private.admin_issue_academy_certificate_core(uuid,uuid,text)') IS NOT NULL
     OR to_regprocedure('private.admin_revoke_academy_certificate_core(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'Certificate preflight: a lifecycle core RPC already exists; inspect it before replacing.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'academy_certificates'
      AND c.relrowsecurity IS TRUE
  ) THEN
    RAISE EXCEPTION 'Certificate preflight: RLS must remain enabled on academy_certificates.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'academy_certificates'
      AND policyname = 'Students view their own certificates'
      AND cmd = 'SELECT'
  ) THEN
    RAISE EXCEPTION 'Certificate preflight: expected student-own-certificate SELECT policy is missing.';
  END IF;

  -- Every referenced field is required. Do not silently fall back to older rules.
  SELECT string_agg(required.table_name || '.' || required.column_name, ', ' ORDER BY required.table_name, required.column_name)
    INTO v_missing
  FROM (VALUES
    ('courses','id'), ('courses','title'), ('courses','status'),
    ('course_modules','id'), ('course_modules','course_id'), ('course_modules','is_published'),
    ('course_lessons','id'), ('course_lessons','module_id'), ('course_lessons','is_published'),
    ('enrollments','user_id'), ('enrollments','course_id'), ('enrollments','status'),
    ('enrollments','starts_at'), ('enrollments','expires_at'),
    ('lesson_progress','user_id'), ('lesson_progress','lesson_id'), ('lesson_progress','completed_at'),
    ('lesson_assignments','id'), ('lesson_assignments','lesson_id'),
    ('lesson_assignments','is_published'), ('lesson_assignments','max_score'),
    ('assignment_submissions','assignment_id'), ('assignment_submissions','user_id'),
    ('assignment_submissions','submitted_at'), ('assignment_submissions','status'),
    ('assignment_submissions','score'), ('assignment_submissions','reviewed_by'),
    ('assignment_submissions','reviewed_at'),
    ('lesson_assessments','id'), ('lesson_assessments','lesson_id'),
    ('lesson_assessments','is_published'), ('lesson_assessments','is_current'),
    ('lesson_assessments','max_score'), ('lesson_assessments','passing_score'),
    ('assessment_attempts','assessment_id'), ('assessment_attempts','user_id'),
    ('assessment_attempts','attempt_number'), ('assessment_attempts','status'),
    ('assessment_attempts','score'), ('assessment_attempts','reviewed_by'),
    ('assessment_attempts','reviewed_at'),
    ('academy_certificates','id'), ('academy_certificates','user_id'),
    ('academy_certificates','course_id'), ('academy_certificates','certificate_code'),
    ('academy_certificates','student_name'), ('academy_certificates','course_title'),
    ('academy_certificates','issued_at'), ('academy_certificates','issued_by'),
    ('academy_certificates','status')
  ) AS required(table_name, column_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns AS col
    WHERE col.table_schema = 'public'
      AND col.table_name = required.table_name
      AND col.column_name = required.column_name
  );

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'Certificate preflight: missing required columns: %', v_missing;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint AS con
    WHERE con.conrelid = 'public.academy_certificates'::regclass
      AND con.contype = 'c'
      AND pg_catalog.pg_get_constraintdef(con.oid) ILIKE '%issued%'
      AND pg_catalog.pg_get_constraintdef(con.oid) ILIKE '%revoked%'
  ) THEN
    RAISE EXCEPTION 'Certificate preflight: status CHECK must allow both issued and revoked.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.academy_certificates
    WHERE status = 'issued'
    GROUP BY user_id, course_id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Certificate preflight: duplicate currently-issued certificates exist for a student/course.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'academy_certificates'
      AND cmd IN ('INSERT','UPDATE','DELETE','ALL')
      AND policyname <> 'Admins manage certificates'
  ) THEN
    RAISE EXCEPTION 'Certificate preflight: unexpected certificate DML policy found; inspect it before restricting direct writes.';
  END IF;

  -- A previously migrated Pilot may already have the expected partial index.
  -- If the canonical name exists but points elsewhere, stop rather than overwrite.
  IF to_regclass('public.academy_certificates_one_issued_per_course') IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_index AS idx
      WHERE idx.indexrelid = 'public.academy_certificates_one_issued_per_course'::regclass
        AND idx.indrelid = 'public.academy_certificates'::regclass
        AND idx.indisunique IS TRUE
        AND idx.indpred IS NOT NULL
        AND pg_catalog.regexp_replace(
              pg_catalog.pg_get_expr(idx.indpred, idx.indrelid),
              '[()[:space:]]', '', 'g'
            ) = 'status=''issued''::text'
        AND (
          SELECT pg_catalog.array_agg(att.attname::text ORDER BY key.ordinality)
          FROM unnest(idx.indkey::smallint[]) WITH ORDINALITY AS key(attnum, ordinality)
          JOIN pg_catalog.pg_attribute AS att
            ON att.attrelid = idx.indrelid AND att.attnum = key.attnum
          WHERE key.ordinality <= idx.indnkeyatts
        ) = ARRAY['user_id','course_id']::text[]
    ) THEN
      RAISE EXCEPTION 'Certificate preflight: canonical partial index name exists with an unexpected definition.';
    END IF;
  END IF;
END;
$preflight$;

-- ---------------------------------------------------------------------------
-- 1. Add revocation metadata without changing existing certificate rows.
-- ---------------------------------------------------------------------------
ALTER TABLE public.academy_certificates
  ADD COLUMN IF NOT EXISTS revoked_at timestamptz,
  ADD COLUMN IF NOT EXISTS revoked_by uuid,
  ADD COLUMN IF NOT EXISTS revocation_reason text;

DO $revocation_columns$
DECLARE
  v_attnum smallint;
  v_fk_count integer;
  v_fk_target oid;
  v_fk_delete_action "char";
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='academy_certificates'
      AND column_name='revoked_at' AND data_type='timestamp with time zone'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='academy_certificates'
      AND column_name='revoked_by' AND data_type='uuid'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='academy_certificates'
      AND column_name='revocation_reason' AND data_type='text'
  ) THEN
    RAISE EXCEPTION 'Certificate preflight: existing revocation column has an unexpected type.';
  END IF;

  SELECT attnum INTO v_attnum
  FROM pg_catalog.pg_attribute
  WHERE attrelid = 'public.academy_certificates'::regclass
    AND attname = 'revoked_by' AND NOT attisdropped;

  SELECT count(*) INTO v_fk_count
  FROM pg_catalog.pg_constraint
  WHERE conrelid = 'public.academy_certificates'::regclass
    AND contype = 'f'
    AND conkey = ARRAY[v_attnum]::smallint[];

  IF v_fk_count = 0 THEN
    ALTER TABLE public.academy_certificates
      ADD CONSTRAINT academy_certificates_revoked_by_fkey
      FOREIGN KEY (revoked_by) REFERENCES auth.users(id) ON DELETE RESTRICT;
  ELSIF v_fk_count <> 1 THEN
    RAISE EXCEPTION 'Certificate preflight: revoked_by has more than one foreign key; inspect it manually.';
  ELSE
    SELECT confrelid, confdeltype
      INTO v_fk_target, v_fk_delete_action
    FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.academy_certificates'::regclass
      AND contype = 'f'
      AND conkey = ARRAY[v_attnum]::smallint[];

    IF v_fk_target IS DISTINCT FROM 'auth.users'::regclass::oid
       OR v_fk_delete_action IS DISTINCT FROM 'r' THEN
      RAISE EXCEPTION 'Certificate preflight: revoked_by has an unexpected foreign key; expected auth.users ON DELETE RESTRICT.';
    END IF;
  END IF;
END;
$revocation_columns$;

-- ---------------------------------------------------------------------------
-- 2. Replace permanent user/course uniqueness with issued-only uniqueness.
--    Keep the independent unique certificate_code constraint untouched.
-- ---------------------------------------------------------------------------
ALTER TABLE public.academy_certificates
  DROP CONSTRAINT IF EXISTS academy_certificates_user_id_course_id_key;

DO $unique_guard$
DECLARE
  v_index record;
  v_columns text[];
BEGIN
  -- Catch differently named full unique constraints/indexes that would still
  -- prevent a second certificate after the first one is revoked.
  FOR v_index IN
    SELECT idx.indexrelid, idx.indrelid, idx.indkey, idx.indnkeyatts
    FROM pg_catalog.pg_index AS idx
    WHERE idx.indrelid = 'public.academy_certificates'::regclass
      AND idx.indisunique IS TRUE
      AND idx.indpred IS NULL
  LOOP
    SELECT pg_catalog.array_agg(att.attname::text ORDER BY key.ordinality)
      INTO v_columns
    FROM unnest(v_index.indkey::smallint[]) WITH ORDINALITY AS key(attnum, ordinality)
    JOIN pg_catalog.pg_attribute AS att
      ON att.attrelid = v_index.indrelid AND att.attnum = key.attnum
    WHERE key.ordinality <= v_index.indnkeyatts;

    IF v_columns = ARRAY['user_id','course_id']::text[]
       OR v_columns = ARRAY['course_id','user_id']::text[] THEN
      RAISE EXCEPTION 'Certificate migration stopped: another unconditional unique index still covers user_id/course_id. Inspect index %.', v_index.indexrelid::regclass;
    END IF;
  END LOOP;

  IF EXISTS (
    SELECT 1 FROM public.academy_certificates
    WHERE status = 'issued'
    GROUP BY user_id, course_id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Certificate migration stopped: duplicate issued rows appeared before partial index creation.';
  END IF;
END;
$unique_guard$;

CREATE UNIQUE INDEX IF NOT EXISTS academy_certificates_one_issued_per_course
  ON public.academy_certificates (user_id, course_id)
  WHERE status = 'issued';

-- ---------------------------------------------------------------------------
-- 3. Restrict direct writes at BOTH the grant and RLS layers.
--    Students/admins retain SELECT; write operations go through guarded RPCs.
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Admins manage certificates" ON public.academy_certificates;
DROP POLICY IF EXISTS "Admins read all certificates" ON public.academy_certificates;
CREATE POLICY "Admins read all certificates"
ON public.academy_certificates
FOR SELECT TO authenticated
USING ((SELECT private.is_admin()));

REVOKE ALL PRIVILEGES ON TABLE public.academy_certificates FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON TABLE public.academy_certificates FROM authenticated;
GRANT SELECT ON TABLE public.academy_certificates TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Issuance: latest submission + latest attempt of the current assessment.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.admin_issue_academy_certificate_core(
  p_user_id uuid,
  p_course_id uuid,
  p_student_name text
)
RETURNS TABLE(id uuid, certificate_code text, issued_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_total integer;
  v_completed integer;
  v_course_title text;
  v_id uuid;
  v_code text;
  v_issued timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT private.is_admin() THEN
    RAISE EXCEPTION 'No autorizado para emitir certificados.';
  END IF;

  IF p_user_id IS NULL OR p_course_id IS NULL THEN
    RAISE EXCEPTION 'El estudiante y el curso son obligatorios.';
  END IF;

  IF nullif(pg_catalog.btrim(p_student_name), '') IS NULL THEN
    RAISE EXCEPTION 'El nombre del estudiante es obligatorio.';
  END IF;

  -- Serialize issue/reissue for this student/course pair.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(p_user_id::text),
    pg_catalog.hashtext(p_course_id::text)
  );

  -- Idempotent: never create a duplicate while a valid issued row exists.
  SELECT certificate.id, certificate.certificate_code, certificate.issued_at
    INTO v_id, v_code, v_issued
  FROM public.academy_certificates AS certificate
  WHERE certificate.user_id = p_user_id
    AND certificate.course_id = p_course_id
    AND certificate.status = 'issued'
  FOR UPDATE;

  IF FOUND THEN
    RETURN QUERY SELECT v_id, v_code, v_issued;
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.enrollments AS enrollment
    WHERE enrollment.user_id = p_user_id
      AND enrollment.course_id = p_course_id
      AND enrollment.status = 'active'
      AND (enrollment.starts_at IS NULL OR enrollment.starts_at <= pg_catalog.now())
      AND (enrollment.expires_at IS NULL OR enrollment.expires_at > pg_catalog.now())
  ) THEN
    RAISE EXCEPTION 'El estudiante no tiene una matrícula activa y vigente.';
  END IF;

  SELECT course.title
    INTO v_course_title
  FROM public.courses AS course
  WHERE course.id = p_course_id
    AND course.status = 'published';

  IF v_course_title IS NULL THEN
    RAISE EXCEPTION 'El curso debe estar publicado para emitir certificados.';
  END IF;

  SELECT count(*) INTO v_total
  FROM public.course_lessons AS lesson
  JOIN public.course_modules AS module ON module.id = lesson.module_id
  WHERE module.course_id = p_course_id
    AND module.is_published IS TRUE
    AND lesson.is_published IS TRUE;

  IF v_total = 0 THEN
    RAISE EXCEPTION 'El curso no tiene sesiones publicadas.';
  END IF;

  SELECT count(DISTINCT progress.lesson_id) INTO v_completed
  FROM public.lesson_progress AS progress
  JOIN public.course_lessons AS lesson ON lesson.id = progress.lesson_id
  JOIN public.course_modules AS module ON module.id = lesson.module_id
  WHERE progress.user_id = p_user_id
    AND progress.completed_at IS NOT NULL
    AND module.course_id = p_course_id
    AND module.is_published IS TRUE
    AND lesson.is_published IS TRUE;

  IF v_completed < v_total THEN
    RAISE EXCEPTION 'No se puede emitir: el estudiante aún no ha completado todas las sesiones.';
  END IF;

  -- The latest submission is decisive. A previous pass cannot override a later
  -- pending or failed submission. submitted_at is the primary chronology key.
  IF EXISTS (
    SELECT 1
    FROM public.lesson_assignments AS assignment
    JOIN public.course_lessons AS lesson ON lesson.id = assignment.lesson_id
    JOIN public.course_modules AS module ON module.id = lesson.module_id
    WHERE module.course_id = p_course_id
      AND module.is_published IS TRUE
      AND lesson.is_published IS TRUE
      AND assignment.is_published IS TRUE
      AND NOT EXISTS (
        SELECT 1
        FROM (
          SELECT submission.status, submission.score,
                 submission.reviewed_by, submission.reviewed_at
          FROM public.assignment_submissions AS submission
          WHERE submission.assignment_id = assignment.id
            AND submission.user_id = p_user_id
          ORDER BY submission.submitted_at DESC NULLS LAST, submission.id DESC
          LIMIT 1
        ) AS latest
        WHERE latest.status = 'reviewed'
          AND latest.reviewed_by IS NOT NULL
          AND latest.reviewed_at IS NOT NULL
          AND latest.score IS NOT NULL
          AND latest.score >= assignment.max_score * 0.70
      )
  ) THEN
    RAISE EXCEPTION 'No se puede emitir: la última entrega de una o más tareas publicadas no está aprobada con al menos 70 por ciento.';
  END IF;

  -- Only the current published assessment counts. Its latest numbered attempt
  -- decides eligibility; archived-version passes are deliberately ignored.
  IF EXISTS (
    SELECT 1
    FROM public.lesson_assessments AS assessment
    JOIN public.course_lessons AS lesson ON lesson.id = assessment.lesson_id
    JOIN public.course_modules AS module ON module.id = lesson.module_id
    WHERE module.course_id = p_course_id
      AND module.is_published IS TRUE
      AND lesson.is_published IS TRUE
      AND assessment.is_published IS TRUE
      AND assessment.is_current IS TRUE
      AND (
        assessment.passing_score IS NULL
        OR assessment.max_score IS NULL
        OR assessment.passing_score < 0
        OR assessment.passing_score > assessment.max_score
        OR NOT EXISTS (
          SELECT 1
          FROM (
            SELECT attempt.status, attempt.score,
                   attempt.reviewed_by, attempt.reviewed_at
            FROM public.assessment_attempts AS attempt
            WHERE attempt.assessment_id = assessment.id
              AND attempt.user_id = p_user_id
            ORDER BY attempt.attempt_number DESC NULLS LAST, attempt.id DESC
            LIMIT 1
          ) AS latest
          WHERE latest.status = 'reviewed'
            AND latest.reviewed_by IS NOT NULL
            AND latest.reviewed_at IS NOT NULL
            AND latest.score IS NOT NULL
            AND latest.score >= assessment.passing_score
        )
      )
  ) THEN
    RAISE EXCEPTION 'No se puede emitir: el último intento de una evaluación vigente no alcanza su nota mínima configurada.';
  END IF;

  INSERT INTO public.academy_certificates (
    user_id, course_id, student_name, course_title, issued_by
  )
  VALUES (
    p_user_id, p_course_id, pg_catalog.btrim(p_student_name),
    v_course_title, auth.uid()
  )
  ON CONFLICT (user_id, course_id) WHERE status = 'issued'
  DO NOTHING
  RETURNING academy_certificates.id,
            academy_certificates.certificate_code,
            academy_certificates.issued_at
  INTO v_id, v_code, v_issued;

  -- Defensive fallback for an insert made concurrently outside this RPC.
  IF v_id IS NULL THEN
    SELECT certificate.id, certificate.certificate_code, certificate.issued_at
      INTO v_id, v_code, v_issued
    FROM public.academy_certificates AS certificate
    WHERE certificate.user_id = p_user_id
      AND certificate.course_id = p_course_id
      AND certificate.status = 'issued'
    FOR UPDATE;
  END IF;

  IF v_id IS NULL THEN
    RAISE EXCEPTION 'No se pudo confirmar la emisión del certificado.';
  END IF;

  RETURN QUERY SELECT v_id, v_code, v_issued;
END;
$function$;

-- Public PostgREST name remains compatible; privileged work stays in private.
CREATE OR REPLACE FUNCTION public.admin_issue_academy_certificate(
  p_user_id uuid, p_course_id uuid, p_student_name text
)
RETURNS TABLE(id uuid, certificate_code text, issued_at timestamptz)
LANGUAGE sql
SECURITY INVOKER
SET search_path TO ''
AS $wrapper$
  SELECT * FROM private.admin_issue_academy_certificate_core(
    p_user_id, p_course_id, p_student_name
  );
$wrapper$;

-- ---------------------------------------------------------------------------
-- 5. Revocation: retain row/code, require reason, serialize with issuance.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.admin_revoke_academy_certificate_core(
  p_certificate_id uuid,
  p_reason text
)
RETURNS TABLE(id uuid, certificate_code text, status text, revoked_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid;
  v_course_id uuid;
  v_id uuid;
  v_code text;
  v_status text;
  v_revoked_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT private.is_admin() THEN
    RAISE EXCEPTION 'No autorizado para revocar certificados.';
  END IF;

  IF p_certificate_id IS NULL THEN
    RAISE EXCEPTION 'El certificado es obligatorio.';
  END IF;

  IF nullif(pg_catalog.btrim(p_reason), '') IS NULL THEN
    RAISE EXCEPTION 'El motivo de revocación es obligatorio.';
  END IF;

  -- Read identity first without a row lock, then take the same advisory lock
  -- used by issuance. The final UPDATE rechecks status='issued'.
  SELECT certificate.user_id, certificate.course_id
    INTO v_user_id, v_course_id
  FROM public.academy_certificates AS certificate
  WHERE certificate.id = p_certificate_id
    AND certificate.status = 'issued';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Certificado inexistente o ya revocado.';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(v_user_id::text),
    pg_catalog.hashtext(v_course_id::text)
  );

  UPDATE public.academy_certificates AS certificate
     SET status = 'revoked',
         revoked_at = pg_catalog.now(),
         revoked_by = auth.uid(),
         revocation_reason = pg_catalog.btrim(p_reason)
   WHERE certificate.id = p_certificate_id
     AND certificate.status = 'issued'
  RETURNING certificate.id, certificate.certificate_code,
            certificate.status, certificate.revoked_at
       INTO v_id, v_code, v_status, v_revoked_at;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'El certificado ya fue revocado o dejó de estar vigente.';
  END IF;

  RETURN QUERY SELECT v_id, v_code, v_status, v_revoked_at;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_revoke_academy_certificate(
  p_certificate_id uuid, p_reason text
)
RETURNS TABLE(id uuid, certificate_code text, status text, revoked_at timestamptz)
LANGUAGE sql
SECURITY INVOKER
SET search_path TO ''
AS $wrapper$
  SELECT * FROM private.admin_revoke_academy_certificate_core(
    p_certificate_id, p_reason
  );
$wrapper$;

-- ---------------------------------------------------------------------------
-- 6. RPC permissions. Public wrappers are invoker-only; private cores are guarded.
-- ---------------------------------------------------------------------------
REVOKE ALL ON FUNCTION private.admin_issue_academy_certificate_core(uuid, uuid, text)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.admin_issue_academy_certificate_core(uuid, uuid, text)
  TO authenticated;

REVOKE ALL ON FUNCTION private.admin_revoke_academy_certificate_core(uuid, text)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.admin_revoke_academy_certificate_core(uuid, text)
  TO authenticated;

REVOKE ALL ON FUNCTION public.admin_issue_academy_certificate(uuid, uuid, text)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.admin_issue_academy_certificate(uuid, uuid, text)
  TO authenticated;

REVOKE ALL ON FUNCTION public.admin_revoke_academy_certificate(uuid, text)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.admin_revoke_academy_certificate(uuid, text)
  TO authenticated;

-- Fail closed if direct data writes or public SECURITY DEFINER wrappers remain.
DO $postflight$
BEGIN
  IF has_table_privilege('authenticated', 'public.academy_certificates', 'INSERT')
     OR has_table_privilege('authenticated', 'public.academy_certificates', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.academy_certificates', 'DELETE')
     OR has_table_privilege('anon', 'public.academy_certificates', 'SELECT')
     OR has_function_privilege('anon', 'public.admin_issue_academy_certificate(uuid,uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_revoke_academy_certificate(uuid,text)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.admin_issue_academy_certificate(uuid,uuid,text)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.admin_revoke_academy_certificate(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Certificate postflight: unexpected direct table or RPC privileges remain.';
  END IF;

  IF (SELECT prosecdef FROM pg_catalog.pg_proc
      WHERE oid = 'public.admin_issue_academy_certificate(uuid,uuid,text)'::regprocedure)
     OR (SELECT prosecdef FROM pg_catalog.pg_proc
      WHERE oid = 'public.admin_revoke_academy_certificate(uuid,text)'::regprocedure) THEN
    RAISE EXCEPTION 'Certificate postflight: public wrapper must remain SECURITY INVOKER.';
  END IF;
END;
$postflight$;

NOTIFY pgrst, 'reload schema';
