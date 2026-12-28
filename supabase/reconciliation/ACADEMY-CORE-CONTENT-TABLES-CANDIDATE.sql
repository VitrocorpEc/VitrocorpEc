-- CANDIDATE ONLY — NOT A MIGRATION. DO NOT EXECUTE DIRECTLY.
-- Captured from Production's live PostgreSQL catalog on 2026-12-27.
--
-- Objects absent from the 66-row Production migration ledger:
--   public.course_modules
--   public.course_lessons
--
-- Exact source check:
--   zero ledger statements contain CREATE TABLE for either table.
--   Both tables are present in Production and have RLS enabled.
--
-- Purpose: schema-only reconstruction in a disposable Restore-Test database.
-- No course rows, modules, lessons, videos, descriptions, or user data included.
--
-- Preconditions:
--   * public.courses, public.enrollments, private.is_admin() exist.
--   * auth.uid() is available.
--   * Run before 20261121015136_create_lesson_progress_with_student_rls.sql,
--     which creates lesson_progress with a foreign key to course_lessons.
--
-- This candidate deliberately uses plain CREATE TABLE so a pre-existing table
-- causes a stop instead of hiding drift. It is not timestamped, not in
-- supabase/migrations/, and has not been tested by replay.
--
-- RLS / ACL notes:
--   * Both tables have RLS enabled and FORCE RLS disabled in Production.
--   * Authenticated has SELECT/INSERT/UPDATE/DELETE table privileges; RLS
--     restricts students to SELECT only, while admins manage rows.
--   * Production's effective ACL is: anon has no DML/TRUNCATE; authenticated
--     has CRUD plus platform MAINTAIN; service_role has TRUNCATE plus platform
--     REFERENCES/TRIGGER/MAINTAIN. The scoped revokes below prevent inherited
--     default ACLs from giving anon/authenticated TRUNCATE on newly created tables.

BEGIN;

CREATE TABLE public.course_modules (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  course_id uuid NOT NULL,
  title text NOT NULL,
  description text,
  sort_order integer NOT NULL DEFAULT 0,
  is_published boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT course_modules_pkey PRIMARY KEY (id),
  CONSTRAINT course_modules_course_id_fkey
    FOREIGN KEY (course_id) REFERENCES public.courses(id) ON DELETE CASCADE,
  CONSTRAINT course_modules_title_check
    CHECK (
      char_length(btrim(title)) >= 1
      AND char_length(btrim(title)) <= 180
    )
);

CREATE INDEX course_modules_course_order_idx
  ON public.course_modules USING btree (course_id, sort_order);

ALTER TABLE public.course_modules ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins manage course modules"
  ON public.course_modules
  FOR ALL
  TO authenticated
  USING ((SELECT private.is_admin()))
  WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY "Enrolled students view published modules"
  ON public.course_modules
  FOR SELECT
  TO authenticated
  USING (
    is_published = true
    AND EXISTS (
      SELECT 1
      FROM public.courses c
      JOIN public.enrollments e ON e.course_id = c.id
      WHERE c.id = course_modules.course_id
        AND c.status = 'published'
        AND e.user_id = (SELECT auth.uid())
        AND e.status = 'active'
        AND (e.starts_at IS NULL OR e.starts_at <= now())
        AND (e.expires_at IS NULL OR e.expires_at > now())
    )
  );

GRANT SELECT, INSERT, UPDATE, DELETE
  ON TABLE public.course_modules TO authenticated;
REVOKE SELECT, INSERT, UPDATE, DELETE
  ON TABLE public.course_modules FROM anon, service_role;

-- Match Production's table ACL: authenticated may manage rows through RLS,
-- but clients must not have TRUNCATE; authenticated also has no REFERENCES/TRIGGER.
REVOKE TRUNCATE ON TABLE public.course_modules FROM anon, authenticated;
REVOKE REFERENCES, TRIGGER ON TABLE public.course_modules FROM authenticated;


CREATE TABLE public.course_lessons (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  module_id uuid NOT NULL,
  title text NOT NULL,
  description text,
  youtube_video_id text,
  presentation_url text,
  sort_order integer NOT NULL DEFAULT 0,
  duration_minutes integer,
  is_published boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT course_lessons_pkey PRIMARY KEY (id),
  CONSTRAINT course_lessons_module_id_fkey
    FOREIGN KEY (module_id) REFERENCES public.course_modules(id) ON DELETE CASCADE,
  CONSTRAINT course_lessons_duration_minutes_check
    CHECK (duration_minutes IS NULL OR duration_minutes > 0),
  CONSTRAINT course_lessons_title_check
    CHECK (
      char_length(btrim(title)) >= 1
      AND char_length(btrim(title)) <= 180
    ),
  CONSTRAINT youtube_video_id_format
    CHECK (
      youtube_video_id IS NULL
      OR youtube_video_id ~ '^[A-Za-z0-9_-]{11}$'
    )
);

CREATE INDEX course_lessons_module_order_idx
  ON public.course_lessons USING btree (module_id, sort_order);

ALTER TABLE public.course_lessons ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins manage course lessons"
  ON public.course_lessons
  FOR ALL
  TO authenticated
  USING ((SELECT private.is_admin()))
  WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY "Enrolled students view published lessons"
  ON public.course_lessons
  FOR SELECT
  TO authenticated
  USING (
    is_published = true
    AND EXISTS (
      SELECT 1
      FROM public.course_modules m
      JOIN public.courses c ON c.id = m.course_id
      JOIN public.enrollments e ON e.course_id = c.id
      WHERE m.id = course_lessons.module_id
        AND m.is_published = true
        AND c.status = 'published'
        AND e.user_id = (SELECT auth.uid())
        AND e.status = 'active'
        AND (e.starts_at IS NULL OR e.starts_at <= now())
        AND (e.expires_at IS NULL OR e.expires_at > now())
    )
  );

GRANT SELECT, INSERT, UPDATE, DELETE
  ON TABLE public.course_lessons TO authenticated;
REVOKE SELECT, INSERT, UPDATE, DELETE
  ON TABLE public.course_lessons FROM anon, service_role;

-- Match Production's table ACL: authenticated may manage rows through RLS,
-- but clients must not have TRUNCATE; authenticated also has no REFERENCES/TRIGGER.
REVOKE TRUNCATE ON TABLE public.course_lessons FROM anon, authenticated;
REVOKE REFERENCES, TRIGGER ON TABLE public.course_lessons FROM authenticated;

COMMIT;
