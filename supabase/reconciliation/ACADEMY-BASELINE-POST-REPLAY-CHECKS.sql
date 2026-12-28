-- READ-ONLY POST-REPLAY VERIFICATION.
-- Run only against a NEW disposable empty database/instance after completing
-- the sequence in ACADEMY-BASELINE-REPLAY-PLAN.md. Do NOT run against or reset
-- the existing supabase_db_VitroCorp-Restore-Test, which retains prior QA evidence.
-- This script contains SELECT statements only: it does not create temp objects,
-- modify schema, alter migration history, read table rows, or inspect user data.
-- It returns PASS/FAIL rows. Any FAIL blocks acceptance of the baseline.

WITH checks AS (
  SELECT
    '01_required_academy_tables_present' AS check_name,
    (
      SELECT bool_and(to_regclass(v.schema_name || '.' || v.table_name) IS NOT NULL)
      FROM (VALUES
        ('public','courses'),
        ('public','course_modules'),
        ('public','course_lessons'),
        ('public','student_profiles'),
        ('public','enrollments'),
        ('public','lesson_progress'),
        ('public','payment_submissions'),
        ('public','lesson_assignments'),
        ('public','lesson_assessments'),
        ('public','assessment_questions'),
        ('public','assessment_answer_keys'),
        ('public','assessment_attempts'),
        ('public','assignment_submissions'),
        ('public','academy_certificates'),
        ('private','admin_users'),
        ('private','enrollment_admin_actions'),
        ('private','academy_payment_settings')
      ) AS v(schema_name,table_name)
    ) AS passed,
    'All 17 Production-scope tables exist' AS expected

  UNION ALL
  SELECT
    '02_course_modules_columns_exact',
    ARRAY(
      SELECT column_name::text
      FROM information_schema.columns
      WHERE table_schema='public' AND table_name='course_modules'
      ORDER BY ordinal_position
    ) = ARRAY['id','course_id','title','description','sort_order','is_published','created_at','updated_at']::text[],
    'Production columns only; excludes Pilot-only cover_image_url'

  UNION ALL
  SELECT
    '03_course_lessons_columns_exact',
    ARRAY(
      SELECT column_name::text
      FROM information_schema.columns
      WHERE table_schema='public' AND table_name='course_lessons'
      ORDER BY ordinal_position
    ) = ARRAY['id','module_id','title','description','youtube_video_id','presentation_url','sort_order','duration_minutes','is_published','created_at','updated_at']::text[],
    'Production columns only; excludes Pilot-only markdown_storage_path'

  UNION ALL
  SELECT
    '04_payment_settings_columns_exact',
    ARRAY(
      SELECT column_name::text
      FROM information_schema.columns
      WHERE table_schema='private' AND table_name='academy_payment_settings'
      ORDER BY ordinal_position
    ) = ARRAY['setting_key','bank_name','account_type','account_holder','account_number','updated_at']::text[],
    'Schema only; no bank-settings row expected'

  UNION ALL
  SELECT
    '05_rls_enabled_on_academy_tables',
    NOT EXISTS (
      SELECT 1
      FROM (VALUES
        ('public','courses'),
        ('public','course_modules'),
        ('public','course_lessons'),
        ('public','student_profiles'),
        ('public','enrollments'),
        ('public','lesson_progress'),
        ('public','payment_submissions'),
        ('public','lesson_assignments'),
        ('public','lesson_assessments'),
        ('public','assessment_questions'),
        ('public','assessment_answer_keys'),
        ('public','assessment_attempts'),
        ('public','assignment_submissions'),
        ('public','academy_certificates'),
        ('private','admin_users'),
        ('private','enrollment_admin_actions'),
        ('private','academy_payment_settings')
      ) AS v(schema_name,table_name)
      LEFT JOIN pg_class c
        ON c.oid=to_regclass(v.schema_name || '.' || v.table_name)
      WHERE c.oid IS NULL OR c.relrowsecurity IS NOT TRUE
    ),
    'RLS enabled on all required tables'

  UNION ALL
  SELECT
    '06_module_policies',
    (SELECT count(*)=2 FROM pg_policies
      WHERE schemaname='public' AND tablename='course_modules')
    AND EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='course_modules' AND policyname='Admins manage course modules')
    AND EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='course_modules' AND policyname='Enrolled students view published modules'),
    'Two Production policies: admin manage and enrolled student SELECT'

  UNION ALL
  SELECT
    '07_lesson_policies',
    (SELECT count(*)=2 FROM pg_policies
      WHERE schemaname='public' AND tablename='course_lessons')
    AND EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='course_lessons' AND policyname='Admins manage course lessons')
    AND EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='course_lessons' AND policyname='Enrolled students view published lessons'),
    'Two Production policies: admin manage and enrolled student SELECT'

  UNION ALL
  SELECT
    '08_progress_policies',
    (SELECT count(*)=4 FROM pg_policies
      WHERE schemaname='public' AND tablename='lesson_progress'),
    'Four Production lesson_progress policies; Pilot gate excluded'

  UNION ALL
  SELECT
    '09_bank_rpc_exists_and_permissions',
    to_regprocedure('private.get_bank_transfer_details(uuid)') IS NOT NULL
    AND to_regprocedure('public.get_bank_transfer_details(uuid)') IS NOT NULL
    AND has_function_privilege('authenticated',to_regprocedure('private.get_bank_transfer_details(uuid)'),'EXECUTE')
    AND NOT has_function_privilege('anon',to_regprocedure('private.get_bank_transfer_details(uuid)'),'EXECUTE')
    AND has_function_privilege('authenticated',to_regprocedure('public.get_bank_transfer_details(uuid)'),'EXECUTE')
    AND NOT has_function_privilege('anon',to_regprocedure('public.get_bank_transfer_details(uuid)'),'EXECUTE'),
    'Private SECURITY DEFINER plus public SECURITY INVOKER bank RPC; authenticated only'

  UNION ALL
  SELECT
    '10_admin_status_rpc_permissions',
    to_regprocedure('public.is_current_user_admin()') IS NOT NULL
    AND has_function_privilege('authenticated',to_regprocedure('public.is_current_user_admin()'),'EXECUTE')
    AND NOT has_function_privilege('anon',to_regprocedure('public.is_current_user_admin()'),'EXECUTE'),
    'Authenticated can check admin status; anon cannot'

  UNION ALL
  SELECT
    '11_certificate_code_default_16_bytes',
    EXISTS (
      SELECT 1
      FROM information_schema.columns
      WHERE table_schema='public' AND table_name='academy_certificates'
        AND column_name='certificate_code'
        AND column_default ILIKE '%gen_random_bytes(16)%'
    ),
    'Production-compatible certificate_code default'

  UNION ALL
  SELECT
    '12_public_certificate_verification_masks_name',
    to_regprocedure('public.verify_academy_certificate(text)') IS NOT NULL
    AND pg_get_functiondef(to_regprocedure('public.verify_academy_certificate(text)')) LIKE '%left(w.word, 1) || ''***''%',
    'Public verification returns masked student_name'

  UNION ALL
  SELECT
    '13_certificate_issuance_uses_production_threshold',
    to_regprocedure('public.admin_issue_academy_certificate(uuid,uuid,text)') IS NOT NULL
    AND pg_get_functiondef(to_regprocedure('public.admin_issue_academy_certificate(uuid,uuid,text)')) LIKE '%0.65%',
    'Production issuance rule uses 65% threshold'

  UNION ALL
  SELECT
    '14_storage_bucket_configuration',
    EXISTS (SELECT 1 FROM storage.buckets WHERE id='academy-payment-proofs' AND public IS FALSE AND file_size_limit=5242880
      AND allowed_mime_types @> ARRAY['application/pdf','image/jpeg','image/png','image/webp'])
    AND EXISTS (SELECT 1 FROM storage.buckets WHERE id='academy-assignment-submissions' AND public IS FALSE AND file_size_limit=10485760
      AND allowed_mime_types @> ARRAY['application/pdf','image/jpeg','image/png','image/webp'])
    AND EXISTS (SELECT 1 FROM storage.buckets WHERE id='academy-course-materials' AND public IS FALSE AND file_size_limit=52428800
      AND allowed_mime_types @> ARRAY['application/pdf','text/markdown','text/plain']),
    'Three private Production buckets with expected limits and MIME types'

  UNION ALL
  SELECT
    '15_storage_policy_set',
    (SELECT count(*)=8 FROM pg_policies
      WHERE schemaname='storage' AND tablename='objects'
        AND (
          policyname ILIKE '%assignment%'
          OR policyname ILIKE '%payment%'
          OR policyname ILIKE '%course materials%'
        )),
    'Eight current Academy Storage policies'

  UNION ALL
  SELECT
    '16_payment_proof_upload_delta',
    EXISTS (
      SELECT 1 FROM pg_policies
      WHERE schemaname='storage' AND tablename='objects'
        AND policyname='Students upload own payment proofs'
        AND with_check ILIKE '%payment_submissions%'
        AND with_check ILIKE '%bank_transfer%'
        AND with_check ILIKE '%pending%'
    ),
    'Payment-proof policy validates owner, request path, method and pending status'

  UNION ALL
  SELECT
    '17_pilot_only_columns_absent',
    NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE (table_schema='public' AND table_name='course_modules' AND column_name='cover_image_url')
         OR (table_schema='public' AND table_name='course_lessons' AND column_name='markdown_storage_path')
         OR (table_schema='public' AND table_name='academy_certificates' AND column_name IN ('revoked_at','revoked_by','revocation_reason'))
    ),
    'Pilot-only columns are excluded'

  UNION ALL
  SELECT
    '18_pilot_only_objects_absent',
    to_regclass('public.academy_virtual_lab_resources') IS NULL
    AND NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id='academy-course-covers')
    AND to_regprocedure('public.admin_revoke_academy_certificate(uuid,text)') IS NULL,
    'Pilot-only virtual resource table, public covers bucket and revoke RPC are absent'

  UNION ALL
  SELECT
    '19_pilot_progress_gate_absent',
    to_regprocedure('public.academy_guard_lesson_progress_identity()') IS NULL
    AND NOT EXISTS (
      SELECT 1
      FROM pg_trigger t
      JOIN pg_class c ON c.oid=t.tgrelid
      JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relname='lesson_progress'
        AND t.tgname='academy_lesson_progress_identity_guard'
        AND NOT t.tgisinternal
    ),
    'Pilot-only lesson_progress trigger/function not present'

  UNION ALL
  SELECT
    '20_admin_enrollment_rpc_exists_and_permissions',
    to_regprocedure('private.admin_list_enrollments()') IS NOT NULL
    AND to_regprocedure('public.admin_list_enrollments()') IS NOT NULL
    AND (SELECT prosecdef FROM pg_proc WHERE oid=to_regprocedure('private.admin_list_enrollments()')) IS TRUE
    AND (SELECT prosecdef FROM pg_proc WHERE oid=to_regprocedure('public.admin_list_enrollments()')) IS FALSE
    AND pg_get_functiondef(to_regprocedure('private.admin_list_enrollments()')) LIKE '%auth.uid()%'
    AND pg_get_functiondef(to_regprocedure('private.admin_list_enrollments()')) LIKE '%private.is_admin()%'
    AND has_function_privilege('authenticated',to_regprocedure('private.admin_list_enrollments()'),'EXECUTE')
    AND NOT has_function_privilege('anon',to_regprocedure('private.admin_list_enrollments()'),'EXECUTE')
    AND has_function_privilege('authenticated',to_regprocedure('public.admin_list_enrollments()'),'EXECUTE')
    AND NOT has_function_privilege('anon',to_regprocedure('public.admin_list_enrollments()'),'EXECUTE'),
    'Private SECURITY DEFINER checks signed-in admin; public invoker wrapper is authenticated-only'

  UNION ALL
  SELECT
    '22_reconstructed_table_acl_matches_production_safety',
    -- Public content tables: authenticated CRUD for admin policies, but no
    -- client TRUNCATE; anon gets no data access; service_role gets no CRUD.
    has_table_privilege('authenticated','public.course_modules','SELECT')
    AND has_table_privilege('authenticated','public.course_modules','INSERT')
    AND has_table_privilege('authenticated','public.course_modules','UPDATE')
    AND has_table_privilege('authenticated','public.course_modules','DELETE')
    AND NOT has_table_privilege('authenticated','public.course_modules','TRUNCATE')
    AND NOT has_table_privilege('authenticated','public.course_modules','REFERENCES')
    AND NOT has_table_privilege('authenticated','public.course_modules','TRIGGER')
    AND NOT has_table_privilege('anon','public.course_modules','SELECT')
    AND NOT has_table_privilege('anon','public.course_modules','INSERT')
    AND NOT has_table_privilege('anon','public.course_modules','UPDATE')
    AND NOT has_table_privilege('anon','public.course_modules','DELETE')
    AND NOT has_table_privilege('anon','public.course_modules','TRUNCATE')
    AND NOT has_table_privilege('service_role','public.course_modules','SELECT')
    AND NOT has_table_privilege('service_role','public.course_modules','INSERT')
    AND NOT has_table_privilege('service_role','public.course_modules','UPDATE')
    AND NOT has_table_privilege('service_role','public.course_modules','DELETE')
    AND has_table_privilege('authenticated','public.course_lessons','SELECT')
    AND has_table_privilege('authenticated','public.course_lessons','INSERT')
    AND has_table_privilege('authenticated','public.course_lessons','UPDATE')
    AND has_table_privilege('authenticated','public.course_lessons','DELETE')
    AND NOT has_table_privilege('authenticated','public.course_lessons','TRUNCATE')
    AND NOT has_table_privilege('authenticated','public.course_lessons','REFERENCES')
    AND NOT has_table_privilege('authenticated','public.course_lessons','TRIGGER')
    AND NOT has_table_privilege('anon','public.course_lessons','SELECT')
    AND NOT has_table_privilege('anon','public.course_lessons','INSERT')
    AND NOT has_table_privilege('anon','public.course_lessons','UPDATE')
    AND NOT has_table_privilege('anon','public.course_lessons','DELETE')
    AND NOT has_table_privilege('anon','public.course_lessons','TRUNCATE')
    AND NOT has_table_privilege('service_role','public.course_lessons','SELECT')
    AND NOT has_table_privilege('service_role','public.course_lessons','INSERT')
    AND NOT has_table_privilege('service_role','public.course_lessons','UPDATE')
    AND NOT has_table_privilege('service_role','public.course_lessons','DELETE')
    -- Private payment settings must have no direct client/service grants.
    AND NOT EXISTS (
      SELECT 1
      FROM (VALUES ('anon'),('authenticated'),('service_role')) AS roles(role_name)
      CROSS JOIN (VALUES ('SELECT'),('INSERT'),('UPDATE'),('DELETE'),('TRUNCATE'),
                         ('REFERENCES'),('TRIGGER'),('MAINTAIN')) AS privileges(privilege_name)
      WHERE has_table_privilege(roles.role_name,'private.academy_payment_settings',privileges.privilege_name)
    ),
    'Production-safe ACL: authenticated CRUD but no TRUNCATE on content tables; anon has no content DML; private payment settings have no client/service privileges'

  UNION ALL
  SELECT
    '21_no_business_or_qa_data_imported',
    (SELECT count(*)=0 FROM public.courses)
    AND (SELECT count(*)=0 FROM public.course_modules)
    AND (SELECT count(*)=0 FROM public.course_lessons)
    AND (SELECT count(*)=0 FROM public.student_profiles)
    AND (SELECT count(*)=0 FROM public.enrollments)
    AND (SELECT count(*)=0 FROM public.lesson_progress)
    AND (SELECT count(*)=0 FROM public.payment_submissions)
    AND (SELECT count(*)=0 FROM public.lesson_assignments)
    AND (SELECT count(*)=0 FROM public.lesson_assessments)
    AND (SELECT count(*)=0 FROM public.assessment_questions)
    AND (SELECT count(*)=0 FROM public.assessment_answer_keys)
    AND (SELECT count(*)=0 FROM public.assessment_attempts)
    AND (SELECT count(*)=0 FROM public.assignment_submissions)
    AND (SELECT count(*)=0 FROM public.academy_certificates)
    AND (SELECT count(*)=0 FROM private.admin_users)
    AND (SELECT count(*)=0 FROM private.enrollment_admin_actions)
    AND (SELECT count(*)=0 FROM private.academy_payment_settings)
    AND (SELECT count(*)=0 FROM storage.objects
         WHERE bucket_id IN ('academy-payment-proofs','academy-assignment-submissions','academy-course-materials')),
    'Schema-only replay contains no Academy courses, content, users, enrollments, progress, payment settings/submissions, assessment or assignment records, certificates, admin rows or Storage objects'
)
SELECT
  CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS status,
  check_name,
  expected
FROM checks
ORDER BY check_name;
