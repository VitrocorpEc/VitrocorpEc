-- CANDIDATE ONLY — NOT A MIGRATION. DO NOT EXECUTE DIRECTLY.
-- Captured from the live Production catalog on 2026-12-27.
-- Replaces the historical certificate default/function definitions after the
-- Academy certificate migrations have been replayed in an isolated Restore-Test DB.
--
-- Compatibility purpose:
--   * Production uses 16 random bytes for certificate_code (historical source used 6).
--   * Production's public verification function masks student_name.
--   * Production's issuance function enforces session completion plus the live
--     65% task/assessment rule; do not substitute Pilot's 70% latest-attempt rule.
--
-- No certificates, users, enrollments, or student data are copied or changed.
-- The functions are included verbatim from Production's catalog.
-- Never apply this candidate to Production or Pilot.
--
ALTER TABLE public.academy_certificates
  ALTER COLUMN certificate_code SET DEFAULT ('VC-'::text || upper(encode(gen_random_bytes(16), 'hex'::text)));

CREATE OR REPLACE FUNCTION public.verify_academy_certificate(p_code text)
 RETURNS TABLE(certificate_code text, student_name text, course_title text, issued_at timestamp with time zone, status text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT
    c.certificate_code,
    CASE
      WHEN c.student_name IS NULL OR trim(c.student_name) = ''
        THEN NULL
      ELSE array_to_string(
        ARRAY(
          SELECT left(w.word, 1) || '***'
          FROM unnest(
            regexp_split_to_array(trim(c.student_name), '[[:space:]]+')
          ) AS w(word)
        ),
        ' '
      )
    END AS student_name,
    c.course_title,
    c.issued_at,
    c.status
  FROM public.academy_certificates c
  WHERE upper(c.certificate_code) = upper(trim(p_code))
  LIMIT 1;
$function$;

CREATE OR REPLACE FUNCTION public.admin_issue_academy_certificate(p_user_id uuid, p_course_id uuid, p_student_name text)
 RETURNS TABLE(id uuid, certificate_code text, issued_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'auth', 'pg_temp'
AS $function$
declare
  v_total integer;
  v_completed integer;
  v_course_title text;
  v_id uuid;
  v_code text;
  v_issued timestamptz;
begin
  if not private.is_admin() then
    raise exception 'No autorizado para emitir certificados.';
  end if;

  if nullif(trim(p_student_name), '') is null then
    raise exception 'El nombre del estudiante es obligatorio.';
  end if;

  if not exists (
    select 1
    from public.enrollments e
    where e.user_id = p_user_id
      and e.course_id = p_course_id
      and e.status = 'active'
      and (e.starts_at is null or e.starts_at <= now())
      and (e.expires_at is null or e.expires_at > now())
  ) then
    raise exception 'El estudiante no tiene una matrícula activa y vigente.';
  end if;

  select c.title into v_course_title
  from public.courses c
  where c.id = p_course_id and c.status = 'published';

  if v_course_title is null then
    raise exception 'El curso debe estar publicado para emitir certificados.';
  end if;

  select count(*) into v_total
  from public.course_lessons l
  join public.course_modules m on m.id = l.module_id
  where m.course_id = p_course_id
    and m.is_published = true
    and l.is_published = true;

  if v_total = 0 then
    raise exception 'El curso no tiene sesiones publicadas.';
  end if;

  select count(distinct lp.lesson_id) into v_completed
  from public.lesson_progress lp
  join public.course_lessons l on l.id = lp.lesson_id
  join public.course_modules m on m.id = l.module_id
  where lp.user_id = p_user_id
    and lp.completed_at is not null
    and m.course_id = p_course_id
    and m.is_published = true
    and l.is_published = true;

  if v_completed < v_total then
    raise exception 'No se puede emitir: el estudiante aún no ha completado todas las sesiones.';
  end if;

  if exists (
    select 1
    from public.lesson_assignments a
    join public.course_lessons l on l.id = a.lesson_id
    join public.course_modules m on m.id = l.module_id
    where m.course_id = p_course_id
      and m.is_published = true
      and l.is_published = true
      and a.is_published = true
      and not exists (
        select 1
        from public.assignment_submissions s
        where s.assignment_id = a.id
          and s.user_id = p_user_id
          and s.status = 'reviewed'
          and s.reviewed_by is not null
          and s.reviewed_at is not null
          and s.score is not null
          and s.score >= a.max_score * 0.65
      )
  ) then
    raise exception 'No se puede emitir: todas las tareas publicadas deben estar calificadas y aprobadas con al menos el 65%%.';
  end if;

  if exists (
    select 1
    from public.lesson_assessments a
    join public.course_lessons l on l.id = a.lesson_id
    join public.course_modules m on m.id = l.module_id
    where m.course_id = p_course_id
      and m.is_published = true
      and l.is_published = true
      and a.is_published = true
      and not exists (
        select 1
        from public.assessment_attempts s
        where s.assessment_id = a.id
          and s.user_id = p_user_id
          and s.status = 'reviewed'
          and s.reviewed_by is not null
          and s.reviewed_at is not null
          and s.score is not null
          and s.score >= a.max_score * 0.65
      )
  ) then
    raise exception 'No se puede emitir: todas las evaluaciones publicadas deben estar calificadas y aprobadas con al menos el 65%%.';
  end if;

  insert into public.academy_certificates(
    user_id, course_id, student_name, course_title, issued_by
  )
  values (
    p_user_id, p_course_id, trim(p_student_name), v_course_title, auth.uid()
  )
  on conflict(user_id, course_id) do nothing
  returning academy_certificates.id,
            academy_certificates.certificate_code,
            academy_certificates.issued_at
  into v_id, v_code, v_issued;

  if v_id is null then
    select c.id, c.certificate_code, c.issued_at
    into v_id, v_code, v_issued
    from public.academy_certificates c
    where c.user_id = p_user_id and c.course_id = p_course_id;
  end if;

  return query select v_id, v_code, v_issued;
end;
$function$;
