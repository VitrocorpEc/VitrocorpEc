# VitroCorp Academy — migraciones Supabase

Este directorio versiona la migración de endurecimiento de `public.lesson_progress`.

## Estado del repositorio y del historial

La rama base `a9731e3d321df0b575f0915afc339e51d155d0ed` no contiene `supabase/config.toml` ni los archivos históricos de migraciones versionadas. El proyecto Supabase de Producción sí conserva un historial de migraciones aplicadas. El repositorio y el historial remoto todavía no están reconciliados; por eso **no ejecutar `supabase db push` ni asumir que un despliegue automatizado recogerá este archivo** hasta recuperar/versionar los históricos y verificar explícitamente la configuración del proyecto.

### Aplicación verificada en Recovery QA

La migración fue aplicada al proyecto aislado `vitrocorp-academy-pilot` (`pbhqkrwqujkpbawclhfs`) mediante la operación de aplicación de migración de Supabase, no mediante `supabase db push`.

- Archivo fuente: `20261223181241_lesson_progress_publication_gate.sql`.
- Registro creado por Supabase en el historial de Pilot: `20261223181241 — lesson_progress_publication_gate`.
- **Reconciliación completada:** se comparó `supabase_migrations.schema_migrations.statements[1]` de la versión remota `20261223181241` con el artefacto que inicialmente estaba nombrado `20261223173400_lesson_progress_publication_gate.sql`. El SQL coincidió exactamente, salvo el salto de línea final. El archivo de esta rama se renombró a `20261223181241_lesson_progress_publication_gate.sql` para que el versionado local coincida con el registro aplicado en Pilot. No se volvió a ejecutar la migración.
- No se aplicó en `vitrocorp-ec` (Producción).

## Validación en Recovery QA — 23/12/2026

- RLS permanece habilitado en `public.lesson_progress`.
- La función `public.academy_guard_lesson_progress_identity()` y el trigger `academy_lesson_progress_identity_guard` existen; el trigger está habilitado como `BEFORE UPDATE`.
- Permanecen cuatro políticas en `lesson_progress`: dos SELECT (admin y propietario), INSERT y UPDATE. Las políticas SELECT no se reemplazaron.
- INSERT positivo y UPDATE positivo del propietario con contenidos publicados y matrícula activa/vigente: permitidos.
- El trigger rechazó cambios individuales de `id`, `user_id`, `lesson_id` y `created_at` con SQLSTATE `42501`.
- INSERT fue rechazado por RLS con curso en borrador, módulo no publicado, sesión no publicada, matrícula no activa, matrícula vencida y matrícula con inicio futuro.
- UPDATE afectó cero filas cuando el curso estaba en borrador o la matrícula no estaba activa.
- `USING` y `WITH CHECK` están presentes y contienen los gates de propietario, publicación y matrícula. La negativa dinámica independiente de `WITH CHECK` no se aisló: el trigger intercepta antes las alteraciones de identidad. No desactivar el trigger para forzar esta prueba.
- La prueba SELECT propio/cruzado con dos identidades ya estaba completada en la ronda de QA anterior y no se repitió. En esta instancia Pilot solo había un usuario Auth, por lo que no se intentó simular otro usuario ni crear cuentas.

### Limpieza del fixture

Se eliminó el progreso temporal y la matrícula creada para la prueba; el curso quedó en `draft`, y módulos/sesiones en `is_published=false`. La comprobación final devolvió cero filas en `lesson_progress` y `enrollments`, y ninguna publicación activa.

Durante el montaje temporal se escribió `updated_at=now()` en el curso, sus módulos y sesiones. Se restauraron sus estados editoriales, pero no se capturaron los timestamps anteriores; por tanto, no se afirma que los valores históricos exactos de `updated_at` hayan sido restaurados.

## Aplicación futura en Producción

Antes de cualquier aplicación en Producción:

1. Mantener alineados el archivo `20261223181241_lesson_progress_publication_gate.sql` y el registro de Pilot `20261223181241` (reconciliación puntual completada); antes de automatizar o aplicar en Producción, reconciliar el historial histórico completo y la configuración del repositorio con el proyecto de destino.
2. Revisar el diff final y conservar la evidencia de las políticas actuales.
3. Completar una aceptación end-to-end con una cuenta estudiante independiente en un entorno aislado. No usar la cuenta administradora ni el Preview conectado a Producción para crear entregas o intentos.
4. Obtener autorización explícita para la acción concreta en Producción.
5. Después de la aplicación, verificar políticas INSERT/UPDATE, trigger y función, y confirmar que las políticas SELECT/admin siguen intactas.

## Alcance de la migración

La migración:
- Crea o reemplaza `public.academy_guard_lesson_progress_identity()`, recuperada de la definición validada en QA.
- Crea el trigger `academy_lesson_progress_identity_guard` como `BEFORE UPDATE` sobre `public.lesson_progress`. Impide modificar `id`, `user_id`, `lesson_id` y `created_at`.
- Reemplaza únicamente estas políticas:
  - `Students can create progress for active enrollments` (INSERT).
  - `Students can update their own lesson progress` (UPDATE, `USING` y `WITH CHECK`).

Las políticas INSERT/UPDATE exigen propietario por `auth.uid()`, curso publicado, módulo publicado, sesión publicada y matrícula del mismo usuario activa, iniciada y no vencida. No modifica políticas SELECT/admin, datos de Producción, Storage, pagos, matrículas ni estados editoriales.

**Estado:** migración aplicada y validada en Recovery QA/Pilot; no aplicada en Producción. PR #11 permanece abierto y en draft.


## Aceptación funcional parcial de estudiante en Restore-Test local — 23/12/2026

La prueba de estudiante se ejecutó en la instancia local aislada `supabase_db_VitroCorp-Restore-Test`, no en Pilot ni en Producción.

- Cuenta QA existente: `vitrocorpec@hotmail.com`; identidad distinta de la cuenta administradora.
- Se abrió el aula y S1; el usuario confirmó que el video y los recursos de la sesión se mostraban.
- El usuario marcó S1 como completada y confirmó haber recargado la página. La consulta de solo lectura posterior encontró para la lección S1 (`c56f59c2-dc51-46ad-9d23-ddad08e7674f`) un `completed_at` no nulo: `2026-12-23 20:18:15.662+00`. Esto confirma persistencia del progreso en la base local; no se conserva una captura del porcentaje mostrado tras la recarga.
- La prueba no envió tareas ni evaluaciones y no consultó certificados. Esos flujos siguen pendientes para completar la aceptación E2E.
- Restauración posterior ejecutada con `COMMIT`: curso `draft`, matrícula `revoked`, 3 módulos y 6 sesiones no publicados, y 6 filas de progreso del curso conservadas. Los otros 7 registros de progreso de la cuenta no se incluyeron en las actualizaciones.
- No se modificaron Pilot, Producción, Auth, otros registros, ni estados de publicación remotos.

**Resultado:** acceso del estudiante, carga de S1 y persistencia de progreso verificados en Restore-Test local. La aceptación E2E completa aún no está cerrada.


## Cola de revisión docente y filtro de actividades publicadas — 23/12/2026

Se incorporó en `academy.html` una sección administrativa de revisión docente:

- Comprueba `is_current_user_admin` antes de consultar la cola.
- Carga solo entregas e intentos con estado `submitted`.
- Para tareas muestra la sesión, estudiante, comentario y enlace temporal del archivo.
- Para tareas y evaluaciones permite registrar una nota dentro del máximo configurado y exige retroalimentación no vacía.
- El guardado cambia el estado a `reviewed` y registra `reviewed_by` y `reviewed_at`. El estudiante consulta la nota y retroalimentación al volver a abrir su sesión.
- La consulta de actividades del aula ahora filtra `lesson_assignments.is_published=true` antes de usar `maybeSingle()`, evitando cargar tareas en borrador.

### Límites conocidos para la prueba local

- Restore-Test contiene un registro adicional `PRUEBA – Asignación 2` en S1, actualmente publicado. Para probar el Deber 1 real sin ambigüedad, despublicarlo solo durante la prueba local y restaurar su valor original al finalizar.
- La política compartida de Storage permite INSERT y SELECT en `academy-assignment-submissions`, pero no muestra una política DELETE para usuarios autenticados. La limpieza del archivo subido para QA debe hacerse por un mecanismo administrativo local autorizado (por ejemplo, Storage en Studio); no asumir que cerrar o borrar la fila elimina el objeto.
- El Preview automático de esta rama está conectado a Supabase Production. No usarlo para insertar entregas, intentos, progreso ni matrículas.
- La nueva cola se ha construido y el Preview compila/despliega como `READY`; falta aceptación funcional desde una sesión administrativa en Restore-Test y verificación posterior desde la sesión estudiante.

**Estado:** funcionalidad implementada en la rama draft; no fusionada. No se modificó Producción ni se ejecutó SQL remoto.
