-- VitroCorp Academy
-- Gate lesson progress writes by publication state and a valid enrollment.
-- Validated against Recovery QA policy output on 2026-12-23.
-- This file is versioned for review only; it has NOT been applied to Production.
-- It intentionally leaves SELECT/admin policies and the identity guard trigger unchanged.

BEGIN;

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
