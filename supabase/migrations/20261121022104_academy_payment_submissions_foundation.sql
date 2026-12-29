
create table if not exists public.payment_submissions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete restrict,
  enrollment_id uuid references public.enrollments(id) on delete set null,
  payment_method text not null check (payment_method in ('bank_transfer','online')),
  status text not null default 'pending' check (status in ('pending','under_review','approved','rejected','failed','refunded')),
  amount numeric(10,2) not null check (amount >= 0),
  currency text not null default 'USD',
  payment_reference text,
  proof_path text,
  provider text,
  provider_payment_id text,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  rejection_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint payment_submissions_proof_for_transfer check (
    payment_method <> 'bank_transfer' or status not in ('under_review','approved') or proof_path is not null
  )
);

create index if not exists payment_submissions_user_created_idx
  on public.payment_submissions(user_id, created_at desc);
create index if not exists payment_submissions_status_created_idx
  on public.payment_submissions(status, created_at desc);

alter table public.payment_submissions enable row level security;

drop policy if exists "Students can view own payment submissions" on public.payment_submissions;
create policy "Students can view own payment submissions"
  on public.payment_submissions for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Admins can view all payment submissions" on public.payment_submissions;
create policy "Admins can view all payment submissions"
  on public.payment_submissions for select to authenticated
  using (private.is_admin());

drop policy if exists "Students can submit bank transfer payments" on public.payment_submissions;
create policy "Students can submit bank transfer payments"
  on public.payment_submissions for insert to authenticated
  with check (
    auth.uid() = user_id
    and payment_method = 'bank_transfer'
    and status = 'pending'
    and reviewed_by is null
    and reviewed_at is null
    and provider is null
    and provider_payment_id is null
    and enrollment_id is null
    and exists (
      select 1 from public.courses c
      where c.id = course_id and c.status = 'published'
    )
  );

drop policy if exists "Admins can update payment submissions" on public.payment_submissions;
create policy "Admins can update payment submissions"
  on public.payment_submissions for update to authenticated
  using (private.is_admin())
  with check (private.is_admin());

revoke all on public.payment_submissions from anon, public;
grant select, insert on public.payment_submissions to authenticated;
grant update on public.payment_submissions to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('academy-payment-proofs','academy-payment-proofs',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do nothing;

drop policy if exists "Students upload own payment proofs" on storage.objects;
create policy "Students upload own payment proofs"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'academy-payment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "Students view own payment proofs" on storage.objects;
create policy "Students view own payment proofs"
on storage.objects for select to authenticated
using (
  bucket_id = 'academy-payment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "Admins view payment proofs" on storage.objects;
create policy "Admins view payment proofs"
on storage.objects for select to authenticated
using (
  bucket_id = 'academy-payment-proofs'
  and private.is_admin()
);

create or replace function public.admin_review_payment_submission(
  p_payment_id uuid,
  p_approve boolean,
  p_rejection_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth
as $$
declare
  v_payment public.payment_submissions%rowtype;
  v_course public.courses%rowtype;
  v_enrollment_id uuid;
  v_now timestamptz := now();
begin
  if not private.is_admin() then
    raise exception 'No autorizado para revisar pagos';
  end if;

  select * into v_payment
  from public.payment_submissions
  where id = p_payment_id
  for update;

  if not found then
    raise exception 'Solicitud de pago no encontrada';
  end if;
  if v_payment.status not in ('pending','under_review') then
    raise exception 'La solicitud ya fue procesada';
  end if;

  if not p_approve then
    update public.payment_submissions
    set status='rejected',
        rejection_reason=left(coalesce(p_rejection_reason,'Comprobante no válido'),500),
        reviewed_by=auth.uid(),
        reviewed_at=v_now,
        updated_at=v_now
    where id=p_payment_id;
    return jsonb_build_object('status','rejected','payment_id',p_payment_id);
  end if;

  if v_payment.payment_method <> 'bank_transfer' or v_payment.proof_path is null then
    raise exception 'No se puede aprobar sin comprobante de transferencia';
  end if;

  select * into v_course from public.courses where id=v_payment.course_id for share;
  if not found then raise exception 'Curso no encontrado'; end if;

  insert into public.enrollments (
    user_id, course_id, status, purchase_type, starts_at, expires_at, payment_reference
  ) values (
    v_payment.user_id, v_payment.course_id, 'active', 'initial',
    v_now, v_now + make_interval(days => v_course.access_duration_days),
    coalesce(v_payment.payment_reference, 'BANK-TRANSFER-' || p_payment_id::text)
  )
  returning id into v_enrollment_id;

  update public.payment_submissions
  set status='approved',
      enrollment_id=v_enrollment_id,
      reviewed_by=auth.uid(),
      reviewed_at=v_now,
      updated_at=v_now
  where id=p_payment_id;

  return jsonb_build_object('status','approved','payment_id',p_payment_id,'enrollment_id',v_enrollment_id);
end;
$$;

revoke all on function public.admin_review_payment_submission(uuid,boolean,text) from public, anon;
grant execute on function public.admin_review_payment_submission(uuid,boolean,text) to authenticated;
