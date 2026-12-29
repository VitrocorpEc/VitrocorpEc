
drop policy if exists "Students submit own assignments" on public.assignment_submissions;
create policy "Students submit own assignments" on public.assignment_submissions
for insert to authenticated
with check (
  user_id=auth.uid()
  and status='submitted'
  and score is null
  and reviewed_by is null
  and file_path like auth.uid()::text || '/' || assignment_id::text || '/%'
  and exists (
    select 1 from public.lesson_assignments a
    join public.course_lessons l on l.id=a.lesson_id
    join public.course_modules m on m.id=l.module_id
    join public.courses c on c.id=m.course_id
    join public.enrollments e on e.course_id=c.id
    where a.id=assignment_submissions.assignment_id and a.is_published
      and l.is_published and m.is_published and c.status='published'
      and e.user_id=auth.uid() and e.status='active'
      and (e.starts_at is null or e.starts_at<=now())
      and (e.expires_at is null or e.expires_at>now())
  )
);