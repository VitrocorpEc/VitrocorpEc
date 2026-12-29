
create table if not exists private.enrollment_admin_actions (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments(id) on delete restrict,
  admin_user_id uuid not null,
  action text not null check (action in ('activate','revoke','extend')),
  reason text not null,
  days integer,
  previous_status text,
  new_status text,
  previous_starts_at timestamptz,
  new_starts_at timestamptz,
  previous_expires_at timestamptz,
  new_expires_at timestamptz,
  created_at timestamptz not null default now()
);
alter table private.enrollment_admin_actions enable row level security;
revoke all on private.enrollment_admin_actions from public, anon, authenticated;

alter table public.enrollments drop constraint if exists enrollments_purchase_type_check;
alter table public.enrollments add constraint enrollments_purchase_type_check
  check (purchase_type = any (array['initial','renewal','repurchase','complimentary']));

create or replace function private.admin_manage_enrollment(
  p_enrollment_id uuid,
  p_action text,
  p_days integer default null,
  p_reason text default null
)
returns table(enrollment_id uuid, enrollment_status text, purchase_type text, starts_at timestamptz, expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.enrollments%rowtype;
  v_old_status text;
  v_old_start timestamptz;
  v_old_expiry timestamptz;
  v_has_approved_payment boolean;
begin
  if auth.uid() is null or not private.is_admin() then
    raise exception 'No autorizado para gestionar matrículas.';
  end if;
  if p_action not in ('activate','revoke','extend') then
    raise exception 'Acción no válida.';
  end if;
  if p_reason is null or length(btrim(p_reason)) < 5 or length(btrim(p_reason)) > 500 then
    raise exception 'Indica un motivo de entre 5 y 500 caracteres.';
  end if;
  if p_action in ('activate','extend') and (p_days is null or p_days < 1 or p_days > 3650) then
    raise exception 'Los días deben estar entre 1 y 3650.';
  end if;
  if p_action = 'revoke' and p_days is not null then
    raise exception 'La revocación no admite días.';
  end if;

  select * into v_row
  from public.enrollments e
  where e.id = p_enrollment_id
  for update;

  if not found then
    raise exception 'No se encontró la matrícula.';
  end if;

  v_old_status := v_row.status;
  v_old_start := v_row.starts_at;
  v_old_expiry := v_row.expires_at;

  select exists (
    select 1 from public.payment_submissions ps
    where ps.enrollment_id = v_row.id and ps.status = 'approved'
  ) into v_has_approved_payment;

  if p_action = 'activate' then
    update public.enrollments e
    set status = 'active',
        starts_at = now(),
        expires_at = now() + make_interval(days => p_days),
        purchase_type = case when v_has_approved_payment then e.purchase_type else 'complimentary' end,
        updated_at = now()
    where e.id = p_enrollment_id
    returning * into v_row;
  elsif p_action = 'revoke' then
    update public.enrollments e
    set status = 'revoked', updated_at = now()
    where e.id = p_enrollment_id
    returning * into v_row;
  else
    if v_row.status not in ('active','expired') then
      raise exception 'Solo se puede ampliar una matrícula activa o vencida.';
    end if;
    update public.enrollments e
    set status = 'active',
        starts_at = coalesce(e.starts_at, now()),
        expires_at = greatest(coalesce(e.expires_at, now()), now()) + make_interval(days => p_days),
        updated_at = now()
    where e.id = p_enrollment_id
    returning * into v_row;
  end if;

  insert into private.enrollment_admin_actions (
    enrollment_id, admin_user_id, action, reason, days,
    previous_status, new_status, previous_starts_at, new_starts_at,
    previous_expires_at, new_expires_at
  ) values (
    v_row.id, auth.uid(), p_action, btrim(p_reason), p_days,
    v_old_status, v_row.status, v_old_start, v_row.starts_at,
    v_old_expiry, v_row.expires_at
  );

  return query select v_row.id, v_row.status, v_row.purchase_type, v_row.starts_at, v_row.expires_at;
end;
$$;

revoke all on function private.admin_manage_enrollment(uuid,text,integer,text) from public, anon;
grant execute on function private.admin_manage_enrollment(uuid,text,integer,text) to authenticated;

create or replace function public.admin_manage_enrollment(
  p_enrollment_id uuid,
  p_action text,
  p_days integer default null,
  p_reason text default null
)
returns table(enrollment_id uuid, enrollment_status text, purchase_type text, starts_at timestamptz, expires_at timestamptz)
language sql
security invoker
set search_path = ''
as $$
  select * from private.admin_manage_enrollment(p_enrollment_id,p_action,p_days,p_reason);
$$;
revoke all on function public.admin_manage_enrollment(uuid,text,integer,text) from public, anon;
grant execute on function public.admin_manage_enrollment(uuid,text,integer,text) to authenticated;
