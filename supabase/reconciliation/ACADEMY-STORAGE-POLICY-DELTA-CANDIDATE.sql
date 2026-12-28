-- CANDIDATE ONLY — NOT A MIGRATION. DO NOT EXECUTE DIRECTLY.
-- Captured from Production's live pg_policies on 2026-12-27.
--
-- Historical migration 20261121022104 creates this policy, but its original
-- WITH CHECK ((bucket_id = 'academy-payment-proofs'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM payment_submissions p
  WHERE (((p.id)::text = (storage.foldername(objects.name))[2]) AND (p.user_id = ( SELECT auth.uid() AS uid)) AND (p.payment_method = 'bank_transfer'::text) AND (p.status = 'pending'::text)))));
