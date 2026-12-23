# VitroCorp Academy — migraciones Supabase

Este directorio versiona la migración de endurecimiento de `public.lesson_progress`.

## Estado del repositorio

La rama base `a9731e3d321df0b575f0915afc339e51d155d0ed` no contiene `supabase/config.toml` ni los archivos históricos de migraciones versionadas. El proyecto Supabase remoto sí conserva un historial de migraciones aplicadas. Por eso, el SQL aquí guardado es un artefacto revisable, pero todavía no forma parte de un flujo CLI reproducible. **No ejecutar `supabase db push` ni asumir que un despliegue automatizado lo recogerá** hasta reconciliar el historial remoto, recuperar/versionar los archivos históricos y verificar explícitamente la configuración del proyecto.

## Aplicación futura

1. Revisar el diff de esta migración y verificarlo primero en Recovery QA.
2. Confirmar que las políticas SELECT de estudiante/admin permanecen intactas.
3. Verificar que el trigger `academy_lesson_progress_identity_guard` queda habilitado y que bloquea cambios de identidad con SQLSTATE `42501`.
4. Ejecutar la regresión RLS de INSERT/UPDATE con curso, módulo y sesión publicados/no publicados y matrículas válidas/no válidas. Las pruebas SELECT propio/cruzado ya se superaron en Recovery QA y no deben repetirse sin una regresión.
5. Reconciliar el historial remoto de migraciones con los archivos/configuración del repositorio antes de automatizar una aplicación CLI.
6. Obtener autorización explícita antes de aplicar en Producción.
7. Después de aplicar, releer `pg_policies`, comprobar el trigger y la función, y verificar que las políticas SELECT/admin siguen intactas.

## Alcance de la migración

La migración:
- Crea o reemplaza `public.academy_guard_lesson_progress_identity()`, recuperada de la definición de Recovery QA.
- Crea el trigger `academy_lesson_progress_identity_guard` como `BEFORE UPDATE` sobre `public.lesson_progress`. Impide modificar `id`, `user_id`, `lesson_id` y `created_at`.
- Reemplaza únicamente estas políticas:
  - `Students can create progress for active enrollments` (INSERT).
  - `Students can update their own lesson progress` (UPDATE, `USING` y `WITH CHECK`).

Las políticas INSERT/UPDATE exigen propietario por `auth.uid()`, curso publicado, módulo publicado, sesión publicada y matrícula del mismo usuario activa, iniciada y no vencida. No modifica políticas SELECT/admin, datos, Storage, pagos, matrículas ni publicaciones.

**Estado:** artefacto para revisión; no aplicado a Producción.
