create table if not exists public.student_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  country text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.student_profiles enable row level security;

create policy "Students can view their own profile"
on public.student_profiles
for select
to authenticated
using ((select auth.uid()) = user_id);

create policy "Students can create their own profile"
on public.student_profiles
for insert
to authenticated
with check ((select auth.uid()) = user_id);

create policy "Students can update their own profile"
on public.student_profiles
for update
to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

revoke all privileges on table public.student_profiles from anon, authenticated;
grant select, insert, update on table public.student_profiles to authenticated;
grant select, insert, update, delete on table public.student_profiles to service_role;

create table if not exists public.enrollments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete restrict,
  status text not null default 'pending' check (status in ('pending','active','expired','revoked')),
  purchase_type text not null default 'initial' check (purchase_type in ('initial','renewal','repurchase')),
  starts_at timestamptz,
  expires_at timestamptz,
  payment_reference text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint enrollment_dates_valid check (expires_at is null or starts_at is null or expires_at > starts_at)
);

create index if not exists enrollments_user_id_idx on public.enrollments(user_id);
create index if not exists enrollments_course_id_idx on public.enrollments(course_id);
create index if not exists enrollments_status_expires_at_idx on public.enrollments(status, expires_at);

alter table public.enrollments enable row level security;

create policy "Students can view their own enrollments"
on public.enrollments
for select
to authenticated
using ((select auth.uid()) = user_id);

revoke all privileges on table public.enrollments from anon, authenticated;
grant select on table public.enrollments to authenticated;
grant select, insert, update, delete on table public.enrollments to service_role;