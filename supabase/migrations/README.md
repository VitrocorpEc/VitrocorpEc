# VitroCorp Academy — migraciones Supabase

Este directorio versiona las migraciones de Supabase para Academy, incluidas las políticas de `public.lesson_progress` y la visibilidad de cursos inscritos.

## Estado del repositorio y del historial

La rama base `a9731e3d321df0b575f0915afc339e51d155d0ed` no contiene `supabase/config.toml` ni las fuentes históricas. Esta rama de reconciliación recuperó 16 migraciones históricas (14 Academy y 2 dependencias compartidas) y añadió el hardening de visibilidad aplicado en ambos proyectos. El cotejo del catálogo Production encontró tres tablas sin DDL en el ledger (`course_modules`, `course_lessons`, `private.academy_payment_settings`) y cuatro RPCs requeridos por `academy.html` sin registro de creación (`private/public.admin_list_enrollments`, `private/public.get_bank_transfer_details`); sus definiciones están capturadas en candidatos separados; los cuatro RPC ausentes se cotejaron con Production, coinciden sus cuerpos/atributos de seguridad/permisos y aún requieren replay aislado. También están capturados los overrides de certificados y el delta de una política Storage. El baseline aún no es ejecutable: estos candidatos no han pasado replay, falta comprobar la equivalencia del esquema en una instancia nueva y preservar el Restore-Test existente con su evidencia QA. Por tanto **no ejecutar `supabase db push` ni asumir que un despliegue automatizado recogerá este directorio**.

### Aplicación verificada en Recovery QA

La migración fue aplicada al proyecto aislado `vitrocorp-academy-pilot` (`pbhqkrwqujkpbawclhfs`) mediante la operación de aplicación de migración de Supabase, no mediante `supabase db push`.

- Archivo fuente: `20261223181241_lesson_progress_publication_gate.sql`.
- Registro creado por Supabase en el historial de Pilot: `20261223181241 — lesson_progress_publication_gate`.
- **Reconciliación completada:** se comparó `supabase_migrations.schema_migrations.statements[1]` de la versión remota `20261223181241` con el artefacto que inicialmente estaba nombrado `20261223173400_lesson_progress_publication_gate.sql`. El SQL coincidió exactamente, salvo el salto de línea final. El archivo de esta rama se renombró para coincidir con la versión Pilot y posteriormente se archivó en `supabase/reconciliation/pilot-only/20261223181241_lesson_progress_publication_gate.sql`; no se encuentra en la carpeta ejecutable de migraciones del baseline. No se volvió a ejecutar la migración.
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

1. Mantener el artefacto archivado en `supabase/reconciliation/pilot-only/20261223181241_lesson_progress_publication_gate.sql` alineado con el registro Pilot `20261223181241`; no incluirlo en el baseline Production-compatible. Cualquier promoción exige evaluación y autorización separadas.
2. Revisar el diff final y conservar la evidencia de las políticas actuales.
3. Mantener la aceptación funcional en un entorno aislado. En Restore-Test se verificaron acceso al aula, progreso, envío y revisión de evaluación, carga/lectura del archivo de Deber 1 y limpieza del objeto Storage y su registro. También se validó la carga simultánea de dos asignaciones en S1. No usar la cuenta administradora como estudiante ni el Preview conectado a Producción para escrituras.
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


## Aceptación funcional en Restore-Test local — 23/12/2026

La aceptación funcional se amplió en la instancia local aislada `supabase_db_VitroCorp-Restore-Test`, utilizando la rama `academy/integrated-classroom-rls-20261223` en una copia de trabajo separada. No se utilizaron el Preview de Vercel ni las bases remotas para las escrituras de estudiante.

- La cuenta QA independiente `vitrocorpec@hotmail.com` inició sesión, abrió el aula de Bioemprendimiento y S1, y visualizó el contenido, las actividades y los cuatro materiales complementarios.
- Se habilitaron temporalmente el curso, módulo/S1, matrícula QA, Deber 1 y Evaluación 1. La asignación duplicada local `PRUEBA – Asignación 2` se ocultó durante la prueba para que solo hubiera una tarea visible.
- La Evaluación 1 se envió desde el estudiante. Se verificó un único intento: `f8f537e9-6548-4092-bc1c-5fb9bd669542`.
- La cola **Revisión docente** mostró las tres respuestas, respuestas esperadas y controles de revisión. La consulta SQL confirmó el resultado guardado: `status=reviewed`, `score=3.00`, `reviewed_at=2026-12-23 21:25:41.187+00`, `reviewed_by` presente y retroalimentación completa.
- La prueba del 23/12 confirmó la carga de un PNG sintético de QA para Deber 1, su visualización docente mediante enlace firmado y la eliminación del objeto exacto desde Storage Studio, seguida de la eliminación de su fila QA.
- No se alteraron las seis filas históricas de progreso ni se emitieron certificados.

### Restauración de Restore-Test

La transacción de restauración finalizó con `COMMIT` y confirmó los estados originales:

- Curso `draft` y matrícula QA `revoked`.
- Módulo 1 y S1 con `is_published=false`.
- Deber 1 y Evaluación 1 con `is_published=false`.
- Asignación duplicada `PRUEBA – Asignación 2` con `is_published=true`.
- El intento de evaluación revisado se conservó como evidencia QA (`reviewed`, `3.00/3`); no se modificaron progreso ni certificados.

**Resultado:** acceso a S1, envío de Evaluación 1, visibilidad en la cola docente y guardado de calificación/retroalimentación verificados en Restore-Test. La restauración local también quedó completada. Producción y Pilot no recibieron escrituras ni cambios de publicación.

## Cola de revisión docente y filtro de actividades publicadas — 23/12/2026

La rama incorpora en `academy.html` una sección administrativa de revisión docente:

- Comprueba `is_current_user_admin` antes de consultar la cola.
- Carga únicamente entregas e intentos en estado `submitted`.
- Para tareas muestra estudiante, sesión, comentario y enlace temporal del archivo.
- Para tareas y evaluaciones permite guardar una nota dentro del máximo configurado y exige retroalimentación no vacía.
- El guardado cambia el estado a `reviewed` y registra `reviewed_by` y `reviewed_at`; el estudiante puede consultar nota y comentarios en el aula.
- La prueba local de Evaluación 1 confirmó el ciclo completo de envío, revisión y lectura SQL del resultado. La prueba posterior de Deber 1 confirmó carga, lectura docente y limpieza del archivo sintético de QA.
- La consulta del aula recupera todas las asignaciones publicadas de la sesión, ordenadas por created_at; no utiliza maybeSingle() para lesson_assignments. La validación con dos actividades publicadas en S1 confirmó que ambas tarjetas cargan correctamente.

### Límites conocidos

- Restore-Test contiene la asignación adicional `PRUEBA – Asignación 2` en S1. Su estado publicado fue restaurado al terminar la prueba.
- Storage no ofrece DELETE a estudiantes para cademy-assignment-submissions. La prueba local confirmó que el objeto puede eliminarse individualmente desde Storage Studio; borrar solo la fila SQL no elimina el objeto físico.
- El Preview automático de esta rama está conectado a Supabase Production. No usarlo para insertar entregas, intentos, progreso ni matrículas.

**Estado:** revisión docente implementada y flujo de evaluación validado en Restore-Test local. La carga de archivo del Deber 1 y la reconciliación del historial histórico de migraciones siguen pendientes. PR #11 permanece abierto en draft y sin fusionar. Producción no ha recibido esta migración ni cambios derivados de esta prueba.
## Cierre de pruebas E2E de tareas y evaluaciones — 23/12/2026

Pruebas realizadas exclusivamente en `supabase_db_VitroCorp-Restore-Test`, desde la copia local aislada de PR #11.

- **Evaluación 1:** envío desde la cuenta QA y revisión docente confirmados. Intento `f8f537e9-6548-4092-bc1c-5fb9bd669542`: `reviewed`, nota `3.00/3`, retroalimentación y datos de revisión persistidos. Se conservó como evidencia.
- **Deber 1:** archivo PNG sintético enviado desde el estudiante, visible en la cola docente y abierto mediante enlace firmado. No se calificó.
- **Limpieza:** objeto exacto eliminado individualmente desde Storage Studio y fila QA `fe0164d3-c5f1-4fcb-a083-cde8a2be96e2` eliminada de `public.assignment_submissions`. Conteo final: `0` entregas QA restantes.
- **Incidencia:** el error inicial con dos asignaciones publicadas se atribuyó al uso de .maybeSingle() en lesson_assignments. La corrección local fue aplicada y validada con ambas actividades visibles.
- **Restauración confirmada:** curso `draft`, matrícula `revoked`, módulo 1 y S1 no publicados, Deber 1 no publicado y asignación duplicada restaurada a `is_published=true`.
- Se conservaron las seis filas preexistentes de `lesson_progress`. No se modificaron certificados ni se emitieron certificados.

**Alcance:** sin escrituras en Producción o Pilot, sin cambios remotos de permisos, sin commits, pushes ni despliegues. PR #11 permanece abierto en draft y sin fusionar.

**Estado técnico:** incidencia de múltiples asignaciones resuelta y validada en Restore-Test local. No repetir esta prueba salvo cambios de código o regresión.


## Cierre de incidencia: múltiples asignaciones por sesión — 23/12/2026

### Causa raíz
`loadStudentLessonActivities(lesson)` utilizaba `.maybeSingle()` para consultar `lesson_assignments`, aunque una sesión puede tener varias asignaciones publicadas. La respuesta con múltiples filas provocaba el error de carga.

### Corrección local
- Consulta ordenada con `.order('created_at',{ascending:true})`.
- Resultado normalizado como lista `assignments`.
- Condición de lista vacía adaptada a `assignments.length`.
- Recorrido individual mediante `for...of`, compatible con los `await` internos.
- Se conservan las consultas `.maybeSingle()` de evaluación y entrega individual.

### Validación
- `git diff --check`: sin errores.
- Sintaxis JavaScript ES Module: correcta.
- S1 mostró simultáneamente Deber 1 y PRUEBA – Asignación 2.
- No se enviaron archivos ni tareas.

### Restauración
- Curso: `draft`.
- Matrícula QA: `revoked`.
- Módulo 1 y S1: `is_published=false`.
- Deber 1: `is_published=false`.
- Asignación temporal: `is_published=true`.

### Dictamen y alcance
Causa raíz identificada, corrección aplicada y escenario de múltiples asignaciones validado localmente. Sin cambios en Production, Pilot o GitHub remoto; sin commit, push, merge ni deploy. PR #11 permanece abierto en draft.


## Hardening de visibilidad de cursos — 27/12/2026

Archivo canónico:

`20261227230721_harden_course_select_policy_require_published_active_enrollment.sql`

Esta migración contiene la sentencia aplicada y verificada en los dos proyectos. Exige que un estudiante solo pueda leer un curso por matrícula cuando el curso está publicado y la matrícula pertenece al usuario autenticado, está activa, ya comenzó y no ha vencido. Conserva las políticas de administración y el catálogo público de cursos publicados.

### Registro remoto confirmado

| Proyecto | Versión | Nombre | Estado |
| --- | --- | --- | --- |
| Production `saxwbaiebvqfltumuqqo` | `20261227230721` | `harden_course_select_policy_require_published_active_enrollment` | Aplicada |
| Pilot `pbhqkrwqujkpbawclhfs` | `20261227230721` | `harden_course_select_policy_require_published_active_enrollment` | Aplicada; versión normalizada en el ledger |

Ambos ledgers contienen una sentencia de 548 bytes y la misma huella SHA-256 de la sentencia:

`a9402b953d4869031849da10f7c180af951eba2cac16268c054270f87038b3b5`.

El archivo usa `20261227230721` como versión canónica, registrada ahora en Production y Pilot. El ledger de Pilot fue normalizado el 27/12/2026 cambiando solo `version` de `20261227230651` a `20261227230721`; la sentencia y el resto de metadatos se conservaron intactos. Se verificó posteriormente mediante `list_migrations` y comparación de hash. La operación se hizo en una transacción SQL directa porque el conector no expone el subcomando CLI `migration repair`; no se volvió a ejecutar el DDL.

### Normalización del historial Pilot (solo ledger; completada 27/12/2026)

El conector de esta sesión no expone el subcomando CLI `supabase migration repair`. Se normalizó el ledger de Pilot mediante una única transacción SQL con guardas: exigir una fila antigua exacta y ausencia de la versión canónica, actualizar solo `version`, y abortar si el número de filas no era exactamente uno. No se reejecutó el DDL.

Comprobación posterior:
- Production y Pilot muestran una sola fila con versión `20261227230721`.
- Cada fila conserva 1 sentencia / 548 bytes.
- Huella SHA-256 en ambos: `a9402b953d4869031849da10f7c180af951eba2cac16268c054270f87038b3b5`.
- La versión antigua `20261227230651` ya no aparece en `list_migrations` de Pilot.

La reparación de historial no certifica por sí sola que el esquema completo de Production y Pilot sea idéntico.

### Migración del gate de progreso

El gate `20261223181241_lesson_progress_publication_gate.sql` permanece registrado como aplicado en Pilot (`20261223181241`) y no está registrado en Production. El archivo original sigue en la rama de PR #11; en esta rama de reconciliación se conserva en `supabase/reconciliation/pilot-only/`, fuera de `supabase/migrations/`. No marcarlo como aplicado en Production por reparación de historial: requiere evaluación técnica y autorización de aplicación independiente.

### Límites de sincronización

- Esta carpeta todavía no constituye el historial completo del backend global. El baseline que se está preparando tiene alcance exclusivo de Academy; no necesita incorporar los dominios de laboratorio, ebooks ni QA temporal.
- Production contiene migraciones de Academy, seguridad compartida, QA temporal, ebooks y laboratorio/otros dominios. Para un baseline de Academy, excluir los 41 registros de laboratorio/otros dominios, el catálogo de ebooks y los accesos temporales de QA; revisar solo las dependencias de seguridad/autorización que se demuestren necesarias.
- No ejecutar `supabase db push` ni automatizar promoción de migraciones mientras no se establezca un baseline completo y sus dependencias.
- Este branch parte del head de PR #11 para conservar el aula integrada. No modifica `main`, no fusiona PR #11 y no despliega Vercel.

Fuentes: [Supabase — Deploy database migrations](https://supabase.com/docs/guides/deployment/database-migrations) · [Supabase CLI — migration repair](https://supabase.com/docs/reference/cli/supabase-migration-repair).


## Inventario del historial compartido de Production

El inventario de los 66 registros de Production, clasificados por dominio, está en [PRODUCTION-LEDGER-INVENTORY.md](./PRODUCTION-LEDGER-INVENTORY.md). Allí se identifican 41 registros de laboratorio/otros dominios, separados de las 15 migraciones Academy y de las 3 de seguridad compartida.

Las tres migraciones revisadas —integridad de lotes/formulaciones/calidad, transferencia de cantidades entre lotes y ciclo de obsolescencia de formulaciones— son **funcionalidad del sistema de laboratorio, no de Academy**. Sus objetos están presentes en Production y las definiciones comprobadas coinciden con el SQL archivado o su evolución posterior. La vía histórica exacta de aplicación no se puede demostrar solo con el catálogo. Estos registros quedan fuera del baseline y de los bloqueos de lanzamiento Academy; no reejecutar ni reparar esas entradas.

El manifiesto es una auditoría global, no una cadena de replay. Para Academy, el siguiente trabajo es identificar sus dependencias compartidas reales, en particular las de autenticación y autorización. La reconciliación de todo el backend Lab solo será necesaria si el repositorio pasa a gobernar también ese dominio. No ejecutar `db push` ni promover cambios hasta validar el baseline académico.

## Baseline Academy — alcance y fuentes históricas recuperadas

La especificación delimitada del baseline está en [ACADEMY-BASELINE-SPEC.md](../ACADEMY-BASELINE-SPEC.md); su inventario automático está en [ACADEMY-BASELINE-MANIFEST.json](../ACADEMY-BASELINE-MANIFEST.json).

### Recuperación de fuentes — 27/12/2026

Se recuperaron desde `supabase_migrations.schema_migrations` de Production y se añadieron a esta carpeta **14 migraciones Academy y 2 dependencias compartidas**. Las 16 versiones se compararon contra el SQL almacenado: 15 coinciden exactamente; `20261120223304_secure_single_admin_access.sql` se sanitizó para retirar el INSERT que otorgaba administración a un UUID Auth fijo. El administrador se provisionará por separado. No quedó ningún UUID de usuario en esa migración.

La migración global `20261121071603_revoke_client_truncate_on_public_tables` se mantiene fuera del baseline Academy porque afecta todo el esquema `public`. También permanecen excluidas las seis migraciones de QA temporal, la de ebooks y las 41 del dominio Lab/otros.

### Dos migraciones que requieren especial atención

- `20261227230721_harden_course_select_policy_require_published_active_enrollment.sql` está aplicada y registrada en Production y Pilot.
- `20261223181241_lesson_progress_publication_gate.sql` está aplicada en Pilot, pero no en Production. PR #11 conserva su archivo original; esta rama de reconciliación lo archiva fuera de `supabase/migrations/` para excluirlo del baseline.

Por eso, **no ejecutar `supabase db push` desde esta rama contra Production**. El directorio contiene una migración que Production aún no registra y su aplicación necesita una decisión independiente.

### Estado del baseline

Las fuentes históricas ya están versionadas, pero el baseline sigue incompleto: Production tiene `private.academy_payment_settings` y `private.get_bank_transfer_details(uuid)` sin registro histórico en el ledger. El DDL, sin la fila bancaria, está capturado para revisión en [ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql](../reconciliation/ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql); **no es una migración y no se ha ejecutado**. También hay divergencias en emisión y verificación de certificados, default del código de certificado, políticas de progreso y configuración Storage. El detalle está en la especificación.

La especificación de conciliación está en [ACADEMY-BASELINE-SPEC.md](../ACADEMY-BASELINE-SPEC.md) y el estado mecánico en [ACADEMY-BASELINE-MANIFEST.json](../ACADEMY-BASELINE-MANIFEST.json). El cruce estático de dependencias de `academy.html` también está documentado en la sección 7.6 de la especificación. El catálogo de Production también contiene `course_modules` y `course_lessons` sin DDL en el ledger; su definición está capturada en [ACADEMY-CORE-CONTENT-TABLES-CANDIDATE.sql](../reconciliation/ACADEMY-CORE-CONTENT-TABLES-CANDIDATE.sql) y debe replayarse antes de la migración de progreso. La secuencia ordenada de replay y sus precondiciones están en [ACADEMY-BASELINE-REPLAY-PLAN.md](../ACADEMY-BASELINE-REPLAY-PLAN.md); el documento no se ha ejecutado. El verificador de aceptación de solo lectura está en [ACADEMY-BASELINE-POST-REPLAY-CHECKS.sql](../reconciliation/ACADEMY-BASELINE-POST-REPLAY-CHECKS.sql). Debe ejecutarse solo en una instancia nueva y desechable; no resetear el Restore-Test existente, que conserva evidencia QA. Su sintaxis se comprobó en Production mediante una consulta SELECT-only: 20 controles pasaron y falló únicamente el control esperado de base vacía, porque Production contiene datos reales. Esto no equivale al replay ni valida una instancia vacía. El override de certificados capturado desde Production está en [ACADEMY-CERTIFICATE-PRODUCTION-OVERRIDES-CANDIDATE.sql](../reconciliation/ACADEMY-CERTIFICATE-PRODUCTION-OVERRIDES-CANDIDATE.sql); no es una migración y requiere replay local. Los artefactos de Storage de Production están capturados fuera de esta carpeta: [snapshot de las ocho políticas](../reconciliation/ACADEMY-STORAGE-PRODUCTION-CANDIDATE.sql) (solo evidencia; no ejecutar), [delta de una política endurecida](../reconciliation/ACADEMY-STORAGE-POLICY-DELTA-CANDIDATE.sql) (pendiente de replay local) y [fragmento de buckets](../reconciliation/ACADEMY-STORAGE-PRODUCTION-BUCKETS.config.toml) (solo referencia). Las ocho políticas ya están creadas por tres migraciones históricas; el delta aplica solo después de ellas en un Restore-Test aislado. Las tres migraciones también insertan los buckets, por lo que no se debe cargar el TOML como una segunda vía de provisión. El cotejo de solo lectura confirmó diferencias de certificados, progreso, Storage y permisos Admin entre Production y Pilot; el detalle y los criterios de reproducción están documentados en la especificación. La candidata de datos bancarios coincide con el catálogo Production, pero sus mensajes en Pilot contienen texto con mojibake y no se ha ejecutado replay local.

No existe aún `supabase/config.toml` en esta rama. Antes de cualquier validación local se debe definir la configuración y destino. En Supabase CLI v3 los comandos DB apuntan a local por defecto; los destinos alojados requieren `--remote` explícito y las mutaciones hospedadas solicitan confirmación. No hubo DDL/DML, `migration repair`, `db push`, merge ni despliegue durante esta recuperación.
