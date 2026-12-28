-- VitroCorp Academy — assessment versioning only.
-- Release candidate: passed isolated replay and read-only Production preflight.
-- No remote project is changed automatically by this file or by the PR.
-- Apply only to an explicitly authorized target after its project-specific preflight
-- and coordinated UI deployment sequence. Do not use db push while migration
-- history in this repository remains unreconciled.
-- Scope: lesson_assessments, assessment_attempts, assessment_questions,
-- the attempt-number trigger/RLS policy, and the admin save RPC.
-- Excludes certificates, payments, Storage, virtual resources and DBClass seeds.
-- Existing attempts are preserved and backfilled as attempt_number = 1.
-- Current assessment total remains 3 points, matching the live schema contract.

BEGIN;

-- Fail closed against schema drift or a partial prior installation.
DO $preflight$
DECLARE
  v_missing text;
BEGIN
  IF to_regclass('public.lesson_assessments') IS NULL
     OR to_regclass('public.assessment_attempts') IS NULL
     OR to_regclass('public.assessment_questions') IS NULL
     OR to_regclass('public.assessment_answer_keys') IS NULL
     OR to_regclass('public.course_lessons') IS NULL
     OR to_regclass('public.course_modules') IS NULL
     OR to_regclass('public.courses') IS NULL
     OR to_regclass('public.enrollments') IS NULL
     OR to_regprocedure('private.is_admin()') IS NULL
     OR to_regprocedure('auth.uid()') IS NULL THEN
    RAISE EXCEPTION 'Assessment versioning preflight: required Academy objects are missing.';
  END IF;

  SELECT string_agg(required.table_name || '.' || required.column_name, ', ')
    INTO v_missing
  FROM (VALUES
    ('lesson_assessments','id'), ('lesson_assessments','lesson_id'),
    ('lesson_assessments','max_score'), ('lesson_assessments','is_published'),
    ('assessment_attempts','id'), ('assessment_attempts','assessment_id'),
    ('assessment_attempts','user_id'), ('assessment_attempts','status'),
    ('assessment_attempts','score'), ('assessment_attempts','reviewed_by'),
    ('assessment_attempts','reviewed_at'), ('assessment_attempts','feedback'),
    ('assessment_questions','id'), ('assessment_questions','assessment_id'),
    ('assessment_questions','points'), ('assessment_answer_keys','question_id')
  ) AS required(table_name, column_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns AS col
    WHERE col.table_schema = 'public'
      AND col.table_name = required.table_name
      AND col.column_name = required.column_name
  );

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'Assessment versioning preflight: missing columns: %', v_missing;
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND ((table_name = 'lesson_assessments'
        AND column_name IN ('max_attempts','passing_score','version_number','is_current'))
       OR (table_name = 'assessment_attempts' AND column_name = 'attempt_number'))
  ) THEN
    RAISE EXCEPTION 'Assessment versioning preflight: a versioning column already exists; inspect partial installation before proceeding.';
  END IF;

  IF to_regprocedure('private.assign_academy_assessment_attempt_number()') IS NOT NULL
     OR to_regprocedure('public.admin_save_academy_assessment(uuid,uuid,text,text,integer,numeric,boolean,jsonb)') IS NOT NULL
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_trigger
       WHERE tgrelid = 'public.assessment_attempts'::regclass
         AND tgname = 'academy_assessment_attempt_number_guard'
         AND NOT tgisinternal
     ) THEN
    RAISE EXCEPTION 'Assessment versioning preflight: trigger/function already exists; inspect partial installation before proceeding.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.lesson_assessments'::regclass
      AND conname = 'lesson_assessments_lesson_id_key'
      AND contype = 'u'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.lesson_assessments'::regclass
      AND conname = 'lesson_assessments_max_score_check'
      AND contype = 'c'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.assessment_attempts'::regclass
      AND conname = 'assessment_attempts_assessment_id_user_id_key'
      AND contype = 'u'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.assessment_questions'::regclass
      AND conname = 'assessment_questions_points_check'
      AND contype = 'c'
  ) THEN
    RAISE EXCEPTION 'Assessment versioning preflight: expected Production-compatible constraints do not match.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.assessment_questions WHERE points <= 0
  ) THEN
    RAISE EXCEPTION 'Assessment versioning preflight: existing question points violate the new positive-points rule.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.lesson_assessments WHERE max_score <> 3
  ) THEN
    RAISE EXCEPTION 'Assessment versioning preflight: current assessments do not match the three-point contract.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'assessment_attempts'
      AND policyname = 'Students submit own assessment attempts'
      AND cmd = 'INSERT'
  ) THEN
    RAISE EXCEPTION 'Assessment versioning preflight: expected student INSERT policy is missing.';
  END IF;
END;
$preflight$;

-- 1. Version metadata. Existing lesson_assessments become version 1/current;
-- existing assessment_attempts become attempt 1 by the NOT NULL default.
ALTER TABLE public.lesson_assessments
  ADD COLUMN max_attempts integer NOT NULL DEFAULT 1,
  ADD COLUMN passing_score numeric NOT NULL DEFAULT 2,
  ADD COLUMN version_number integer NOT NULL DEFAULT 1,
  ADD COLUMN is_current boolean NOT NULL DEFAULT true;

ALTER TABLE public.lesson_assessments
  DROP CONSTRAINT lesson_assessments_lesson_id_key,
  ADD CONSTRAINT lesson_assessments_max_attempts_check
    CHECK (max_attempts BETWEEN 1 AND 20),
  ADD CONSTRAINT lesson_assessments_version_number_check
    CHECK (version_number >= 1),
  ADD CONSTRAINT lesson_assessments_passing_score_check
    CHECK (
      passing_score >= (pg_catalog.ceil((max_score * 200) / 3) / 100)
      AND passing_score <= max_score
    );

CREATE UNIQUE INDEX lesson_assessments_one_current_per_lesson
  ON public.lesson_assessments (lesson_id)
  WHERE is_current IS TRUE;

ALTER TABLE public.assessment_questions
  DROP CONSTRAINT assessment_questions_points_check,
  ADD CONSTRAINT assessment_questions_points_positive CHECK (points > 0);

ALTER TABLE public.assessment_attempts
  ADD COLUMN attempt_number integer NOT NULL DEFAULT 1;

ALTER TABLE public.assessment_attempts
  DROP CONSTRAINT assessment_attempts_assessment_id_user_id_key,
  ADD CONSTRAINT assessment_attempts_attempt_number_check CHECK (attempt_number >= 1),
  ADD CONSTRAINT assessment_attempts_assessment_user_attempt_key
    UNIQUE (assessment_id, user_id, attempt_number);

-- 2. Assign attempt numbers while serializing submissions for the same assessment.
CREATE OR REPLACE FUNCTION private.assign_academy_assessment_attempt_number()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_max_attempts integer;
  v_passing_score numeric;
  v_previous public.assessment_attempts%ROWTYPE;
  v_next_attempt integer;
BEGIN
  IF auth.uid() IS NULL OR NEW.user_id IS DISTINCT FROM (SELECT auth.uid()) THEN
    RAISE EXCEPTION 'El intento debe pertenecer al usuario autenticado.'
      USING ERRCODE = '42501';
  END IF;

  SELECT assessment.max_attempts, assessment.passing_score
    INTO v_max_attempts, v_passing_score
  FROM public.lesson_assessments AS assessment
  WHERE assessment.id = NEW.assessment_id
    AND assessment.is_current IS TRUE
    AND assessment.is_published IS TRUE
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La evaluación no está publicada o ya no es la versión activa.';
  END IF;

  SELECT attempt.*
    INTO v_previous
  FROM public.assessment_attempts AS attempt
  WHERE attempt.assessment_id = NEW.assessment_id
    AND attempt.user_id = NEW.user_id
  ORDER BY attempt.attempt_number DESC
  LIMIT 1;

  IF FOUND THEN
    IF v_previous.status = 'submitted' THEN
      RAISE EXCEPTION 'Tu intento anterior sigue pendiente de revisión.';
    END IF;
    IF v_previous.status = 'reviewed'
       AND v_previous.score IS NOT NULL
       AND v_previous.score >= v_passing_score THEN
      RAISE EXCEPTION 'La evaluación ya está aprobada; no se permiten más intentos.';
    END IF;
    v_next_attempt := v_previous.attempt_number + 1;
  ELSE
    v_next_attempt := 1;
  END IF;

  IF v_next_attempt > v_max_attempts THEN
    RAISE EXCEPTION 'Se alcanzó el máximo de % intentos permitidos.', v_max_attempts;
  END IF;

  NEW.attempt_number := v_next_attempt;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.assign_academy_assessment_attempt_number()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS academy_assessment_attempt_number_guard
  ON public.assessment_attempts;
CREATE TRIGGER academy_assessment_attempt_number_guard
  BEFORE INSERT ON public.assessment_attempts
  FOR EACH ROW
  EXECUTE FUNCTION private.assign_academy_assessment_attempt_number();

-- 3. New submissions must target the current published assessment and a valid enrollment.
DROP POLICY IF EXISTS "Students submit own assessment attempts"
  ON public.assessment_attempts;
CREATE POLICY "Students submit own assessment attempts"
  ON public.assessment_attempts
  FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = (SELECT auth.uid())
    AND status = 'submitted'
    AND score IS NULL
    AND reviewed_by IS NULL
    AND feedback IS NULL
    AND reviewed_at IS NULL
    AND EXISTS (
      SELECT 1
      FROM public.lesson_assessments AS assessment
      JOIN public.course_lessons AS lesson ON lesson.id = assessment.lesson_id
      JOIN public.course_modules AS module ON module.id = lesson.module_id
      JOIN public.courses AS course ON course.id = module.course_id
      JOIN public.enrollments AS enrollment ON enrollment.course_id = course.id
      WHERE assessment.id = assessment_attempts.assessment_id
        AND assessment.is_current IS TRUE
        AND assessment.is_published IS TRUE
        AND lesson.is_published IS TRUE
        AND module.is_published IS TRUE
        AND course.status = 'published'
        AND enrollment.user_id = (SELECT auth.uid())
        AND enrollment.status = 'active'
        AND (enrollment.starts_at IS NULL OR enrollment.starts_at <= CURRENT_TIMESTAMP)
        AND (enrollment.expires_at IS NULL OR enrollment.expires_at > CURRENT_TIMESTAMP)
    )
  );

-- 3a. Students may read only the current published assessment version.
-- The admin FOR ALL policy remains unchanged so administrators can inspect archives.
DROP POLICY IF EXISTS "Enrolled students read published assessments"
  ON public.lesson_assessments;
CREATE POLICY "Enrolled students read published assessments"
  ON public.lesson_assessments
  FOR SELECT
  TO authenticated
  USING (
    is_current IS TRUE
    AND is_published IS TRUE
    AND EXISTS (
      SELECT 1
      FROM public.course_lessons AS lesson
      JOIN public.course_modules AS module ON module.id = lesson.module_id
      JOIN public.courses AS course ON course.id = module.course_id
      JOIN public.enrollments AS enrollment ON enrollment.course_id = course.id
      WHERE lesson.id = lesson_assessments.lesson_id
        AND lesson.is_published IS TRUE
        AND module.is_published IS TRUE
        AND course.status = 'published'
        AND enrollment.user_id = (SELECT auth.uid())
        AND enrollment.status = 'active'
        AND (enrollment.starts_at IS NULL OR enrollment.starts_at <= CURRENT_TIMESTAMP)
        AND (enrollment.expires_at IS NULL OR enrollment.expires_at > CURRENT_TIMESTAMP)
    )
  );

-- 3b. The same current-version gate protects question reads through the Data API.
DROP POLICY IF EXISTS "Enrolled students read assessment questions"
  ON public.assessment_questions;
CREATE POLICY "Enrolled students read assessment questions"
  ON public.assessment_questions
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.lesson_assessments AS assessment
      JOIN public.course_lessons AS lesson ON lesson.id = assessment.lesson_id
      JOIN public.course_modules AS module ON module.id = lesson.module_id
      JOIN public.courses AS course ON course.id = module.course_id
      JOIN public.enrollments AS enrollment ON enrollment.course_id = course.id
      WHERE assessment.id = assessment_questions.assessment_id
        AND assessment.is_current IS TRUE
        AND assessment.is_published IS TRUE
        AND lesson.is_published IS TRUE
        AND module.is_published IS TRUE
        AND course.status = 'published'
        AND enrollment.user_id = (SELECT auth.uid())
        AND enrollment.status = 'active'
        AND (enrollment.starts_at IS NULL OR enrollment.starts_at <= CURRENT_TIMESTAMP)
        AND (enrollment.expires_at IS NULL OR enrollment.expires_at > CURRENT_TIMESTAMP)
    )
  );

-- 4. Admin editor save RPC. Security is invoker-based; authorization and RLS
-- remain enforced by the authenticated administrator's database role.
-- remain enforced by the authenticated administrator's database role.
CREATE OR REPLACE FUNCTION public.admin_save_academy_assessment(
  p_assessment_id uuid,
  p_lesson_id uuid,
  p_title text,
  p_instructions text,
  p_max_attempts integer,
  p_passing_score numeric,
  p_is_published boolean,
  p_questions jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
DECLARE
  v_existing public.lesson_assessments%ROWTYPE;
  v_new_assessment_id uuid;
  v_version integer;
  v_has_attempts boolean := false;
  v_question record;
  v_points numeric;
  v_total numeric := 0;
  v_option_count integer;
  v_unique_option_count integer;
  v_expected_answer text;
  v_question_id uuid;
  v_sort integer := 0;
  v_type text;
BEGIN
  IF auth.uid() IS NULL OR NOT private.is_admin() THEN
    RAISE EXCEPTION 'Solo un administrador autenticado puede guardar evaluaciones.'
      USING ERRCODE = '42501';
  END IF;
  IF p_lesson_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.course_lessons AS lesson WHERE lesson.id = p_lesson_id
  ) THEN
    RAISE EXCEPTION 'Selecciona una sesión válida.';
  END IF;
  IF nullif(pg_catalog.btrim(p_title), '') IS NULL OR length(p_title) > 180 THEN
    RAISE EXCEPTION 'El título es obligatorio y no puede superar 180 caracteres.';
  END IF;
  IF nullif(pg_catalog.btrim(p_instructions), '') IS NULL OR length(p_instructions) > 6000 THEN
    RAISE EXCEPTION 'Las instrucciones son obligatorias y no pueden superar 6000 caracteres.';
  END IF;
  IF p_max_attempts IS NULL OR p_max_attempts < 1 OR p_max_attempts > 20 THEN
    RAISE EXCEPTION 'Los intentos máximos deben estar entre 1 y 20.';
  END IF;
  IF p_questions IS NULL
     OR pg_catalog.jsonb_typeof(p_questions) IS DISTINCT FROM 'array'
     OR pg_catalog.jsonb_array_length(p_questions) < 1
     OR pg_catalog.jsonb_array_length(p_questions) > 50 THEN
    RAISE EXCEPTION 'La evaluación debe contener entre 1 y 50 preguntas.';
  END IF;

  FOR v_question IN
    SELECT value, ordinality
    FROM pg_catalog.jsonb_array_elements(p_questions) WITH ORDINALITY AS item(value, ordinality)
  LOOP
    IF nullif(pg_catalog.btrim(v_question.value ->> 'prompt'), '') IS NULL
       OR length(v_question.value ->> 'prompt') > 4000 THEN
      RAISE EXCEPTION 'La pregunta % necesita un enunciado de hasta 4000 caracteres.', v_question.ordinality;
    END IF;
    v_type := v_question.value ->> 'question_type';
    v_points := COALESCE(NULLIF(v_question.value ->> 'points', '')::numeric, 0);
    IF v_points <= 0 THEN
      RAISE EXCEPTION 'La pregunta % debe tener puntaje mayor que cero.', v_question.ordinality;
    END IF;
    IF v_type = 'multiple_choice' THEN
      IF pg_catalog.jsonb_typeof(v_question.value -> 'options') <> 'array' THEN
        RAISE EXCEPTION 'La pregunta % necesita opciones de selección múltiple.', v_question.ordinality;
      END IF;
      SELECT count(*), count(DISTINCT COALESCE(
        CASE WHEN pg_catalog.jsonb_typeof(option.value) = 'string'
          THEN option.value #>> '{}'
          ELSE option.value ->> 'value' END,
        option.value ->> 'label', option.value ->> 'text'
      ))
      INTO v_option_count, v_unique_option_count
      FROM pg_catalog.jsonb_array_elements(v_question.value -> 'options') AS option(value)
      WHERE nullif(pg_catalog.btrim(COALESCE(
        CASE WHEN pg_catalog.jsonb_typeof(option.value) = 'string'
          THEN option.value #>> '{}'
          ELSE option.value ->> 'value' END,
        option.value ->> 'label', option.value ->> 'text'
      )), '') IS NOT NULL;
      IF v_option_count < 2 OR v_option_count <> v_unique_option_count THEN
        RAISE EXCEPTION 'La pregunta % necesita al menos dos opciones válidas, sin valores repetidos.', v_question.ordinality;
      END IF;
      v_expected_answer := nullif(pg_catalog.btrim(v_question.value ->> 'expected_answer'), '');
      IF v_expected_answer IS NULL OR NOT EXISTS (
        SELECT 1
        FROM pg_catalog.jsonb_array_elements(v_question.value -> 'options') AS option(value)
        WHERE COALESCE(
          CASE WHEN pg_catalog.jsonb_typeof(option.value) = 'string'
            THEN option.value #>> '{}'
            ELSE option.value ->> 'value' END,
          option.value ->> 'label', option.value ->> 'text'
        ) = v_expected_answer
      ) THEN
        RAISE EXCEPTION 'La pregunta % debe señalar una opción correcta existente.', v_question.ordinality;
      END IF;
    ELSIF v_type = 'open_text' THEN
      IF nullif(pg_catalog.btrim(v_question.value ->> 'expected_answer'), '') IS NULL THEN
        RAISE EXCEPTION 'La pregunta abierta % necesita una guía de corrección docente.', v_question.ordinality;
      END IF;
    ELSE
      RAISE EXCEPTION 'Tipo de pregunta no permitido en la pregunta %.', v_question.ordinality;
    END IF;
    v_total := v_total + v_points;
  END LOOP;

  -- Current Academy assessments are explicitly three points; preserve that
  -- published contract while allowing the editor to distribute those points.
  IF v_total <> 3 THEN
    RAISE EXCEPTION 'El puntaje total de la evaluación debe ser 3 puntos.';
  END IF;
  IF p_passing_score IS NULL
     OR p_passing_score < (pg_catalog.ceil((v_total * 200) / 3) / 100)
     OR p_passing_score > v_total THEN
    RAISE EXCEPTION 'La nota mínima debe estar entre dos tercios del puntaje total y el puntaje máximo (%).', v_total;
  END IF;

  IF p_assessment_id IS NULL THEN
    IF EXISTS (
      SELECT 1 FROM public.lesson_assessments AS assessment
      WHERE assessment.lesson_id = p_lesson_id AND assessment.is_current IS TRUE
    ) THEN
      RAISE EXCEPTION 'Esta sesión ya tiene una evaluación vigente. Cárgala antes de guardar cambios.';
    END IF;
    v_version := 1;
    v_new_assessment_id := pg_catalog.gen_random_uuid();
    INSERT INTO public.lesson_assessments (
      id, lesson_id, title, instructions, max_score, is_published,
      created_at, updated_at, max_attempts, passing_score, version_number, is_current
    ) VALUES (
      v_new_assessment_id, p_lesson_id, pg_catalog.btrim(p_title), pg_catalog.btrim(p_instructions),
      v_total, COALESCE(p_is_published, false), pg_catalog.now(), pg_catalog.now(),
      p_max_attempts, p_passing_score, v_version, true
    );
  ELSE
    SELECT * INTO v_existing
    FROM public.lesson_assessments AS assessment
    WHERE assessment.id = p_assessment_id
      AND assessment.lesson_id = p_lesson_id
      AND assessment.is_current IS TRUE
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La versión seleccionada ya no es la vigente. Recarga el editor.';
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.assessment_attempts AS attempt
      WHERE attempt.assessment_id = v_existing.id
    ) INTO v_has_attempts;

    IF v_has_attempts THEN
      v_version := v_existing.version_number + 1;
      UPDATE public.lesson_assessments
      SET is_current = false, updated_at = pg_catalog.now()
      WHERE id = v_existing.id;
      v_new_assessment_id := pg_catalog.gen_random_uuid();
      INSERT INTO public.lesson_assessments (
        id, lesson_id, title, instructions, max_score, is_published,
        created_at, updated_at, max_attempts, passing_score, version_number, is_current
      ) VALUES (
        v_new_assessment_id, p_lesson_id, pg_catalog.btrim(p_title), pg_catalog.btrim(p_instructions),
        v_total, COALESCE(p_is_published, false), pg_catalog.now(), pg_catalog.now(),
        p_max_attempts, p_passing_score, v_version, true
      );
    ELSE
      v_version := v_existing.version_number;
      v_new_assessment_id := v_existing.id;
      UPDATE public.lesson_assessments
      SET title = pg_catalog.btrim(p_title),
          instructions = pg_catalog.btrim(p_instructions),
          max_score = v_total,
          max_attempts = p_max_attempts,
          passing_score = p_passing_score,
          is_published = COALESCE(p_is_published, false),
          updated_at = pg_catalog.now()
      WHERE id = v_existing.id;
      DELETE FROM public.assessment_questions WHERE assessment_id = v_existing.id;
    END IF;
  END IF;

  v_sort := 0;
  FOR v_question IN
    SELECT value, ordinality
    FROM pg_catalog.jsonb_array_elements(p_questions) WITH ORDINALITY AS item(value, ordinality)
  LOOP
    v_sort := v_sort + 1;
    v_question_id := pg_catalog.gen_random_uuid();
    v_type := v_question.value ->> 'question_type';
    INSERT INTO public.assessment_questions (
      id, assessment_id, prompt, question_type, options, points, sort_order, created_at
    ) VALUES (
      v_question_id, v_new_assessment_id,
      pg_catalog.btrim(v_question.value ->> 'prompt'), v_type,
      CASE WHEN v_type = 'multiple_choice' THEN v_question.value -> 'options' ELSE NULL END,
      (v_question.value ->> 'points')::numeric, v_sort, pg_catalog.now()
    );
    INSERT INTO public.assessment_answer_keys (question_id, expected_answer, teacher_notes, updated_at)
    VALUES (
      v_question_id, pg_catalog.btrim(v_question.value ->> 'expected_answer'),
      nullif(pg_catalog.btrim(v_question.value ->> 'teacher_notes'), ''), pg_catalog.now()
    );
  END LOOP;

  RETURN v_new_assessment_id;
END;
$function$;

-- The existing answer-key policy is FOR ALL and is_admin-only, but the
-- historical baseline grants authenticated SELECT only. The SECURITY INVOKER
-- editor needs table DML privileges; RLS keeps those writes admin-only.
GRANT SELECT, INSERT, UPDATE, DELETE
  ON TABLE public.assessment_answer_keys TO authenticated;

REVOKE ALL ON FUNCTION public.admin_save_academy_assessment(
  uuid, uuid, text, text, integer, numeric, boolean, jsonb
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_academy_assessment(
  uuid, uuid, text, text, integer, numeric, boolean, jsonb
) TO authenticated;

COMMIT;
