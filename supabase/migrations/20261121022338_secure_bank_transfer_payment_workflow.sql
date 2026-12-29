
create or replace function public.create_bank_transfer_payment(p_course_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth
as $$
declare
  v_user uuid := auth.uid();
  v_course public.courses%rowtype;
  v_payment_id uuid;
begin
  if v_user is null then raise exception 'Debes iniciar sesión'; end if;
  select * into v_course from public.courses
   where id = p_course_id and status = 'published' for share;
  if not found then raise exception 'El curso no está disponible para inscripción'; end if;
  if v_course.price <= 0 then raise exception 'Este curso no requiere pago'; end if;
  if exists (select 1 from public.enrollments e where e.user_id=v_user and e.course_id=p_course_id and e.status='active' and (e.expires_at is null or e.expires_at > now())) then
    raise exception 'Ya tienes una matrícula activa para este curso';
  end if;
  if exists (select 1 from public.payment_submissions p where p.user_id=v_user and p.course_id=p_course_id and p.status in ('pending','under_review')) then
    raise exception 'Ya tienes una solicitud de pago pendiente para este curso';
  end if;
  insert into public.payment_submissions(user_id,course_id,payment_method,status,amount,currency)
  values(v_user,p_course_id,'bank_transfer','pending',v_course.price,coalesce(v_course.currency,'USD'))
  returning id into v_payment_id;
  return jsonb_build_object('payment_id',v_payment_id,'amount',v_course.price,'currency',coalesce(v_course.currency,'USD'),'status','pending');
end;
$$;
revoke all on function public.create_bank_transfer_payment(uuid) from public, anon;
grant execute on function public.create_bank_transfer_payment(uuid) to authenticated;

create or replace function public.attach_bank_transfer_proof(
  p_payment_id uuid,
  p_proof_path text,
  p_payment_reference text default null
) returns jsonb
language plpgsql
security definer
set search_path = public, private, auth
as $$
declare
  v_user uuid := auth.uid();
  v_payment public.payment_submissions%rowtype;
begin
  if v_user is null then raise exception 'Debes iniciar sesión'; end if;
  if p_proof_path is null or length(p_proof_path) > 500 or p_proof_path not like v_user::text || '/%' then
    raise exception 'Ruta de comprobante no válida';
  end if;
  select * into v_payment from public.payment_submissions
   where id=p_payment_id and user_id=v_user for update;
  if not found then raise exception 'Solicitud de pago no encontrada'; end if;
  if v_payment.payment_method <> 'bank_transfer' or v_payment.status <> 'pending' then
    raise exception 'Esta solicitud ya no admite comprobantes';
  end if;
  update public.payment_submissions
     set proof_path=p_proof_path,
         payment_reference=nullif(left(trim(coalesce(p_payment_reference,'')),120),''),
         status='under_review',
         updated_at=now()
   where id=p_payment_id;
  return jsonb_build_object('payment_id',p_payment_id,'status','under_review');
end;
$$;
revoke all on function public.attach_bank_transfer_proof(uuid,text,text) from public, anon;
grant execute on function public.attach_bank_transfer_proof(uuid,text,text) to authenticated;

create or replace function public.admin_review_payment_submission(
  p_payment_id uuid,
  p_approve boolean,
  p_rejection_reason text default null
) returns jsonb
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
  if auth.uid() is null or not private.is_admin() then
    raise exception 'No autorizado para revisar pagos';
  end if;
  select * into v_payment from public.payment_submissions where id=p_payment_id for update;
  if not found then raise exception 'Solicitud de pago no encontrada'; end if;
  if v_payment.status not in ('pending','under_review') then raise exception 'La solicitud ya fue procesada'; end if;
  if not p_approve then
    update public.payment_submissions set status='rejected',
      rejection_reason=left(coalesce(p_rejection_reason,'Comprobante no válido'),500),
      reviewed_by=auth.uid(),reviewed_at=v_now,updated_at=v_now where id=p_payment_id;
    return jsonb_build_object('status','rejected','payment_id',p_payment_id);
  end if;
  if v_payment.payment_method <> 'bank_transfer' or v_payment.proof_path is null or v_payment.status <> 'under_review' then
    raise exception 'No se puede aprobar sin un comprobante enviado';
  end if;
  select * into v_course from public.courses where id=v_payment.course_id for share;
  if not found or v_course.status <> 'published' then raise exception 'El curso ya no está disponible'; end if;
  if v_payment.amount <> v_course.price or v_payment.currency <> coalesce(v_course.currency,'USD') then
    raise exception 'El importe de la solicitud no coincide con el precio actual del curso';
  end if;
  if exists (select 1 from public.enrollments e where e.user_id=v_payment.user_id and e.course_id=v_payment.course_id and e.status='active' and (e.expires_at is null or e.expires_at>v_now)) then
    raise exception 'El estudiante ya tiene una matrícula activa para este curso';
  end if;
  insert into public.enrollments(user_id,course_id,status,purchase_type,starts_at,expires_at,payment_reference)
  values(v_payment.user_id,v_payment.course_id,'active','initial',v_now,
    v_now+make_interval(days=>v_course.access_duration_days),
    coalesce(v_payment.payment_reference,'BANK-TRANSFER-'||p_payment_id::text))
  returning id into v_enrollment_id;
  update public.payment_submissions set status='approved',enrollment_id=v_enrollment_id,
    reviewed_by=auth.uid(),reviewed_at=v_now,updated_at=v_now where id=p_payment_id;
  return jsonb_build_object('status','approved','payment_id',p_payment_id,'enrollment_id',v_enrollment_id);
end;
$$;
revoke all on function public.admin_review_payment_submission(uuid,boolean,text) from public, anon;
grant execute on function public.admin_review_payment_submission(uuid,boolean,text) to authenticated;
