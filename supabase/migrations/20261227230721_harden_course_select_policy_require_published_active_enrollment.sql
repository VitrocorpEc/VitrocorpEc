
drop policy if exists "Students can view their enrolled courses"
  on public.courses;

create policy "Students can view their enrolled courses"
  on public.courses
  for select
  to authenticated
  using (
    courses.status = 'published'
    and exists (
      select 1
      from public.enrollments as e
      where e.course_id = courses.id
        and e.user_id = (select auth.uid())
        and e.status = 'active'
        and (e.starts_at is null or e.starts_at <= now())
        and (e.expires_at is null or e.expires_at > now())
    )
  );
