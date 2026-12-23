# VitroCorp Academy — migraciones Supabase

Este directorio comienza a versionar la migración de endurecimiento de `public.lesson_progress`.

## Estado del repositorio

La rama base `a9731e3d321df0b575f0915afc339e51d155d0ed` no contiene `supabase/config.toml`, un directorio previo de migraciones ni un historial de migraciones versionado. Por eso, el archivo SQL aquí guardado es un artefacto de migración revisable, pero todavía no forma parte de un flujo CLI Supabase operativo. **No ejecutar `supabase db push` ni asumir que el despliegue automatizado lo recogerá** hasta que se inicialice y verifique explícitamente la configuración e historial del proyecto.

## Aplicación futura

1. Validar contra el catálogo y las políticas actuales del proyecto Supabase de Producción; no asumir que Recovery QA y Producción siguen idénticos.
2. Conservar primero una copia documentada de las políticas actuales a reemplazar y comprobar que las políticas SELECT de estudiante/admin permanecen intactas.
3. Aplicar primero en Recovery QA y ejecutar la regresión de INSERT/UPDATE con estados publicados/no publicados y matrículas válidas/no válidas.
4. Obtener autorización explícita antes de aplicar en Producción.
5. Después de aplicar, releer `pg_policies` y comprobar que el trigger `academy_lesson_progress_identity_guard` sigue habilitado. No desactivar el trigger para probar cambios de identidad.

## Alcance de la migración

El archivo reemplaza únicamente estas políticas:

- `Students can create progress for active enrollments` (INSERT).
- `Students can update their own lesson progress` (UPDATE, tanto `USING` como `WITH CHECK`).

Exige propiedad por `auth.uid()`, curso publicado, módulo publicado, sesión publicada y matrícula del mismo usuario activa, iniciada y no vencida. No cambia esquema, datos, Storage, pagos, matrículas, publicaciones ni las políticas SELECT/admin.
