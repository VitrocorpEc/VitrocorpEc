
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to authenticated;

create table if not exists private.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table private.admin_users enable row level security;
revoke all on table private.admin_users from public, anon, authenticated;

create or replace function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from private.admin_users a
    where a.user_id = (select auth.uid())
  );
$$;
revoke all on function private.is_admin() from public, anon;
grant execute on function private.is_admin() to authenticated;

-- Administrator membership is provisioned separately after the Auth account exists.
-- Do not seed a fixed user UUID in the portable Academy baseline.

drop policy if exists "Admins can view all courses" on public.courses;
create policy "Admins can view all courses"
on public.courses for select
to authenticated
using ((select private.is_admin()));

drop policy if exists "Admins can create courses" on public.courses;
create policy "Admins can create courses"
on public.courses for insert
to authenticated
with check ((select private.is_admin()));

drop policy if exists "Admins can update courses" on public.courses;
create policy "Admins can update courses"
on public.courses for update
to authenticated
using ((select private.is_admin()))
with check ((select private.is_admin()));

drop policy if exists "Admins can delete courses" on public.courses;
create policy "Admins can delete courses"
on public.courses for delete
to authenticated
using ((select private.is_admin()));

drop policy if exists "Admins can view all student profiles" on public.student_profiles;
create policy "Admins can view all student profiles"
on public.student_profiles for select
to authenticated
using ((select private.is_admin()));

drop policy if exists "Admins can view all enrollments" on public.enrollments;
create policy "Admins can view all enrollments"
on public.enrollments for select
to authenticated
using ((select private.is_admin()));
