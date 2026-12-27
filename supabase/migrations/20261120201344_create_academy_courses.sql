create table if not exists public.courses (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  title text not null,
  short_description text,
  description text,
  price numeric(10,2) not null default 0 check (price >= 0),
  currency text not null default 'USD' check (currency ~ '^[A-Z]{3}$'),
  access_duration_days integer not null default 90 check (access_duration_days > 0),
  allow_renewal boolean not null default false,
  allow_repurchase boolean not null default true,
  cover_image_url text,
  status text not null default 'draft' check (status in ('draft','published','archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.courses enable row level security;

create policy "Anyone can view published courses"
on public.courses
for select
to anon, authenticated
using (status = 'published');

grant select on table public.courses to anon, authenticated;
grant select, insert, update, delete on table public.courses to service_role;