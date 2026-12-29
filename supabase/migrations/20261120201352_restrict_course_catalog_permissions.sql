revoke all privileges on table public.courses from anon, authenticated;
grant select on table public.courses to anon, authenticated;
grant select, insert, update, delete on table public.courses to service_role;