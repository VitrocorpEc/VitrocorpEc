
create table if not exists public.academy_certificates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  course_id uuid not null references public.courses(id) on delete restrict,
  certificate_code text not null unique default ('VC-' || upper(encode(gen_random_bytes(6),'hex'))),
  student_name text not null,
  course_title text not null,
  issued_at timestamptz not null default now(),
  issued_by uuid not null references auth.users(id) on delete restrict,
  status text not null default 'issued' check (status in ('issued','revoked')),
  created_at timestamptz not null default now(),
  unique(user_id, course_id)
);
alter table public.academy_certificates enable row level security;
grant select, insert, update on public.academy_certificates to authenticated;
drop policy if exists "Students view their own certificates" on public.academy_certificates;
create policy "Students view their own certificates" on public.academy_certificates for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Admins manage certificates" on public.academy_certificates;
create policy "Admins manage certificates" on public.academy_certificates for all to authenticated using ((select private.is_admin())) with check ((select private.is_admin()));
create or replace function public.verify_academy_certificate(p_code text)
returns table (certificate_code text, student_name text, course_title text, issued_at timestamptz, status text)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select c.certificate_code, c.student_name, c.course_title, c.issued_at, c.status
  from public.academy_certificates c
  where upper(c.certificate_code) = upper(trim(p_code))
  limit 1;
$$;
revoke all on function public.verify_academy_certificate(text) from public;
grant execute on function public.verify_academy_certificate(text) to anon, authenticated;
