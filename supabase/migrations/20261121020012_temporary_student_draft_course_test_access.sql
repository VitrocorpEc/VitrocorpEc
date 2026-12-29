create policy "Temporary test student can view draft test course"
on public.courses
for select
to authenticated
using (
  id = 'd8397b59-f5a7-4dbf-a7d9-a24f34dfed03'::uuid
  and (select auth.uid()) = '32473b65-282f-4d42-9099-918ad9a57eb7'::uuid
  and exists (
    select 1
    from public.enrollments e
    where e.course_id = courses.id
      and e.user_id = (select auth.uid())
      and e.status = 'active'
      and (e.starts_at is null or e.starts_at <= now())
      and (e.expires_at is null or e.expires_at > now())
  )
  and now() < '2026-11-21 04:00:00+00'::timestamptz
);

create policy "Temporary test student can view draft test modules"
on public.course_modules
for select
to authenticated
using (
  course_id = 'd8397b59-f5a7-4dbf-a7d9-a24f34dfed03'::uuid
  and (select auth.uid()) = '32473b65-282f-4d42-9099-918ad9a57eb7'::uuid
  and exists (
    select 1
    from public.enrollments e
    where e.course_id = course_modules.course_id
      and e.user_id = (select auth.uid())
      and e.status = 'active'
      and (e.starts_at is null or e.starts_at <= now())
      and (e.expires_at is null or e.expires_at > now())
  )
  and now() < '2026-11-21 04:00:00+00'::timestamptz
);

create policy "Temporary test student can view draft test lessons"
on public.course_lessons
for select
to authenticated
using (
  module_id in (
    select m.id
    from public.course_modules m
    where m.course_id = 'd8397b59-f5a7-4dbf-a7d9-a24f34dfed03'::uuid
  )
  and (select auth.uid()) = '32473b65-282f-4d42-9099-918ad9a57eb7'::uuid
  and exists (
    select 1
    from public.course_modules m
    join public.enrollments e on e.course_id = m.course_id
    where m.id = course_lessons.module_id
      and e.user_id = (select auth.uid())
      and e.status = 'active'
      and (e.starts_at is null or e.starts_at <= now())
      and (e.expires_at is null or e.expires_at > now())
  )
  and now() < '2026-11-21 04:00:00+00'::timestamptz
);