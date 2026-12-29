
create table public.lesson_progress (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson_id uuid not null references public.course_lessons(id) on delete cascade,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lesson_progress_user_lesson_key unique (user_id, lesson_id)
);

create index lesson_progress_lesson_id_idx
  on public.lesson_progress (lesson_id);

alter table public.lesson_progress enable row level security;

create policy "Students can view their own lesson progress"
  on public.lesson_progress
  for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "Admins can view all lesson progress"
  on public.lesson_progress
  for select
  to authenticated
  using ((select private.is_admin()));

create policy "Students can create progress for active enrollments"
  on public.lesson_progress
  for insert
  to authenticated
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1
      from public.course_lessons l
      join public.course_modules m on m.id = l.module_id
      join public.enrollments e on e.course_id = m.course_id
      where l.id = lesson_id
        and e.user_id = (select auth.uid())
        and e.status = 'active'
        and (e.starts_at is null or e.starts_at <= now())
        and (e.expires_at is null or e.expires_at > now())
    )
  );

create policy "Students can update their own lesson progress"
  on public.lesson_progress
  for update
  to authenticated
  using (
    (select auth.uid()) = user_id
    and exists (
      select 1
      from public.course_lessons l
      join public.course_modules m on m.id = l.module_id
      join public.enrollments e on e.course_id = m.course_id
      where l.id = lesson_id
        and e.user_id = (select auth.uid())
        and e.status = 'active'
        and (e.starts_at is null or e.starts_at <= now())
        and (e.expires_at is null or e.expires_at > now())
    )
  )
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1
      from public.course_lessons l
      join public.course_modules m on m.id = l.module_id
      join public.enrollments e on e.course_id = m.course_id
      where l.id = lesson_id
        and e.user_id = (select auth.uid())
        and e.status = 'active'
        and (e.starts_at is null or e.starts_at <= now())
        and (e.expires_at is null or e.expires_at > now())
    )
  );

grant select, insert, update on public.lesson_progress to authenticated;
