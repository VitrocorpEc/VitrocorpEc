
create or replace function public.admin_issue_academy_certificate(p_user_id uuid,p_course_id uuid,p_student_name text)
returns table(id uuid,certificate_code text,issued_at timestamptz)
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  v_total integer;
  v_completed integer;
  v_course_title text;
  v_id uuid;
  v_code text;
  v_issued timestamptz;
begin
  if not private.is_admin() then raise exception 'No autorizado para emitir certificados.'; end if;
  if nullif(trim(p_student_name),'') is null then raise exception 'El nombre del estudiante es obligatorio.'; end if;
  if not exists (
    select 1 from public.enrollments e
    where e.user_id=p_user_id and e.course_id=p_course_id and e.status='active'
      and (e.starts_at is null or e.starts_at<=now()) and (e.expires_at is null or e.expires_at>now())
  ) then raise exception 'El estudiante no tiene una matrícula activa y vigente.'; end if;
  select c.title into v_course_title from public.courses c where c.id=p_course_id and c.status='published';
  if v_course_title is null then raise exception 'El curso debe estar publicado para emitir certificados.'; end if;
  select count(*) into v_total
  from public.course_lessons l join public.course_modules m on m.id=l.module_id
  where m.course_id=p_course_id and m.is_published=true and l.is_published=true;
  if v_total=0 then raise exception 'El curso no tiene sesiones publicadas.'; end if;
  select count(distinct lp.lesson_id) into v_completed
  from public.lesson_progress lp
  join public.course_lessons l on l.id=lp.lesson_id
  join public.course_modules m on m.id=l.module_id
  where lp.user_id=p_user_id and lp.completed_at is not null
    and m.course_id=p_course_id and m.is_published=true and l.is_published=true;
  if v_completed<v_total then raise exception 'No se puede emitir: el estudiante aún no ha completado todas las sesiones.'; end if;
  insert into public.academy_certificates(user_id,course_id,student_name,course_title,issued_by)
  values(p_user_id,p_course_id,trim(p_student_name),v_course_title,auth.uid())
  on conflict(user_id,course_id) do nothing
  returning academy_certificates.id,academy_certificates.certificate_code,academy_certificates.issued_at
  into v_id,v_code,v_issued;
  if v_id is null then
    select c.id,c.certificate_code,c.issued_at into v_id,v_code,v_issued
    from public.academy_certificates c where c.user_id=p_user_id and c.course_id=p_course_id;
  end if;
  return query select v_id,v_code,v_issued;
end;
$$;
revoke all on function public.admin_issue_academy_certificate(uuid,uuid,text) from public;
grant execute on function public.admin_issue_academy_certificate(uuid,uuid,text) to authenticated;
