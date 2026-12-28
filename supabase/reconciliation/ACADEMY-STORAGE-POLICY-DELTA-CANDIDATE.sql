-- CANDIDATE ONLY — NOT A MIGRATION. DO NOT EXECUTE DIRECTLY.
-- Captured from Production's live pg_policies on 2026-12-27.
--
-- Historical migration 20261121022104 creates this policy, but its original
-- WITH CHECK only verified bucket_id and the first folder segment (auth.uid()).
-- Production's live policy additionally ties the second path segment to an
-- owned payment_submissions row, with bank_transfer method and pending status.
--
-- Apply only in a disposable, isolated Restore-Test replay AFTER the historical
-- migration has created the original policy. Do not apply to Production or Pilot.
-- Keep this under supabase/reconciliation/ until locally replayed and reviewed.
-- No payment data, file objects, or bank settings are included.

DROP POLICY IF EXISTS "Students upload own payment proofs" ON storage.objects;

CREATE POLICY "Students upload own payment proofs"
 ON storage.objects AS PERMISSIVE
 FOR INSERT
 TO authenticated
 WITH CHECK (((bucket_id = 'academy-payment-proofs'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM payment_submissions p
  WHERE (((p.id)::text = (storage.foldername(objects.name))[2]) AND (p.user_id = ( SELECT auth.uid() AS uid)) AND (p.payment_method = 'bank_transfer'::text) AND (p.status = 'pending'::text)))));
