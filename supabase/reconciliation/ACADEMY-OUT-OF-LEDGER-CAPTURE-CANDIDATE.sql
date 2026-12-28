-- CANDIDATE ONLY — NOT A VERSIONED MIGRATION.
-- Captured from the live Production catalog on 2026-12-27.
-- This file is a reconciliation artifact for review. Do not run it directly.
--
-- Purpose:
--   Restore five Academy objects currently present in Production but absent
--   from Production's supabase_migrations.schema_migrations ledger:
--     private.academy_payment_settings
--     private.get_bank_transfer_details(uuid)
--     public.get_bank_transfer_details(uuid)
--     private.admin_list_enrollments()
--     public.admin_list_enrollments()
--
-- Security/data handling:
--   - No INSERT, UPDATE, DELETE, COPY or seed data is included.
--   - The live table currently contains one bank-settings row; its values are
--     intentionally not exported.
--   - The private table has RLS enabled and no client-facing table privileges.
--   - No Auth users, student records, payment submissions or bank settings rows are copied.
--   - API RPCs revoke PUBLIC/anon execution and grant authenticated execution only.
--   - private.get_bank_transfer_details checks auth.uid(), payment ownership,
--     bank_transfer method and pending/under_review status before returning details.
--   - private.admin_list_enrollments is SECURITY DEFINER and checks auth.uid()
--     plus private.is_admin() before reading student/payment summary data.
--
-- The shared migration that creates schema private and grants authenticated
-- USAGE on it must precede this candidate.
-- Plain CREATE intentionally fails if the target object already exists, so
-- the replay cannot silently accept an unknown or drifted table definition.

CREATE TABLE private.academy_payment_settings (
  setting_key text NOT NULL,
  bank_name text NOT NULL,
  account_type text NOT NULL,
  account_holder text NOT NULL,
  account_number text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT academy_payment_settings_pkey PRIMARY KEY (setting_key),
  CONSTRAINT academy_payment_settings_setting_key_check
    CHECK (setting_key = 'bank_transfer')
);

ALTER TABLE private.academy_payment_settings ENABLE ROW LEVEL SECURITY;

REVOKE ALL PRIVILEGES ON TABLE private.academy_payment_settings
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.get_bank_transfer_details(p_payment_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'private', 'auth'
AS $function$
declare
  v_user uuid := auth.uid();
  v_payment public.payment_submissions%rowtype;
  v_settings private.academy_payment_settings%rowtype;
begin
  if v_user is null then raise exception 'Debes iniciar sesión'; end if;
  select * into v_payment from public.payment_submissions
   where id=p_payment_id and user_id=v_user
     and payment_method='bank_transfer'
     and status in ('pending','under_review')
   for share;
  if not found then raise exception 'No tienes acceso a los datos de esta solicitud'; end if;
  select * into v_settings from private.academy_payment_settings where setting_key='bank_transfer';
  if not found then raise exception 'Los datos bancarios aún no están configurados'; end if;
  return jsonb_build_object(
    'bank_name',v_settings.bank_name,'account_type',v_settings.account_type,
    'account_holder',v_settings.account_holder,'account_number',v_settings.account_number,
    'amount',v_payment.amount,'currency',v_payment.currency
  );
end;
$function$;

REVOKE ALL ON FUNCTION private.get_bank_transfer_details(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_bank_transfer_details(uuid)
  TO authenticated;



-- The app's admin enrollment screen calls public.admin_list_enrollments().
-- The private function is the authorization boundary; the public wrapper is
-- SECURITY INVOKER and delegates to it.
CREATE OR REPLACE FUNCTION private.admin_list_enrollments()
RETURNS TABLE(
  enrollment_id uuid,
  user_id uuid,
  student_email text,
  student_name text,
  course_id uuid,
  course_title text,
  enrollment_status text,
  purchase_type text,
  starts_at timestamp with time zone,
  expires_at timestamp with time zone,
  enrollment_created_at timestamp with time zone,
  payment_status text,
  payment_amount numeric,
  payment_method text,
  payment_id uuid
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not private.is_admin() then
    raise exception 'No autorizado para consultar las matrículas.' using errcode = '42501';
  end if;
  return query
  select e.id, e.user_id, u.email::text,
    coalesce(nullif(u.raw_user_meta_data ->> 'full_name',''), nullif(u.raw_user_meta_data ->> 'name',''))::text,
    e.course_id, c.title::text, e.status::text, e.purchase_type::text,
    e.starts_at, e.expires_at, e.created_at, p.status::text, p.amount, p.payment_method::text, p.id
  from public.enrollments e
  left join auth.users u on u.id=e.user_id
  left join public.courses c on c.id=e.course_id
  left join public.payment_submissions p on p.enrollment_id=e.id
  order by e.created_at desc;
end;
$function$;

REVOKE ALL ON FUNCTION private.admin_list_enrollments() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.admin_list_enrollments() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_enrollments()
RETURNS TABLE(
  enrollment_id uuid,
  user_id uuid,
  student_email text,
  student_name text,
  course_id uuid,
  course_title text,
  enrollment_status text,
  purchase_type text,
  starts_at timestamp with time zone,
  expires_at timestamp with time zone,
  enrollment_created_at timestamp with time zone,
  payment_status text,
  payment_amount numeric,
  payment_method text,
  payment_id uuid
)
LANGUAGE sql
SET search_path TO ''
AS $function$
  select * from private.admin_list_enrollments();
$function$;

REVOKE ALL ON FUNCTION public.admin_list_enrollments() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_enrollments() TO authenticated;

-- The frontend uses this public SECURITY INVOKER wrapper to call the private
-- bank-details function; it deliberately denies PUBLIC/anon execution.
CREATE OR REPLACE FUNCTION public.get_bank_transfer_details(p_payment_id uuid)
RETURNS jsonb
LANGUAGE sql
SET search_path TO ''
AS $function$
  select private.get_bank_transfer_details(p_payment_id);
$function$;

REVOKE ALL ON FUNCTION public.get_bank_transfer_details(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_bank_transfer_details(uuid) TO authenticated;

-- Provision the bank-transfer settings through a separate secure admin
-- operation. Never place real bank account data in this file or in Git.
