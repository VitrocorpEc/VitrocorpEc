
create table if not exists public.lesson_assignments (
  id uuid primary key default gen_random_uuid(),
  lesson_id uuid not null unique references public.course_lessons(id) on delete cascade,
  title text not null,
  instructions text not null,
  accepted_file_types text[] not null default array['application/pdf','image/jpeg','image/png','image/webp'],
  max_file_size_mb integer not null default 10 check (max_file_size_mb between 1 and 25),
  max_score numeric(5,2) not null default 10 check (max_score = 10),
  rubric jsonb not null default '[]'::jsonb,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.lesson_assessments (
  id uuid primary key default gen_random_uuid(),
  lesson_id uuid not null unique references public.course_lessons(id) on delete cascade,
  title text not null,
  instructions text not null default 'Responde las tres preguntas. Cada respuesta correcta vale 1 punto.',
  max_score numeric(5,2) not null default 3 check (max_score = 3),
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.assessment_questions (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references public.lesson_assessments(id) on delete cascade,
  prompt text not null,
  question_type text not null default 'open_text' check (question_type in ('open_text','multiple_choice')),
  options jsonb,
  points numeric(5,2) not null default 1 check (points = 1),
  sort_order integer not null,
  created_at timestamptz not null default now(),
  unique (assessment_id, sort_order),
  check ((question_type = 'open_text' and options is null) or (question_type = 'multiple_choice' and jsonb_typeof(options) = 'array'))
);

create table if not exists public.assessment_answer_keys (
  question_id uuid primary key references public.assessment_questions(id) on delete cascade,
  expected_answer text not null,
  teacher_notes text,
  updated_at timestamptz not null default now()
);

create table if not exists public.assessment_attempts (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references public.lesson_assessments(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  responses jsonb not null,
  score numeric(5,2),
  status text not null default 'submitted' check (status in ('submitted','reviewed')),
  feedback text,
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  submitted_at timestamptz not null default now(),
  unique (assessment_id,user_id)
);

create table if not exists public.assignment_submissions (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.lesson_assignments(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  file_path text not null,
  comment text,
  score numeric(5,2),
  status text not null default 'submitted' check (status in ('submitted','reviewed')),
  feedback text,
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  submitted_at timestamptz not null default now(),
  unique (assignment_id,user_id)
);

alter table public.lesson_assignments enable row level security;
alter table public.lesson_assessments enable row level security;
alter table public.assessment_questions enable row level security;
alter table public.assessment_answer_keys enable row level security;
alter table public.assessment_attempts enable row level security;
alter table public.assignment_submissions enable row level security;

grant select, insert, update, delete on public.lesson_assignments, public.lesson_assessments, public.assessment_questions to authenticated;
grant select on public.assessment_answer_keys to authenticated;
grant select, insert, update on public.assessment_attempts, public.assignment_submissions to authenticated;

drop policy if exists "Admins manage lesson assignments" on public.lesson_assignments;
create policy "Admins manage lesson assignments" on public.lesson_assignments for all to authenticated using (private.is_admin()) with check (private.is_admin());
drop policy if exists "Enrolled students read published assignments" on public.lesson_assignments;
create policy "Enrolled students read published assignments" on public.lesson_assignments for select to authenticated using (
  is_published and exists (
    select 1 from public.course_lessons l
    join public.course_modules m on m.id=l.module_id
    join public.courses c on c.id=m.course_id
    join public.enrollments e on e.course_id=c.id
    where l.id=lesson_assignments.lesson_id and l.is_published and m.is_published
      and c.status='published' and e.user_id=auth.uid() and e.status='active'
      and (e.starts_at is null or e.starts_at<=now()) and (e.expires_at is null or e.expires_at>now())
  )
);

drop policy if exists "Admins manage lesson assessments" on public.lesson_assessments;
create policy "Admins manage lesson assessments" on public.lesson_assessments for all to authenticated using (private.is_admin()) with check (private.is_admin());
drop policy if exists "Enrolled students read published assessments" on public.lesson_assessments;
create policy "Enrolled students read published assessments" on public.lesson_assessments for select to authenticated using (
  is_published and exists (
    select 1 from public.course_lessons l
    join public.course_modules m on m.id=l.module_id
    join public.courses c on c.id=m.course_id
    join public.enrollments e on e.course_id=c.id
    where l.id=lesson_assessments.lesson_id and l.is_published and m.is_published
      and c.status='published' and e.user_id=auth.uid() and e.status='active'
      and (e.starts_at is null or e.starts_at<=now()) and (e.expires_at is null or e.expires_at>now())
  )
);

drop policy if exists "Admins manage assessment questions" on public.assessment_questions;
create policy "Admins manage assessment questions" on public.assessment_questions for all to authenticated using (private.is_admin()) with check (private.is_admin());
drop policy if exists "Enrolled students read assessment questions" on public.assessment_questions;
create policy "Enrolled students read assessment questions" on public.assessment_questions for select to authenticated using (
  exists (
    select 1 from public.lesson_assessments a
    join public.course_lessons l on l.id=a.lesson_id
    join public.course_modules m on m.id=l.module_id
    join public.courses c on c.id=m.course_id
    join public.enrollments e on e.course_id=c.id
    where a.id=assessment_questions.assessment_id and a.is_published and l.is_published
      and m.is_published and c.status='published' and e.user_id=auth.uid()
      and e.status='active' and (e.starts_at is null or e.starts_at<=now())
      and (e.expires_at is null or e.expires_at>now())
  )
);

drop policy if exists "Admins read answer keys" on public.assessment_answer_keys;
create policy "Admins read answer keys" on public.assessment_answer_keys for all to authenticated using (private.is_admin()) with check (private.is_admin());

drop policy if exists "Admins manage assessment attempts" on public.assessment_attempts;
create policy "Admins manage assessment attempts" on public.assessment_attempts for all to authenticated using (private.is_admin()) with check (private.is_admin());
drop policy if exists "Students read own assessment attempts" on public.assessment_attempts;
create policy "Students read own assessment attempts" on public.assessment_attempts for select to authenticated using (user_id=auth.uid());
drop policy if exists "Students submit own assessment attempts" on public.assessment_attempts;
create policy "Students submit own assessment attempts" on public.assessment_attempts for insert to authenticated with check (
  user_id=auth.uid() and status='submitted' and score is null and reviewed_by is null
  and exists (
    select 1 from public.lesson_assessments a
    join public.course_lessons l on l.id=a.lesson_id
    join public.course_modules m on m.id=l.module_id
    join public.courses c on c.id=m.course_id
    join public.enrollments e on e.course_id=c.id
    where a.id=assessment_attempts.assessment_id and a.is_published and l.is_published
      and m.is_published and c.status='published' and e.user_id=auth.uid()
      and e.status='active' and (e.starts_at is null or e.starts_at<=now())
      and (e.expires_at is null or e.expires_at>now())
  )
);

drop policy if exists "Admins manage assignment submissions" on public.assignment_submissions;
create policy "Admins manage assignment submissions" on public.assignment_submissions for all to authenticated using (private.is_admin()) with check (private.is_admin());
drop policy if exists "Students read own assignment submissions" on public.assignment_submissions;
create policy "Students read own assignment submissions" on public.assignment_submissions for select to authenticated using (user_id=auth.uid());
drop policy if exists "Students submit own assignments" on public.assignment_submissions;
create policy "Students submit own assignments" on public.assignment_submissions for insert to authenticated with check (
  user_id=auth.uid() and status='submitted' and score is null and reviewed_by is null
  and exists (
    select 1 from public.lesson_assignments a
    join public.course_lessons l on l.id=a.lesson_id
    join public.course_modules m on m.id=l.module_id
    join public.courses c on c.id=m.course_id
    join public.enrollments e on e.course_id=c.id
    where a.id=assignment_submissions.assignment_id and a.is_published and l.is_published
      and m.is_published and c.status='published' and e.user_id=auth.uid()
      and e.status='active' and (e.starts_at is null or e.starts_at<=now())
      and (e.expires_at is null or e.expires_at>now())
  )
);

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('academy-assignment-submissions','academy-assignment-submissions',false,10485760,array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=false,file_size_limit=10485760,allowed_mime_types=array['application/pdf','image/jpeg','image/png','image/webp'];

drop policy if exists "Students upload own assignment files" on storage.objects;
create policy "Students upload own assignment files" on storage.objects for insert to authenticated with check (
  bucket_id='academy-assignment-submissions'
  and (storage.foldername(name))[1]=auth.uid()::text
  and exists (
    select 1 from public.lesson_assignments a
    join public.course_lessons l on l.id=a.lesson_id
    join public.course_modules m on m.id=l.module_id
    join public.courses c on c.id=m.course_id
    join public.enrollments e on e.course_id=c.id
    where a.id::text=(storage.foldername(name))[2] and a.is_published
      and l.is_published and m.is_published and c.status='published'
      and e.user_id=auth.uid() and e.status='active'
      and (e.starts_at is null or e.starts_at<=now()) and (e.expires_at is null or e.expires_at>now())
  )
);
drop policy if exists "Students read own assignment files" on storage.objects;
create policy "Students read own assignment files" on storage.objects for select to authenticated using (
  bucket_id='academy-assignment-submissions' and (storage.foldername(name))[1]=auth.uid()::text
);
drop policy if exists "Admins read assignment files" on storage.objects;
create policy "Admins read assignment files" on storage.objects for select to authenticated using (
  bucket_id='academy-assignment-submissions' and private.is_admin()
);
