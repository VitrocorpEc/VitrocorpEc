-- PILOT-ONLY MIGRATION ARCHIVE — NOT PART OF THE PRODUCTION BASELINE.
-- This version is applied in vitrocorp-academy-pilot only.
-- It is intentionally stored under supabase/reconciliation/pilot-only/ so a
-- Production-compatible local replay does not apply it automatically.
-- PR #11's branch is unchanged; this relocation applies only to the
-- academy/migration-reconciliation-20261227 inventory/reconciliation branch.
--
-- Promotion to Production requires separate review and explicit authorization.

-- VitroCorp Academy
-- Gate lesson progress writes by publication state and a valid enrollment.
-- Protect the immutable identity of each progress row.
-- Function definition recovered from Recovery QA on 2026-12-23.
-- Validated against Production catalog on 2026-12-23 (read-only).
-- This file is versioned for review only; it has NOT been applied to Production.
-- It preserves existing SELECT/admin policies.

BEGIN;

CREATE OR REPLACE FUNCTION public.academy_guard_lesson_progress_identity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF ROW(NEW.id, NEW.user_id, NEW.lesson_id, NEW.created_at)
       IS DISTINCT FROM
       ROW(OLD.id, OLD.user_id, OLD.lesson_id, OLD.created_at)
    THEN
        RAISE EXCEPTION
            'No está permitido modificar la identidad del registro de progreso.'
            USING ERRCODE = '42501';
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS academy_lesson_progress_identity_guard
  ON public.lesson_progress;

CREATE TRIGGER academy_lesson_progress_identity_guard
  BEFORE UPDATE ON public.lesson_progress
  FOR EACH ROW
  EXECUTE FUNCTION public.academy_guard_lesson_progress_identity();

DROP POLICY IF EXISTS "Students can create progress for active enrollments"
  ON public.lesson_progress;

CREATE POLICY "Students can create progress for active enrollments"
  ON public.lesson_progress
  FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.course_lessons AS lesson
      JOIN public.course_modules AS module ON module.id = lesson.module_id
      JOIN public.courses AS course ON course.id = module.course_id
      JOIN public.enrollments AS enrollment ON enrollment.course_id = course.id
      WHERE lesson.id = lesson_progress.lesson_id
        AND lesson.is_published = true
        AND module.is_published = true
        AND course.status = 'published'
        AND enrollment.user_id = (SELECT auth.uid())
        AND enrollment.status = 'active'
        AND (enrollment.starts_at IS NULL OR enrollment.starts_at <= CURRENT_TIMESTAMP)
        AND (enrollment.expires_at IS NULL OR enrollment.expires_at > CURRENT_TIMESTAMP)
    )
  );

DROP POLICY IF EXISTS "Students can update their own lesson progress"
  ON public.lesson_progress;

CREATE POLICY "Students can update their own lesson progress"
  ON public.lesson_progress
  FOR UPDATE
  TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.course_lessons AS lesson
      JOIN public.course_modules AS module ON module.id = lesson.module_id
      JOIN public.courses AS course ON course.id = module.course_id
      JOIN public.enrollments AS enrollment ON enrollment.course_id = course.id
      WHERE lesson.id = lesson_progress.lesson_id
        AND lesson.is_published = true
        AND module.is_published = true
        AND course.status = 'published'
        AND enrollment.user_id = (SELECT auth.uid())
        AND enrollment.status = 'active'
        AND (enrollment.starts_at IS NULL OR enrollment.starts_at <= CURRENT_TIMESTAMP)
        AND (enrollment.expires_at IS NULL OR enrollment.expires_at > CURRENT_TIMESTAMP)
    )
  )
  WITH CHECK (
    user_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.course_lessons AS lesson
      JOIN public.course_modules AS module ON module.id = lesson.module_id
      JOIN public.courses AS course ON course.id = module.course_id
      JOIN public.enrollments AS enrollment ON enrollment.course_id = course.id
      WHERE lesson.id = lesson_progress.lesson_id
        AND lesson.is_published = true
        AND module.is_published = true
        AND course.status = 'published'
        AND enrollment.user_id = (SELECT auth.uid())
        AND enrollment.status = 'active'
        AND (enrollment.starts_at IS NULL OR enrollment.starts_at <= CURRENT_TIMESTAMP)
        AND (enrollment.expires_at IS NULL OR enrollment.expires_at > CURRENT_TIMESTAMP)
    )
  );

COMMIT;
