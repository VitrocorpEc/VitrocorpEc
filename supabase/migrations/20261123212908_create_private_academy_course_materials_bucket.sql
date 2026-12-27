
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'academy-course-materials',
  'academy-course-materials',
  false,
  52428800,
  array['application/pdf', 'text/markdown', 'text/plain']
);

create policy "Academy admins manage course materials"
on storage.objects
for all
to authenticated
using (
  bucket_id = 'academy-course-materials'
  and (select private.is_admin())
  and exists (
    select 1
    from public.courses c
    where c.id::text = (storage.foldername(name))[1]
  )
)
with check (
  bucket_id = 'academy-course-materials'
  and (select private.is_admin())
  and exists (
    select 1
    from public.courses c
    where c.id::text = (storage.foldername(name))[1]
  )
);

create policy "Enrolled students read published course materials"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'academy-course-materials'
  and exists (
    select 1
    from public.courses c
    join public.enrollments e on e.course_id = c.id
    where c.id::text = (storage.foldername(name))[1]
      and c.status = 'published'
      and e.user_id = (select auth.uid())
      and e.status = 'active'
      and (e.starts_at is null or e.starts_at <= now())
      and (e.expires_at is null or e.expires_at > now())
  )
);
