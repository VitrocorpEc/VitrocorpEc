-- CANDIDATE ONLY — NOT A VERSIONED MIGRATION.
-- Captured from the live Production catalog on 2026-12-27.
-- This file is a reconciliation artifact for review. Do not run it directly.
--
-- Purpose:
--   Restore two Academy objects currently present in Production but absent
--   from Production's supabase_migrations.schema_migrations ledger:
--     private.academy_payment_settings
--     private.get_bank_transfer_details(uuid)
--
-- Security/data handling:
--   - No INSERT, UPDATE, DELETE, COPY or seed data is included.
--   - The live table currently contains one bank-settings row; its values are
--     intentionally not exported.
--   - The private table has RLS enabled and no client-facing table privileges.
--   - Only authenticated users may execute the SECURITY DEFINER RPC.
--   - The RPC checks auth.uid(), ownership of the payment request, payment
--     method and pending/under_review state before returning bank details.
--
-- The shared migration that creates schema private and grants authenticated
-- USAGE on it must precede this candidate.

CREATE TABLE IF NOT EXISTS private.academy_payment_settings (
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

-- Provision the bank-transfer settings through a separate secure admin
-- operation. Never place real bank account data in this file or in Git.
