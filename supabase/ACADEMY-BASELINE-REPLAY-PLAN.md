# Academy Production-compatible baseline — replay plan (NOT EXECUTABLE YET)

Date: 2026-12-27

## Purpose and boundary

This document defines the intended order for a future clean, isolated Academy baseline replay of the Production schema. It is a review plan, not authorization to run commands or apply SQL. No local replay has been performed.

**Do not use or reset the existing `supabase_db_VitroCorp-Restore-Test` instance as the clean baseline target.** It retains prior QA evidence, including a reviewed assessment attempt and preserved progress/content fixtures. Do not reset, overwrite, or clean it. The baseline replay must use a separate disposable empty database/instance or a copy explicitly proven empty, leaving the current Restore-Test untouched.

Production is the compatibility reference. Do not include the Lab platform, ebooks, temporary QA access, or global schema hardening in this Academy-only baseline.

## Active migration order

The following 17 SQL files are currently in supabase/migrations/ and are sorted by timestamp. They represent 14 Academy historical migrations, two shared security dependencies, and the shared course-visibility hardening migration applied to both Production and Pilot.

1. 20261120201344_create_academy_courses.sql
2. 20261120201352_restrict_course_catalog_permissions.sql
3. 20261120201503_create_student_profiles_and_enrollments.sql
4. 20261120223304_secure_single_admin_access.sql
5. 20261120223316_add_authenticated_admin_status_check.sql
6. 20261120223354_grant_course_write_operations_to_authenticated.sql

**Unledgered content-table prerequisite — insert here, before step 7:** run the schema-only candidate `supabase/reconciliation/ACADEMY-CORE-CONTENT-TABLES-CANDIDATE.sql` in the disposable Restore-Test replay. Production contains `public.course_modules` and `public.course_lessons`, but an exact search across all 66 Production ledger rows found zero `CREATE TABLE` statements for either table. The candidate captures their columns, constraints, indexes, RLS, policies and authenticated CRUD grants; it contains no rows.

7. 20261121015136_create_lesson_progress_with_student_rls.sql
8. 20261121022104_academy_payment_submissions_foundation.sql
9. 20261121022338_secure_bank_transfer_payment_workflow.sql
10. 20261121033032_admin_enrollment_controls_and_audit.sql
11. 20261121034529_admin_enrollment_action_history.sql
12. 20261121043457_academy_assignments_and_assessments.sql
13. 20261121043823_secure_assignment_submission_paths.sql
14. 20261121063345_academy_certificates_and_public_verification.sql
15. 20261121063409_admin_issue_course_completion_certificates.sql
16. 20261123212908_create_private_academy_course_materials_bucket.sql
17. 20261227230721_harden_course_select_policy_require_published_active_enrollment.sql

The migration 20261120223304_secure_single_admin_access.sql was sanitized to omit a fixed Auth UUID insertion. The first local replay must not create an administrator account or seed an identity. Provision the real admin identity separately through a protected, approved process.

## Remaining out-of-ledger Production compatibility candidates

After all 17 historical migrations, review/apply the following schema-only candidates in this order in disposable Restore-Test:

1. ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql
   - Creates private.academy_payment_settings, private.get_bank_transfer_details(uuid), public.get_bank_transfer_details(uuid), private.admin_list_enrollments() and public.admin_list_enrollments(), all absent from Production's migration ledger.
   - The enrollment-list SECURITY DEFINER checks auth.uid() and private.is_admin(); public wrappers are SECURITY INVOKER and grant EXECUTE only to authenticated.
   - Contains no bank-settings row, student rows, payment submissions or bank account data.
2. ACADEMY-CERTIFICATE-PRODUCTION-OVERRIDES-CANDIDATE.sql
   - Sets certificate_code default to 16 random bytes.
   - Restores Production's masked public certificate verification function.
   - Restores Production's certificate issuance rule (65% for published assignments/assessments, alongside published lesson completion).
3. ACADEMY-STORAGE-POLICY-DELTA-CANDIDATE.sql
   - Replaces only Students upload own payment proofs with Production's additional request ownership/path/method/pending checks.
   - The original policy is already created by migration 20261121022104.

The content-table candidate is applied earlier, between migration steps 6 and 7. These four candidate SQL files are under supabase/reconciliation/, not timestamped migrations, and none has been replay-tested.

## Reference-only files — do not execute/load

- ACADEMY-STORAGE-PRODUCTION-CANDIDATE.sql is a catalog snapshot of all eight Storage policies. All eight already originate in historical migrations. It is not a replay file.
- ACADEMY-STORAGE-PRODUCTION-BUCKETS.config.toml is a reference snapshot of the three private bucket settings. The three buckets are already inserted by historical migrations. Do not load this fragment into supabase/config.toml alongside the historical migration sequence; the course-materials migration inserts without ON CONFLICT.
- reconciliation/pilot-only/20261223181241_lesson_progress_publication_gate.sql is applied in Pilot only. It is intentionally outside supabase/migrations/ and must stay excluded from a Production-compatible replay.

## Exclusions

- 41 Lab/other migrations, the ebooks catalog, six temporary QA migrations, and global revoke_client_truncate_on_public_tables.
- Pilot-only certificate revocation columns/RPC, academy-course-covers bucket, broader course-materials Storage policy, 70% latest-assignment certificate variant, and progress gate.
- All Auth users, administrator records, courses/content, enrollments, payment settings rows, payment submissions, certificate rows, Storage objects, and user-uploaded files. This is schema reconstruction only; do not copy business data.

## Acceptance conditions before calling the baseline executable

- Replay all 17 active migrations into a newly created disposable empty database/instance without errors; preserve the existing Restore-Test and its QA evidence.
- Apply the core content-table candidate between migration steps 6 and 7, then the three compatibility override candidates after step 17.
- Compare tables, columns, indexes, constraints, effective table ACLs, functions, function ACLs, RLS flags/policies, triggers and Storage bucket settings with a fresh Production read-only inventory.
- Pass the explicit ACL validator: authenticated retains CRUD needed by admin RLS policies but has no TRUNCATE; anon has no data DML/TRUNCATE on content tables; the private bank-settings table has no direct anon/authenticated/service_role privileges.
- Verify that no Pilot-only gate, extension or Storage setting entered the resulting schema.
- Verify that the sanitized administrator migration has no fixed user UUID and that no user/payment/certificate/storage data was imported.
- Preserve evidence and hashes for the final replay result.

Until all acceptance conditions pass, status remains NOT READY. Do not run supabase db push, migration repair, hosted mutations, merge, deploy or publish as a consequence of this plan.
