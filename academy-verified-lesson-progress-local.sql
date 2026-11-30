-- VITROCORP ACADEMY — PROGRESO DE LECCIONES CON EVIDENCIA
-- EXCLUSIVO para el Supabase LOCAL aislado de QA.
-- No ejecutar en Supabase remoto, producción ni Restore-Test.
--
-- Requisitos previos:
-- 1) Ejecutar academy-local-evaluation-seed.sql en el stack local.
-- 2) Crear desde la página local la cuenta:
--    qa-estudiante-progreso@vitrocorp.local
-- 3) Esta cuenta debe ser estudiante normal, NO incluirse en private.admin_users.
-- 4) La base local debe tener el marcador app.vitrocorp_local_test = confirmed.

DO $guard$
DECLARE
  v_student_id uuid;
BEGIN
  IF current_setting('app.vitrocorp_local_test', true) IS DISTINCT FROM 'confirmed' THEN
    RAISE EXCEPTION 'BLOQUEADO: esta base no está marcada como Supabase local de QA.';
  END IF;

  SELECT id
    INTO v_student_id
    FROM auth.users
   WHERE lower(email) = 'qa-estudiante-progreso@vitrocorp.local'
   LIMIT 1;

  IF v_student_id IS NULL THEN
    RAISE EXCEPTION 'Primero crea qa-estudiante-progreso@vitrocorp.local desde el formulario de registro LOCAL.';
  END IF;

  IF EXISTS (SELECT 1 FROM private.admin_users WHERE user_id = v_student_id) THEN
    RAISE EXCEPTION 'La cuenta de prueba debe ser estudiante normal y no tener privilegios administrativos.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.courses
    WHERE id = '71000000-0000-4000-8000-000000000001'
      AND status = 'published'
  ) THEN
    RAISE EXCEPTION 'No se encontró el curso QA publicado. Ejecuta primero academy-local-evaluation-seed.sql.';
  END IF;

  INSERT INTO public.student_profiles (user_id, full_name)
  VALUES (v_student_id, 'Estudiante QA — verificación de progreso')
  ON CONFLICT (user_id) DO UPDATE
     SET full_name = EXCLUDED.full_name,
         updated_at = now();

  INSERT INTO public.enrollments
    (id, user_id, course_id, status, purchase_type, starts_at, expires_at, payment_reference)
  VALUES
    ('72000000-0000-4000-8000-000000000001',
     v_student_id,
     '71000000-0000-4000-8000-000000000001',
     'active',
     'complimentary',
     now() - interval '1 minute',
     now() + interval '30 days',
     'LOCAL-QA-PROGRESS-ONLY')
  ON CONFLICT (id) DO UPDATE
     SET user_id = EXCLUDED.user_id,
         course_id = EXCLUDED.course_id,
         status = 'active',
         purchase_type = 'complimentary',
         starts_at = EXCLUDED.starts_at,
         expires_at = EXCLUDED.expires_at,
         payment_reference = EXCLUDED.payment_reference,
         updated_at = now();

  EXECUTE $function_ddl$
    CREATE OR REPLACE FUNCTION private.enforce_verified_lesson_progress()
    RETURNS trigger
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path = ''
    AS $function$
    DECLARE
      v_user_id uuid := auth.uid();
    BEGIN
      -- Clearing progress is allowed; setting completion is not.
      IF NEW.completed_at IS NULL THEN
        RETURN NEW;
      END IF;

      IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Debes iniciar sesión para registrar una sesión completada.';
      END IF;

      IF NEW.user_id IS DISTINCT FROM v_user_id THEN
        RAISE EXCEPTION 'Solo puedes completar sesiones de tu propia cuenta.';
      END IF;

      -- Require a published lesson in a published module/course and a current enrollment.
      IF NOT EXISTS (
        SELECT 1
          FROM public.course_lessons l
          JOIN public.course_modules m ON m.id = l.module_id
          JOIN public.courses c ON c.id = m.course_id
          JOIN public.enrollments e ON e.course_id = c.id
         WHERE l.id = NEW.lesson_id
           AND l.is_published = true
           AND m.is_published = true
           AND c.status = 'published'
           AND e.user_id = v_user_id
           AND e.status = 'active'
           AND (e.starts_at IS NULL OR e.starts_at <= now())
           AND (e.expires_at IS NULL OR e.expires_at > now())
      ) THEN
        RAISE EXCEPTION 'No tienes una matrícula vigente para completar esta sesión publicada.';
      END IF;

      -- A lesson must have at least one verifiable learning activity.
      IF NOT EXISTS (
        SELECT 1
          FROM public.lesson_assignments a
         WHERE a.lesson_id = NEW.lesson_id
           AND a.is_published = true
      ) AND NOT EXISTS (
        SELECT 1
          FROM public.lesson_assessments a
         WHERE a.lesson_id = NEW.lesson_id
           AND a.is_published = true
      ) THEN
        RAISE EXCEPTION 'Esta sesión todavía no tiene una actividad o evaluación publicada que permita verificar su finalización.';
      END IF;

      -- Every published assignment for the lesson must be reviewed and passed (>= 65%).
      IF EXISTS (
        SELECT 1
          FROM public.lesson_assignments a
         WHERE a.lesson_id = NEW.lesson_id
           AND a.is_published = true
           AND NOT EXISTS (
             SELECT 1
               FROM public.assignment_submissions s
              WHERE s.assignment_id = a.id
                AND s.user_id = v_user_id
                AND s.status = 'reviewed'
                AND s.reviewed_by IS NOT NULL
                AND s.reviewed_at IS NOT NULL
                AND s.score IS NOT NULL
                AND s.score >= a.max_score * 0.65
           )
      ) THEN
        RAISE EXCEPTION 'No puedes completar la sesión: todas sus actividades publicadas deben estar revisadas y aprobadas con al menos el 65%%.';
      END IF;

      -- Every published assessment for the lesson must be reviewed and passed (>= 65%).
      IF EXISTS (
        SELECT 1
          FROM public.lesson_assessments a
         WHERE a.lesson_id = NEW.lesson_id
           AND a.is_published = true
           AND NOT EXISTS (
             SELECT 1
               FROM public.assessment_attempts s
              WHERE s.assessment_id = a.id
                AND s.user_id = v_user_id
                AND s.status = 'reviewed'
                AND s.reviewed_by IS NOT NULL
                AND s.reviewed_at IS NOT NULL
                AND s.score IS NOT NULL
                AND s.score >= a.max_score * 0.65
           )
      ) THEN
        RAISE EXCEPTION 'No puedes completar la sesión: todas sus evaluaciones publicadas deben estar revisadas y aprobadas con al menos el 65%%.';
      END IF;

      -- Stamp completion time on the database; ignore client-supplied timestamps.
      NEW.completed_at := now();
      NEW.updated_at := now();

      RETURN NEW;
    END;
    $function$;
  $function_ddl$;

  -- Trigger functions are invoked by PostgreSQL; clients must not call this function directly.
  EXECUTE 'REVOKE ALL ON FUNCTION private.enforce_verified_lesson_progress() FROM PUBLIC, anon, authenticated';
  EXECUTE 'GRANT EXECUTE ON FUNCTION private.enforce_verified_lesson_progress() TO authenticated';
  EXECUTE 'DROP TRIGGER IF EXISTS enforce_verified_lesson_progress ON public.lesson_progress';
  EXECUTE 'CREATE TRIGGER enforce_verified_lesson_progress BEFORE INSERT OR UPDATE OF user_id, lesson_id, completed_at ON public.lesson_progress FOR EACH ROW EXECUTE FUNCTION private.enforce_verified_lesson_progress()';

  RAISE NOTICE 'Protección de progreso verificado instalada en el Supabase local. Matrícula QA asignada a qa-estudiante-progreso@vitrocorp.local.';
END;
$guard$;
