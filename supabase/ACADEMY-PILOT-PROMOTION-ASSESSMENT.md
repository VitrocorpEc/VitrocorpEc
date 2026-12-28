# Pilot promotion assessment — read-only review

Captured: 2026-12-28  
Status: **REVIEW COMPLETE — NO HOSTED CHANGES — NOT READY FOR FUNCTIONAL PILOT TESTING**

## Executive result

The Pilot database is healthy and already contains the Academy core schema, but its migration history and several security/Storage settings differ from Production. The clean Production-compatible 21-migration replay is **not** a script to run against this existing Pilot project: its target objects already exist and Pilot intentionally carries additional features.

A second and more immediate test blocker was found in the web app: `academy.html` hardcodes the Production Supabase URL. Vercel's linked `vitrocorp-academy` project has no configured environment variables. Its current Preview deployment therefore still points to Production, not Pilot. Do not perform student/admin test actions in that Preview under the assumption that it is isolated.

This review used catalog SELECTs, project metadata and repository inspection only. No SQL migrations, DDL/DML, Storage writes, Vercel configuration writes, course publication or user/payment operations were performed.

## Project health and migration history

| Item | Production | Pilot |
|---|---|---|
| Supabase ref | `saxwbaiebvqfltumuqqo` | `pbhqkrwqujkpbawclhfs` |
| Status | ACTIVE_HEALTHY | ACTIVE_HEALTHY |
| PostgreSQL | 17.12.0.000 | 17.12.0.002 |
| Migration ledger entries | 66 | 4 |

Pilot ledger entries:
- `20261221205000 academy_core_schema`
- `20261221205100 academy_storage_setup`
- `20261223181241 lesson_progress_publication_gate`
- `20261227230721 harden_course_select_policy_require_published_active_enrollment`

Production's migration history is materially different. Pilot was initialized through its own compact core/storage migrations; it is not a fresh target with the Production history.

**Do not run the 17 active historical migrations plus four baseline candidates wholesale against Pilot.** That sequence was replayed against an empty ephemeral database only. It is expected to collide with objects already present in Pilot and does not preserve Pilot-specific schema extensions by itself. Do not use `db push`, `migration repair`, or manually insert migration ledger records to force a match.

## Catalog differences found

### Pilot-only schema extensions — preserve until separately decided

- `public.academy_virtual_lab_resources` table.
- `public.course_modules.cover_image_url`.
- `public.course_lessons.markdown_storage_path`.
- `public.academy_certificates.revoked_at`, `revoked_by`, and `revocation_reason`.
- `public.admin_revoke_academy_certificate(uuid,text)`.
- `public.admin_list_payment_submissions()`.
- Public Storage bucket `academy-course-covers` and its `Academy admins manage course covers` policy.

These are Pilot capabilities, not accidental deletions to make as part of a Production compatibility migration. Current production frontend dependency inventory previously recorded no references to the virtual-resource catalogue or course-cover fields; re-check frontend integration before treating them as active launch requirements.

### Security and RPC differences

| Control | Production | Pilot | Safe disposition |
|---|---|---|---|
| `public.is_current_user_admin()` EXECUTE for anon | denied | granted | Review call sites; then restrict anon to match Production if no public unauthenticated use is required. |
| Service-role data privileges on `course_modules`, `course_lessons`, `lesson_progress`, `academy_certificates` | no DML | DML granted | Audit server-side callers before revoking. Do not equate service_role with anon; it is a privileged backend role. |
| Authenticated content-table privileges | CRUD, no TRUNCATE | CRUD, no TRUNCATE | Aligned for these checked controls. |
| `private.academy_payment_settings` client/service DML | none | none | Aligned for checked controls. |
| `public.admin_review_payment_submission` | no advisory transaction lock | advisory transaction lock present | Pilot has extra concurrency hardening; retain in Pilot unless a separate compatibility decision says otherwise. |
| `lesson_progress` identity trigger | absent | `academy_lesson_progress_identity_guard` enabled | Pilot prevents changes to id/user_id/lesson_id/created_at. Keep during Pilot validation; promotion to Production is a separate decision. |

The Pilot-only `is_current_user_admin` grant is not proof of a data disclosure by itself; the function is SECURITY INVOKER. The decision is about least-privilege parity and the real frontend call path, which must be checked before changing its EXECUTE ACL.

### Storage differences

| Bucket | Production | Pilot |
|---|---|---|
| `academy-payment-proofs` | private, 5 MiB, PDF/JPEG/PNG/WEBP | same |
| `academy-assignment-submissions` | private, 10 MiB, PDF/JPEG/PNG/WEBP | same |
| `academy-course-materials` | private, 50 MiB, PDF/Markdown/plain text | private, 10 MiB, no MIME allowlist |
| `academy-course-covers` | absent | public, 5 MiB, JPEG/PNG/WEBP |

Pilot also has an additional Storage policy for admins managing course covers. Do not delete the public covers bucket or its policy merely to match Production. Decide whether the course-cover feature remains in Pilot scope. Before changing course-materials settings, inspect metadata for existing objects and verify the MIME types used by current content; then prepare an isolated bucket-config delta.

## Web Preview is not connected to Pilot

Repository inspection of `academy.html` at blob `2d3edaf9a457a36de79d413424435101adafe161` found:

- Line 498 hardcodes `https://saxwbaiebvqfltumuqqo.supabase.co` — the Production project.
- Line 499 embeds the Production publishable key directly in the page.
- Vercel project `vitrocorp-academy` has no environment variables configured (read-only metadata listing returned an empty set).
- The Vercel project is linked to `VitrocorpEc/VitrocorpEc`; the latest Preview is built from `academy/migration-reconciliation-20261227`.
- Preview deployments are SSO-protected, but SSO protection does not change their Supabase target.
- The most recent Production deployment is tied to branch `academy/auth-registration`, commit `a9731e3d321df0b575f0915afc339e51d155d0ed`.

**Result:** Preview is not a Pilot test environment just because it is a Preview deployment. It currently uses the Production database URL. Do not log in as a student/admin, submit payments, upload files, publish lessons or create QA records from this Preview.

Before functional Pilot testing, create an explicit, isolated Pilot frontend configuration:
1. Remove the hardcoded project URL/key dependency from the test build, or provide validated build-time configuration for a dedicated Pilot Preview.
2. Fail closed if the Preview configuration is missing or resolves to Production when Pilot mode is expected. No fallback from Pilot to Production.
3. Confirm the generated Preview's backend project ref is exactly `pbhqkrwqujkpbawclhfs` before any login or write-capable app action.
4. Keep that Preview SSO-protected and use only designated Pilot QA accounts/data.
5. Test student/admin read and write flows only after the backend target is independently verified.

No Vercel environment variable or deployment setting was changed in this review.

## Recommended controlled Pilot path

1. **Freeze existing Pilot features and data.** Do not reset Pilot, do not reset Restore-Test, and do not create a paid Supabase branch. Pilot is already ACTIVE_HEALTHY and is the designated integration target.
2. **Create a Pilot-only frontend Preview configuration** as described above. This is the first functional-testing blocker.
3. **Approve scope for Pilot extensions:** virtual-lab resource catalogue, cover images, Markdown lesson storage, certificate revocation, payment-submission admin list, progress identity trigger and payment-review advisory lock. Preserve them while deciding; do not drop them as part of baseline parity.
4. **Prepare a narrow, reviewed delta migration only after dependency checks.** Candidate topics are the `is_current_user_admin` anon EXECUTE grant and service_role table privileges. Check frontend/backend call sites before changing either. Reconcile course-materials bucket size/MIME settings separately after inspecting object metadata.
5. **Validate Pilot with designated QA sessions** after the isolated Preview is ready. Cover login, admin authorization, course/module/lesson editing, active-enrollment student read, progress updates, assignments, assessment submission/review, payment request/proof workflow and certificate issue/verification. Do not publish the real Bioemprendimiento course or use live payment/bank data for this QA pass.
6. **Only then promote a selected delta into Pilot** with explicit authorization and verify post-change state. Production remains a later, separately authorized step.

## Current state / authorization boundary

- Production: unchanged.
- Pilot: unchanged; all observations above are SELECT/catalog reads.
- Restore-Test: untouched and protected.
- PR #11: unchanged.
- Vercel configuration: unchanged.
- The baseline remains validated by isolated CI replay #5 and #6; those runs do not constitute a Pilot deployment.
- This assessment is documentation and planning, not a migration ready to apply.

## Sources

- [Pilot Supabase project](https://supabase.com/dashboard/project/pbhqkrwqujkpbawclhfs)
- [Production Supabase project](https://supabase.com/dashboard/project/saxwbaiebvqfltumuqqo)
- [Vercel Academy project](https://vercel.com/scienceyapa-4889/vitrocorp-academy)
- [GitHub Academy HTML](https://github.com/VitrocorpEc/VitrocorpEc/blob/academy/migration-reconciliation-20261227/academy.html)
- [Supabase guide: working with branches](https://supabase.com/docs/guides/deployment/branching/working-with-branches)
