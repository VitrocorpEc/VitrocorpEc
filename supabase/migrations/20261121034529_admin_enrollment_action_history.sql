
create or replace function private.admin_list_enrollment_actions()
returns table (
  action_id uuid,
  enrollment_id uuid,
  student_email text,
  course_title text,
  action text,
  reason text,
  days integer,
  previous_status text,
  new_status text,
  previous_starts_at timestamptz,
  new_starts_at timestamptz,
  previous_expires_at timestamptz,
  new_expires_at timestamptz,
  admin_user_id uuid,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not private.is_admin() then
    raise exception 'Acceso denegado: se requieren permisos administrativos.';
  end if;

  return query
  select
    a.id,
    a.enrollment_id,
    u.email::text,
    c.title::text,
    a.action::text,
    a.reason,
    a.days,
    a.previous_status::text,
    a.new_status::text,
    a.previous_starts_at,
    a.new_starts_at,
    a.previous_expires_at,
    a.new_expires_at,
    a.admin_user_id,
    a.created_at
  from private.enrollment_admin_actions a
  join public.enrollments e on e.id = a.enrollment_id
  left join auth.users u on u.id = e.user_id
  left join public.courses c on c.id = e.course_id
  order by a.created_at desc
  limit 200;
end;
$$;

revoke all on function private.admin_list_enrollment_actions() from public, anon, authenticated;
grant execute on function private.admin_list_enrollment_actions() to authenticated;

create or replace function public.admin_list_enrollment_actions()
returns table (
  action_id uuid,
  enrollment_id uuid,
  student_email text,
  course_title text,
  action text,
  reason text,
  days integer,
  previous_status text,
  new_status text,
  previous_starts_at timestamptz,
  new_starts_at timestamptz,
  previous_expires_at timestamptz,
  new_expires_at timestamptz,
  admin_user_id uuid,
  created_at timestamptz
)
language sql
security invoker
set search_path = ''
as $$
  select * from private.admin_list_enrollment_actions();
$$;

revoke all on function public.admin_list_enrollment_actions() from public, anon, authenticated;
grant execute on function public.admin_list_enrollment_actions() to authenticated;
