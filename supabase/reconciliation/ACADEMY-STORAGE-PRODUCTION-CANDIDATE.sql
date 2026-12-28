-- CANDIDATE ONLY — NOT A MIGRATION. DO NOT EXECUTE DIRECTLY.
-- Canonical CREATE POLICY definitions read from Production's live catalog on 2026-12-27.
-- This file is for reviewing/rebuilding a clean Restore-Test database only.
-- All eight policies already exist in Production. Nothing in this file was applied.
-- Stored under supabase/reconciliation/, not supabase/migrations/, so CLI won't
-- pick it up as a migration automatically.
--
-- Preconditions in a fresh local database:
--   Supabase-managed schema storage and storage.objects exist.
--   Academy tables and private.is_admin() exist.
--   storage.foldername() and auth.uid() are available.
--
-- No DROP POLICY, DDL of tables/buckets, or data statements are included.
-- Before any controlled local replay, inspect for duplicate policy names and
-- run the whole candidate only against an isolated disposable Restore-Test DB.
-- Never execute this candidate against Production or Pilot.
--
-- Related bucket configuration fragment:
-- ACADEMY-STORAGE-PRODUCTION-BUCKETS.config.toml

CREATE POLICY "Academy admins manage course materials"
 ON storage.objects AS PERMISSIVE
 FOR ALL
 TO authenticated
 USING (((bucket_id = 'academy-course-materials'::text) AND ( SELECT private.is_admin() AS is_admin) AND (EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id)::text = (storage.foldername(objects.name))[1])))))
 WITH CHECK (((bucket_id = 'academy-course-materials'::text) AND ( SELECT private.is_admin() AS is_admin) AND (EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id)::text = (storage.foldername(objects.name))[1])))));

CREATE POLICY "Admins read assignment files"
 ON storage.objects AS PERMISSIVE
 FOR SELECT
 TO authenticated
 USING (((bucket_id = 'academy-assignment-submissions'::text) AND private.is_admin()));

CREATE POLICY "Admins view payment proofs"
 ON storage.objects AS PERMISSIVE
 FOR SELECT
 TO authenticated
 USING (((bucket_id = 'academy-payment-proofs'::text) AND private.is_admin()));

CREATE POLICY "Enrolled students read published course materials"
 ON storage.objects AS PERMISSIVE
 FOR SELECT
 TO authenticated
 USING (((bucket_id = 'academy-course-materials'::text) AND (EXISTS ( SELECT 1
   FROM (courses c
     JOIN enrollments e ON ((e.course_id = c.id)))
  WHERE (((c.id)::text = (storage.foldername(objects.name))[1]) AND (c.status = 'published'::text) AND (e.user_id = ( SELECT auth.uid() AS uid)) AND (e.status = 'active'::text) AND ((e.starts_at IS NULL) OR (e.starts_at <= now())) AND ((e.expires_at IS NULL) OR (e.expires_at > now())))))));

CREATE POLICY "Students read own assignment files"
 ON storage.objects AS PERMISSIVE
 FOR SELECT
 TO authenticated
 USING (((bucket_id = 'academy-assignment-submissions'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

CREATE POLICY "Students upload own assignment files"
 ON storage.objects AS PERMISSIVE
 FOR INSERT
 TO authenticated
 WITH CHECK (((bucket_id = 'academy-assignment-submissions'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND (EXISTS ( SELECT 1
   FROM ((((lesson_assignments a
     JOIN course_lessons l ON ((l.id = a.lesson_id)))
     JOIN course_modules m ON ((m.id = l.module_id)))
     JOIN courses c ON ((c.id = m.course_id)))
     JOIN enrollments e ON ((e.course_id = c.id)))
  WHERE (((a.id)::text = (storage.foldername(objects.name))[2]) AND a.is_published AND l.is_published AND m.is_published AND (c.status = 'published'::text) AND (e.user_id = auth.uid()) AND (e.status = 'active'::text) AND ((e.starts_at IS NULL) OR (e.starts_at <= now())) AND ((e.expires_at IS NULL) OR (e.expires_at > now())))))));

CREATE POLICY "Students upload own payment proofs"
 ON storage.objects AS PERMISSIVE
 FOR INSERT
 TO authenticated
 WITH CHECK (((bucket_id = 'academy-payment-proofs'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM payment_submissions p
  WHERE (((p.id)::text = (storage.foldername(objects.name))[2]) AND (p.user_id = ( SELECT auth.uid() AS uid)) AND (p.payment_method = 'bank_transfer'::text) AND (p.status = 'pending'::text))))));

CREATE POLICY "Students view own payment proofs"
 ON storage.objects AS PERMISSIVE
 FOR SELECT
 TO authenticated
 USING (((bucket_id = 'academy-payment-proofs'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
