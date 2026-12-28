-- Disposable functional acceptance test for ACADEMY-ASSESSMENT-VERSIONING-CANDIDATE.sql.
-- Runs after the validated 21-record baseline and candidate in GitHub Actions.
-- All Auth/course/enrollment/assessment fixtures are synthetic and rolled back.
-- Never run against Production, Pilot, or the preserved Restore-Test database.

BEGIN;

DO $fixture_users$
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
    ('00000000-0000-4000-8000-000000000101','authenticated','authenticated',
     'assessment-student-fixture@example.invalid','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now()),
    ('00000000-0000-4000-8000-000000000102','authenticated','authenticated',
     'assessment-admin-fixture@example.invalid','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now());

  INSERT INTO private.admin_users (user_id)
  VALUES ('00000000-0000-4000-8000-000000000102');
END;
$fixture_users$;

INSERT INTO public.courses (
  id, slug, title, description, price, currency,
  access_duration_days, status, created_at, updated_at
) VALUES (
  '00000000-0000-4000-8000-000000000201',
  'assessment-versioning-fixture',
  'Assessment Versioning Fixture',
  'Synthetic course used only by a disposable CI test.',
  0, 'USD', 30, 'published', pg_catalog.now(), pg_catalog.now()
);

INSERT INTO public.course_modules (
  id, course_id, title, description, sort_order, is_published, created_at, updated_at
) VALUES (
  '00000000-0000-4000-8000-000000000202',
  '00000000-0000-4000-8000-000000000201',
  'Fixture Module', 'Synthetic module.', 1, true, pg_catalog.now(), pg_catalog.now()
);

INSERT INTO public.course_lessons (
  id, module_id, title, description, sort_order, duration_minutes, is_published, created_at, updated_at
) VALUES (
  '00000000-0000-4000-8000-000000000203',
  '00000000-0000-4000-8000-000000000202',
  'Fixture Lesson', 'Synthetic lesson.', 1, 10, true, pg_catalog.now(), pg_catalog.now()
);

INSERT INTO public.course_lessons (
  id, module_id, title, description, sort_order, duration_minutes, is_published, created_at, updated_at
) VALUES (
  '00000000-0000-4000-8000-000000000209',
  '00000000-0000-4000-8000-000000000202',
  'Fixture Lesson Without Attempts', 'Synthetic lesson for the no-attempt editor path.',
  2, 10, true, pg_catalog.now(), pg_catalog.now()
);

INSERT INTO public.enrollments (
  id, user_id, course_id, status, purchase_type, starts_at, expires_at, created_at, updated_at
) VALUES (
  '00000000-0000-4000-8000-000000000204',
  '00000000-0000-4000-8000-000000000101',
  '00000000-0000-4000-8000-000000000201',
  'active', 'initial', pg_catalog.now() - interval '1 minute',
  pg_catalog.now() + interval '1 day', pg_catalog.now(), pg_catalog.now()
);

INSERT INTO public.lesson_assessments (
  id, lesson_id, title, instructions, max_score, is_published, created_at, updated_at,
  max_attempts, passing_score
) VALUES (
  '00000000-0000-4000-8000-000000000205',
  '00000000-0000-4000-8000-000000000203',
  'Fixture Assessment v1', 'Answer all three questions.', 3, true,
  pg_catalog.now(), pg_catalog.now(), 2, 2
);

INSERT INTO public.assessment_questions (
  id, assessment_id, prompt, question_type, options, points, sort_order, created_at
) VALUES
  ('00000000-0000-4000-8000-000000000206','00000000-0000-4000-8000-000000000205','Question 1','open_text',NULL,1,1,pg_catalog.now()),
  ('00000000-0000-4000-8000-000000000207','00000000-0000-4000-8000-000000000205','Question 2','open_text',NULL,1,2,pg_catalog.now()),
  ('00000000-0000-4000-8000-000000000208','00000000-0000-4000-8000-000000000205','Question 3','open_text',NULL,1,3,pg_catalog.now());

INSERT INTO public.assessment_answer_keys (question_id, expected_answer, teacher_notes)
VALUES
  ('00000000-0000-4000-8000-000000000206','Expected 1',NULL),
  ('00000000-0000-4000-8000-000000000207','Expected 2',NULL),
  ('00000000-0000-4000-8000-000000000208','Expected 3',NULL);

-- TEST 1: first attempt is numbered 1; another submission while pending is rejected.
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000101","role":"authenticated"}',true);

DO $first_attempt$
DECLARE
  v_number integer;
  v_message text;
BEGIN
  IF auth.uid() <> '00000000-0000-4000-8000-000000000101'::uuid THEN
    RAISE EXCEPTION 'Fixture student JWT claim was not recognized.';
  END IF;

  INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
  VALUES (
    '00000000-0000-4000-8000-000000000205',
    auth.uid(),
    '{"q1":"a","q2":"b","q3":"c"}'::jsonb
  );

  SELECT attempt_number INTO v_number
  FROM public.assessment_attempts
  WHERE assessment_id='00000000-0000-4000-8000-000000000205'
    AND user_id=auth.uid();
  IF v_number <> 1 THEN
    RAISE EXCEPTION 'Expected attempt_number=1; got %.', v_number;
  END IF;

  BEGIN
    INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
    VALUES (
      '00000000-0000-4000-8000-000000000205',
      auth.uid(),
      '{"q1":"again"}'::jsonb
    );
    RAISE EXCEPTION 'Second submission while pending was unexpectedly accepted.';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message <> 'Tu intento anterior sigue pendiente de revisión.' THEN
      RAISE;
    END IF;
  END;
END;
$first_attempt$;

RESET ROLE;

-- Teacher review 1: fail attempt 1, then allow attempt 2.
UPDATE public.assessment_attempts
SET status='reviewed', score=1,
    reviewed_by='00000000-0000-4000-8000-000000000102',
    reviewed_at=pg_catalog.now()
WHERE assessment_id='00000000-0000-4000-8000-000000000205'
  AND user_id='00000000-0000-4000-8000-000000000101'
  AND attempt_number=1;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000101","role":"authenticated"}',true);

DO $second_attempt$
DECLARE
  v_number integer;
  v_message text;
BEGIN
  INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
  VALUES (
    '00000000-0000-4000-8000-000000000205',
    auth.uid(),
    '{"q1":"new","q2":"new","q3":"new"}'::jsonb
  );

  SELECT attempt_number INTO v_number
  FROM public.assessment_attempts
  WHERE assessment_id='00000000-0000-4000-8000-000000000205'
    AND user_id=auth.uid() AND attempt_number=2;
  IF v_number <> 2 THEN
    RAISE EXCEPTION 'Expected attempt_number=2 after reviewed failure; got %.', v_number;
  END IF;

  BEGIN
    INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
    VALUES (
      '00000000-0000-4000-8000-000000000205',
      auth.uid(),
      '{"q1":"premature"}'::jsonb
    );
    RAISE EXCEPTION 'Another submission while attempt 2 was pending was unexpectedly accepted.';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message <> 'Tu intento anterior sigue pendiente de revisión.' THEN
      RAISE;
    END IF;
  END;
END;
$second_attempt$;

RESET ROLE;

-- Teacher review 2: approve attempt 2. Further attempts must be blocked.
UPDATE public.assessment_attempts
SET status='reviewed', score=2,
    reviewed_by='00000000-0000-4000-8000-000000000102',
    reviewed_at=pg_catalog.now()
WHERE assessment_id='00000000-0000-4000-8000-000000000205'
  AND user_id='00000000-0000-4000-8000-000000000101'
  AND attempt_number=2;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000101","role":"authenticated"}',true);

DO $approved_lock$
DECLARE
  v_message text;
BEGIN
  BEGIN
    INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
    VALUES (
      '00000000-0000-4000-8000-000000000205',
      auth.uid(),
      '{"q1":"after pass"}'::jsonb
    );
    RAISE EXCEPTION 'A further attempt after approval was unexpectedly accepted.';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message <> 'La evaluación ya está aprobada; no se permiten más intentos.' THEN
      RAISE;
    END IF;
  END;
END;
$approved_lock$;

RESET ROLE;

-- TEST 2: admin edits an assessment with history; v1 is archived, v2 is created,
-- prior attempts remain attached to v1. This also exercises answer-key DML ACL/RLS.
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000102',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000102","role":"authenticated"}',true);

DO $version_edit$
DECLARE
  v_new_id uuid;
  v_old_current boolean;
  v_new_version integer;
  v_old_attempt_count integer;
BEGIN
  IF NOT private.is_admin() THEN
    RAISE EXCEPTION 'Fixture admin was not recognized by private.is_admin().';
  END IF;

  v_new_id := public.admin_save_academy_assessment(
    '00000000-0000-4000-8000-000000000205',
    '00000000-0000-4000-8000-000000000203',
    'Fixture Assessment v2',
    'Updated fixture instructions.',
    2,
    2,
    true,
    jsonb_build_array(
      jsonb_build_object('prompt','Version 2 Question 1','question_type','open_text','points',1,'expected_answer','Expected v2-1'),
      jsonb_build_object('prompt','Version 2 Question 2','question_type','open_text','points',1,'expected_answer','Expected v2-2'),
      jsonb_build_object('prompt','Version 2 Question 3','question_type','open_text','points',1,'expected_answer','Expected v2-3')
    )
  );

  SELECT is_current INTO v_old_current
  FROM public.lesson_assessments
  WHERE id='00000000-0000-4000-8000-000000000205';
  IF v_old_current IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Original assessment was not archived.';
  END IF;

  SELECT version_number INTO v_new_version
  FROM public.lesson_assessments
  WHERE id=v_new_id AND is_current IS TRUE;
  IF v_new_version <> 2 THEN
    RAISE EXCEPTION 'Expected new current version_number=2; got %.', v_new_version;
  END IF;

  SELECT count(*) INTO v_old_attempt_count
  FROM public.assessment_attempts
  WHERE assessment_id='00000000-0000-4000-8000-000000000205'
    AND user_id='00000000-0000-4000-8000-000000000101';
  IF v_old_attempt_count <> 2 THEN
    RAISE EXCEPTION 'Expected two historical attempts to remain attached to v1; got %.', v_old_attempt_count;
  END IF;

  IF (SELECT count(*) FROM public.assessment_answer_keys k
      JOIN public.assessment_questions q ON q.id=k.question_id
      WHERE q.assessment_id=v_new_id) <> 3 THEN
    RAISE EXCEPTION 'Expected three new teacher answer keys; editor SECURITY INVOKER write failed.';
  END IF;
END;
$version_edit$;

RESET ROLE;

-- TEST 3: archived version cannot accept a new student attempt; current v2 can.
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000101","role":"authenticated"}',true);

DO $archived_gate$
DECLARE
  v_message text;
  v_new_id uuid;
  v_number integer;
  v_archived_assessment_count integer;
  v_archived_question_count integer;
  v_current_assessment_count integer;
  v_current_question_count integer;
BEGIN
  SELECT id INTO v_new_id
  FROM public.lesson_assessments
  WHERE lesson_id='00000000-0000-4000-8000-000000000203'
    AND is_current IS TRUE;

  BEGIN
    INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
    VALUES (
      '00000000-0000-4000-8000-000000000205',
      auth.uid(),
      '{"q1":"archived"}'::jsonb
    );
    RAISE EXCEPTION 'Archived assessment unexpectedly accepted a new attempt.';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message <> 'La evaluación no está publicada o ya no es la versión activa.' THEN
      RAISE;
    END IF;
  END;

  INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
  VALUES (v_new_id,auth.uid(),'{"q1":"v2 attempt 1"}'::jsonb);

  SELECT attempt_number INTO v_number
  FROM public.assessment_attempts
  WHERE assessment_id=v_new_id AND user_id=auth.uid();
  IF v_number <> 1 THEN
    RAISE EXCEPTION 'New assessment version should start at attempt 1; got %.', v_number;
  END IF;

  SELECT count(*) INTO v_archived_assessment_count
  FROM public.lesson_assessments
  WHERE id='00000000-0000-4000-8000-000000000205';
  SELECT count(*) INTO v_archived_question_count
  FROM public.assessment_questions
  WHERE assessment_id='00000000-0000-4000-8000-000000000205';
  SELECT count(*) INTO v_current_assessment_count
  FROM public.lesson_assessments
  WHERE id=v_new_id;
  SELECT count(*) INTO v_current_question_count
  FROM public.assessment_questions
  WHERE assessment_id=v_new_id;

  IF v_archived_assessment_count <> 0 OR v_archived_question_count <> 0 THEN
    RAISE EXCEPTION 'Student could read an archived assessment or its questions (assessment %, questions %).',
      v_archived_assessment_count, v_archived_question_count;
  END IF;
  IF v_current_assessment_count <> 1 OR v_current_question_count <> 3 THEN
    RAISE EXCEPTION 'Student could not read the current published assessment and its questions (assessment %, questions %).',
      v_current_assessment_count, v_current_question_count;
  END IF;
END;
$archived_gate$;

RESET ROLE;

-- TEST 3A: administrators retain access to archived assessments and their historical questions.
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000102',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000102","role":"authenticated"}',true);

DO $admin_archived_read$
DECLARE
  v_assessment_count integer;
  v_question_count integer;
BEGIN
  IF NOT private.is_admin() THEN
    RAISE EXCEPTION 'Fixture admin was not recognized when testing archived reads.';
  END IF;

  SELECT count(*) INTO v_assessment_count
  FROM public.lesson_assessments
  WHERE id='00000000-0000-4000-8000-000000000205';
  SELECT count(*) INTO v_question_count
  FROM public.assessment_questions
  WHERE assessment_id='00000000-0000-4000-8000-000000000205';

  IF v_assessment_count <> 1 OR v_question_count <> 3 THEN
    RAISE EXCEPTION 'Administrator lost access to archived assessment history (assessment %, questions %).',
      v_assessment_count, v_question_count;
  END IF;
END;
$admin_archived_read$;

RESET ROLE;

-- TEST 4: version 2 is capped at two attempts even after two reviewed failures.
UPDATE public.assessment_attempts
SET status='reviewed', score=1,
    reviewed_by='00000000-0000-4000-8000-000000000102',
    reviewed_at=pg_catalog.now()
WHERE assessment_id=(
  SELECT id FROM public.lesson_assessments
  WHERE lesson_id='00000000-0000-4000-8000-000000000203'
    AND is_current IS TRUE
)
AND user_id='00000000-0000-4000-8000-000000000101'
AND attempt_number=1;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000101","role":"authenticated"}',true);

DO $attempt_limit$
DECLARE
  v_current_id uuid;
  v_number integer;
  v_message text;
BEGIN
  SELECT id INTO v_current_id
  FROM public.lesson_assessments
  WHERE lesson_id='00000000-0000-4000-8000-000000000203'
    AND is_current IS TRUE;

  INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
  VALUES (v_current_id,auth.uid(),'{"q1":"v2 attempt 2"}'::jsonb);

  SELECT attempt_number INTO v_number
  FROM public.assessment_attempts
  WHERE assessment_id=v_current_id AND user_id=auth.uid()
    AND attempt_number=2;
  IF v_number <> 2 THEN
    RAISE EXCEPTION 'Expected version 2 attempt_number=2; got %.', v_number;
  END IF;
END;
$attempt_limit$;

RESET ROLE;

UPDATE public.assessment_attempts
SET status='reviewed', score=1,
    reviewed_by='00000000-0000-4000-8000-000000000102',
    reviewed_at=pg_catalog.now()
WHERE assessment_id=(
  SELECT id FROM public.lesson_assessments
  WHERE lesson_id='00000000-0000-4000-8000-000000000203'
    AND is_current IS TRUE
)
AND user_id='00000000-0000-4000-8000-000000000101'
AND attempt_number=2;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000101","role":"authenticated"}',true);

DO $attempt_limit_enforced$
DECLARE
  v_current_id uuid;
  v_message text;
BEGIN
  SELECT id INTO v_current_id
  FROM public.lesson_assessments
  WHERE lesson_id='00000000-0000-4000-8000-000000000203'
    AND is_current IS TRUE;

  BEGIN
    INSERT INTO public.assessment_attempts (assessment_id,user_id,responses)
    VALUES (v_current_id,auth.uid(),'{"q1":"v2 attempt 3"}'::jsonb);
    RAISE EXCEPTION 'Attempt exceeding max_attempts was unexpectedly accepted.';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message <> 'Se alcanzó el máximo de 2 intentos permitidos.' THEN
      RAISE;
    END IF;
  END;
END;
$attempt_limit_enforced$;

RESET ROLE;

-- TEST 5: create and update an assessment before the first student attempt.
-- This exercises the RPC's no-history UPDATE branch and answer-key cascade.
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000102',true);
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000102","role":"authenticated"}',true);

DO $create_then_update_without_attempts$
DECLARE
  v_assessment_id uuid;
  v_update_id uuid;
  v_old_question_id uuid;
  v_version integer;
  v_attempt_limit integer;
  v_question_count integer;
  v_answer_key_count integer;
  v_title text;
  v_published boolean;
  v_passing_score numeric;
BEGIN
  v_assessment_id := public.admin_save_academy_assessment(
    NULL,
    '00000000-0000-4000-8000-000000000209',
    'No-history assessment v1',
    'Initial instructions.',
    1,
    2,
    false,
    jsonb_build_array(
      jsonb_build_object('prompt','Initial question','question_type','open_text','points',3,'expected_answer','Initial expected answer')
    )
  );

  SELECT id INTO v_old_question_id
  FROM public.assessment_questions
  WHERE assessment_id=v_assessment_id;

  IF v_old_question_id IS NULL THEN
    RAISE EXCEPTION 'Initial admin RPC did not create a question.';
  END IF;

  v_update_id := public.admin_save_academy_assessment(
    v_assessment_id,
    '00000000-0000-4000-8000-000000000209',
    'No-history assessment v1 updated',
    'Updated instructions.',
    2,
    2.25,
    true,
    jsonb_build_array(
      jsonb_build_object('prompt','Replacement question 1','question_type','open_text','points',1.5,'expected_answer','Replacement answer 1'),
      jsonb_build_object('prompt','Replacement question 2','question_type','open_text','points',1.5,'expected_answer','Replacement answer 2')
    )
  );

  IF v_update_id IS DISTINCT FROM v_assessment_id THEN
    RAISE EXCEPTION 'Updating an assessment without attempts unexpectedly created a new version.';
  END IF;

  SELECT version_number, max_attempts, title, is_published, passing_score
  INTO v_version, v_attempt_limit, v_title, v_published, v_passing_score
  FROM public.lesson_assessments
  WHERE id=v_assessment_id AND is_current IS TRUE;

  IF v_version <> 1 OR v_attempt_limit <> 2 OR v_title <> 'No-history assessment v1 updated'
     OR v_published IS DISTINCT FROM true OR v_passing_score <> 2.25 THEN
    RAISE EXCEPTION 'No-history update did not correctly update the current version metadata.';
  END IF;

  SELECT count(*) INTO v_question_count
  FROM public.assessment_questions WHERE assessment_id=v_assessment_id;
  SELECT count(*) INTO v_answer_key_count
  FROM public.assessment_answer_keys AS answer_key
  JOIN public.assessment_questions AS question ON question.id=answer_key.question_id
  WHERE question.assessment_id=v_assessment_id;

  IF v_question_count <> 2 OR v_answer_key_count <> 2 THEN
    RAISE EXCEPTION 'No-history update did not replace questions and answer keys cleanly.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.assessment_questions WHERE id=v_old_question_id) THEN
    RAISE EXCEPTION 'Old question was not removed during no-history update.';
  END IF;
END;
$create_then_update_without_attempts$;

RESET ROLE;

ROLLBACK;

SELECT 'PASS | attempt numbering, pending-review lock, retry-after-fail, approval lock, version archive, historical preservation, student archived-version read denial, current-version read access, admin archive read access, answer-key RLS/ACL, max-attempt enforcement and create/update before first attempt' AS result;
