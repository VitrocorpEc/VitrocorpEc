# Academy Production-compatible baseline — replay plan (CI VALIDATED; NOT APPLIED)

Date: 2026-12-27  
Status: **VALIDATED IN ISOLATED CI — NOT APPLIED TO PRODUCTION OR PILOT**

## Purpose and boundary

This document records the Production-compatible Academy schema reconstruction and its successful replay in a disposable Supabase stack created by GitHub Actions. The replay is evidence that the ordered SQL sequence is executable from an empty database and passes the current 22 acceptance controls. It is not authorization to apply migrations to either hosted Supabase project.

**Do not use or reset the existing `supabase_db_VitroCorp-Restore-Test` instance.** It retains prior QA evidence, including a reviewed assessment attempt and preserved progress/content fixtures. It was not the replay target and remains protected.

Production is the compatibility reference. Do not include the Lab platform, ebooks, temporary QA access, global schema hardening, or Pilot-only features in this Academy-only baseline.

## Successful isolated replay evidence

- GitHub Actions workflow: [Academy baseline isolated replay](https://github.com/VitrocorpEc/VitrocorpEc/actions/runs/52209748345)
- Run: **#5**, conclusion: **success**
- Commit: `1c8ff289b187a04c0d14d1f7846e0d5ea01c7938`
- Runner job: `Replay in disposable Supabase stack`; all steps succeeded, including stack cleanup.
- Migration ledger: **21/21** records applied (17 active SQL migrations plus four schema-only candidates).
- Read-only post-replay validator: **22 PASS / 0 FAIL / 22 total**.
- Final ACL control: `22_reconstructed_table_acl_matches_production_safety` — PASS.
- No Academy business or QA data was imported: courses/content, users, enrollments, progress, payment settings/submissions, assessment/assignment records, certificates, admin rows and Storage objects were absent.
- The workflow uses a disposable local Supabase stack on the GitHub runner; it has no hosted project URL, linked project or Supabase credentials. The stack was stopped and removed.
- Production, Pilot, Restore-Test and PR #11 were not changed by this replay.

The successful replay establishes an executable, Production-compatible schema baseline for review. It does **not** mean the baseline has been applied to Production or Pilot, nor that course content or commercial launch readiness has been approved.

## Active migration order

The replay used the 17 SQL files in `supabase/migrations/`, sorted by timestamp:

1. 20261120201344_create_academy_courses.sql
2. 20261120201352_restrict_course_catalog_permissions.sql
3. 20261120201503_create_student_profiles_and_enrollments.sql
4. 20261120223304_secure_single_admin_access.sql
5. 20261120223316_add_authenticated_admin_status_check.sql
6. 20261120223354_grant_course_write_operations_to_authenticated.sql

**Unledgered content-table prerequisite — inserted here, before step 7:** `supabase/reconciliation/ACADEMY-CORE-CONTENT-TABLES-CANDIDATE.sql`. Production contains `public.course_modules` and `public.course_lessons`, but an exact search across all 66 Production ledger rows found zero `CREATE TABLE` statements for either table. The candidate reconstructs columns, constraints, indexes, RLS, policies and Production-compatible ACLs; it contains no rows.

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

The migration `20261120223304_secure_single_admin_access.sql` was sanitized to omit a fixed Auth UUID insertion. The replay did not create an administrator account or seed an identity. Provision any real admin identity separately through a protected, approved process.

## Compatibility candidates replayed after migration 17

These three schema-only candidates were applied in order after the 17 active migrations:

1. `ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql`
   - Reconstructs `private.academy_payment_settings`, `private.get_bank_transfer_details(uuid)`, `public.get_bank_transfer_details(uuid)`, `private.admin_list_enrollments()` and `public.admin_list_enrollments()`.
   - Contains no bank-settings row, student rows, payment submissions or bank account data.
2. `ACADEMY-CERTIFICATE-PRODUCTION-OVERRIDES-CANDIDATE.sql`
   - Sets certificate_code default to 16 random bytes.
   - Preserves masked public certificate verification.
   - Reproduces Production's 65% certificate issuance rule for published assignments/assessments, alongside published lesson completion.
3. `ACADEMY-STORAGE-POLICY-DELTA-CANDIDATE.sql`
   - Replaces only Students upload own payment proofs with Production's request ownership/path/method/pending checks.
   - The original policy is created by migration `20261121022104`.

Together with the core content-table prerequisite, the run applied 21 migrations in the empty ephemeral stack.

## Reference-only files — do not execute/load

- `ACADEMY-STORAGE-PRODUCTION-CANDIDATE.sql` is a catalog snapshot of all eight Storage policies. All eight originate in historical migrations; this snapshot is not a replay file.
- `ACADEMY-STORAGE-PRODUCTION-BUCKETS.config.toml` is a reference snapshot of the three private bucket settings. The historical migrations already insert these buckets. Do not load this fragment alongside the migration sequence; the course-materials insert has no ON CONFLICT.
- `reconciliation/pilot-only/20261223181241_lesson_progress_publication_gate.sql` is applied in Pilot only. It is intentionally outside `supabase/migrations/` and was absent from the Production-compatible replay.

## Acceptance results

All 22 controls in `supabase/reconciliation/ACADEMY-BASELINE-POST-REPLAY-CHECKS.sql` passed in the isolated replay. In particular, the validator confirmed:

- Required Academy tables and Production columns; Pilot-only columns absent.
- RLS and expected module, lesson and lesson_progress policies.
- Bank-transfer, admin-status and admin-enrollment RPC availability and execution permissions.
- Production certificate code default, masked public verification and 65% issuance threshold.
- Three private Production Storage bucket configurations, eight Academy Storage policies and the payment-proof policy delta.
- Pilot-only objects and lesson_progress publication gate absent.
- Reconstructed content-table ACLs: authenticated CRUD without TRUNCATE, anon without content DML, and private payment settings without client/service privileges.
- No business or QA records or Storage objects imported.

## Remaining decisions and deployment gates

The replay is complete, but hosted rollout and product decisions remain separate work:

1. Explicitly decide whether the Pilot-only `lesson_progress` publication gate should be promoted to Production; it remains excluded from this baseline.
2. Confirm whether Production's 65% certificate threshold and any-reviewed-qualifying-attempt rule remain the intended canonical product policy.
3. Decide separately whether Pilot's per-user/course advisory lock in `admin_review_payment_submission` should become a shared hardening change.
4. Decide whether Pilot-only virtual lab resources, module covers, Markdown lesson storage and certificate revocation belong in launch scope.
5. Before any hosted rollout, review the migration history and deployment sequence, obtain explicit authorization for the target project, and plan a controlled apply/verification. Do not infer permission from this CI pass.

**Do not run `supabase db push`, migration repair, hosted mutations, merge, deploy or publish as a consequence of this validation.** Production and Pilot remain separate; the existing Restore-Test remains protected; PR #11 remains independent.
