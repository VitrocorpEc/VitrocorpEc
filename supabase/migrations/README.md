# VitroCorp Academy — migraciones Supabase

Este directorio contiene el snapshot versionado del historial de migraciones de **Production** de VitroCorp Academy, junto al candidato de ciclo de certificados aún no aplicado.

## Estado del repositorio y del historial — corte 29/12/2026

Se recuperaron las 68 filas de `supabase_migrations.schema_migrations` de Production, incluyendo la sentencia SQL de cada registro, y se reconstruyeron los archivos históricos con sus versiones/nombres exactos. El manifiesto `supabase/reconciliation/production-migration-ledger-20261229.csv` conserva conteo, longitud y MD5 del SQL fuente.

Esta rama es **Production-canonical**. Pilot mantiene una discrepancia independiente para `lesson_progress_publication_gate`: Pilot registra `20261223181241`, mientras Production registra `20261228030141`. El cuerpo SQL es el mismo salvo una línea en blanco final. La copia de Pilot se conserva fuera de `supabase/migrations/` en `supabase/reconciliation/pilot-history/`; no usar esta rama para un `db push` hacia Pilot.

La recuperación/versionado no aplica ninguna migración. **No ejecutar `supabase db push` ni `migration repair`** hasta revisar el diff de recuperación, incorporar/verificar `supabase/config.toml`, comprobar la conexión contra el proyecto destino y ejecutar primero el plan de validación en modo dry-run. La migración candidata de certificados sigue sin aplicar y requiere autorización explícita para cualquier DDL en Production.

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

## Siguiente validación para el release de Production — corte 29/12/2026

**Reconciliación del historial: PASS.** La carpeta `supabase/migrations/` contiene ahora 68/68 archivos históricos que coinciden por versión y nombre con el ledger consultado en Production. Se conserva la huella de cada sentencia en `supabase/reconciliation/production-migration-ledger-20261229.csv`. El archivo de evaluaciones coincide exactamente con el SQL remoto. El archivo `lesson_progress_publication_gate` de Production usa la versión `20261228030141`; la versión `20261223181241` de Pilot se conserva por separado fuera de la carpeta de migraciones.

**Esto no autoriza aplicar nada.** En esta rama el único archivo pendiente de Production es el candidato `20261229150622_academy_certificate_lifecycle.sql`.

Antes de cualquier aplicación:

1. La rama ya incluye `supabase/config.jsonc`, generado con Supabase CLI 3.4.0, `project_id=vitrocorp-ec` y PostgreSQL 17. `supabase config validate` pasó en CLI 3.4.0. Esta configuración es local y no enlaza ni modifica un proyecto remoto.
2. Ejecutar `supabase migration list --remote=saxwbaiebvqfltumuqqo` en modo de lectura y comprobar que las 68 versiones locales/remotas coincidan, sin reparar ni alterar el ledger. El parámetro `--remote` apunta explícitamente a Production; no usar el ref de Pilot.
3. Ejecutar únicamente `supabase db push --dry-run --remote=saxwbaiebvqfltumuqqo`; el resultado esperado es que el único cambio propuesto sea `20261229150622_academy_certificate_lifecycle`. Si aparece cualquier otra versión, detenerse e investigar.
4. Revisar el diff, el backup y el plan de reversión; obtener autorización expresa para aplicar el candidato en Production. No ejecutar `db push` real antes de esa autorización.
5. Después de una aplicación autorizada, verificar funciones, grants, RLS, índice parcial, ausencia de duplicados y reglas de elegibilidad. Mantener el E2E de certificado para el primer estudiante elegible legítimo.

En Restore-Test ya se completaron los E2E de aula, pagos y ciclo de certificados. No repetir esas pruebas sin una regresión. No usar la cuenta administradora como estudiante ni el Preview conectado a Production para escrituras.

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

## Versionado de evaluaciones de Academy — 28/12/2026

**Candidato preparado; pendiente de integración/aplicación autorizada.** La migración `20261228161630_20261228100000_academy_assessment_versioning.sql` añade versiones de evaluación, límite de intentos, nota mínima y numeración histórica de intentos. Al editar una evaluación con intentos previos, archiva la versión anterior y crea una nueva, preservando los intentos y sus preguntas históricas.

### Evidencia de aceptación aislada

- Replay completo de baseline + candidato + prueba funcional: GitHub Actions run [#10](https://github.com/VitrocorpEc/VitrocorpEc/actions/runs/52325798402), SUCCESS. 21 migraciones de baseline; 22 controles PASS / 0 FAIL; aplicación del candidato; validación estructural; escenarios funcionales; limpieza del Supabase temporal.
- Interfaz de estudiante y editor administrativo: GitHub Actions run [#6](https://github.com/VitrocorpEc/VitrocorpEc/actions/runs/52327415064), SUCCESS. Incluye análisis sintáctico del módulo JavaScript y comprobaciones de contrato de la UI.
- Prueba reversible de comportamiento: `supabase/reconciliation/ACADEMY-ASSESSMENT-VERSIONING-BEHAVIOR-TEST.sql`. Usa usuarios y contenido sintéticos y termina con `ROLLBACK`; no contiene datos de Academy reales. Incluye ambos caminos del RPC: actualización de una evaluación con intentos previos (archiva la versión anterior) y edición antes del primer intento (conserva el mismo ID/versión y reemplaza preguntas y claves docentes). La versión ampliada pasó el replay #11.
- Corrección RLS: las políticas SELECT de estudiantes para evaluaciones y preguntas ahora exigen la versión actual publicada. Las políticas administrativas `FOR ALL` se mantienen para conservar lectura del historial archivado.
- Replay ampliado #12: [GitHub Actions](https://github.com/VitrocorpEc/VitrocorpEc/actions/runs/52332839778), SUCCESS. 21 migraciones de baseline; 22 PASS / 0 FAIL; validación estructural de las tres políticas de escritura/lectura con gate `is_current`; test RLS confirma que el estudiante no ve v1 archivada ni sus preguntas, sí ve v2 actual y el administrador conserva acceso a v1; limpieza del Supabase temporal.
- CI de interfaz #10: [GitHub Actions](https://github.com/VitrocorpEc/VitrocorpEc/actions/runs/52332805766), SUCCESS sobre el commit actualizado del PR.

### Alcance y cautelas

- La aceptación se realizó en Supabase local desechable dentro de GitHub Actions, no en Production, Pilot o Restore-Test.
- El cambio de interfaz depende de que la migración se aplique primero o conjuntamente; no desplegar la UI sin esas columnas y funciones.
- No incluye certificado lifecycle, recursos de laboratorio virtual, Storage, pagos, matrículas ni cambios de contenido.
- Este registro no autoriza `db push`, despliegue, merge ni aplicación remota. Requiere revisión final y autorización expresa antes de modificar Production.


## Aplicación autorizada en Production — 28/12/2026

- Proyecto: `vitrocorp-ec` (`saxwbaiebvqfltumuqqo`).
- Aplicación realizada mediante Supabase `apply_migration`; el resultado fue `success: true`.
- Supabase registró la versión real `20261228161630` con nombre `20261228100000_academy_assessment_versioning`. El archivo versionado se alinea con ese par exacto de versión/nombre para que el historial remoto sea representable por el repositorio.
- Verificación posterior: 9/9 controles PASS: columnas, RLS estudiante/admin, trigger, funciones, restricciones/índices, grants, integridad de intentos y configuración de evaluaciones.
- Estado de datos tras aplicar: 13 evaluaciones, 1 intento existente; cero intentos con numeración inválida, cero configuraciones inválidas y cero lecciones con más de una versión actual.
- La RPC nueva usa SECURITY INVOKER, con EXECUTE para `authenticated` y sin EXECUTE para `anon` ni `PUBLIC`. El trigger de numeración usa SECURITY DEFINER en esquema private con search_path vacío.
- Security Advisors también muestra avisos generales de funciones SECURITY DEFINER para certificados/pagos y protección de contraseñas filtradas deshabilitada. Esos hallazgos están fuera del alcance de esta migración y no fueron modificados.
- No se integró ni desplegó la UI. PR #17 sigue abierto; su fusión requiere autorización específica posterior.

## Candidato de ciclo de certificados — 29/12/2026

Archivo: `20261229150622_academy_certificate_lifecycle.sql`.

- Creado con Supabase CLI 3.4.0 (`supabase migration new academy_certificate_lifecycle`).
- Candidato de release preparado desde el SQL probado en Restore-Test; no aplicado en Production ni Pilot.
- SHA-256 del SQL fuente probado en Restore-Test: `8e6cbc9f8eae7059470edd3cf1ceb7d2f87ad0b9601968f284ec3eaea27ab460`.
- Preflight equivalente ejecutado en Production mediante SELECT: columnas requeridas completas; tabla y RLS presentes; ACL de `private` compatible; sin cores previos; sin duplicados emitidos; sin certificados existentes; restricción única permanente identificada; política DML esperada presente.
- La migración contiene preflight, creación de metadatos de revocación, índice parcial de un solo certificado emitido por estudiante/curso, RPC privadas SECURITY DEFINER con `search_path=''`, wrappers públicos SECURITY INVOKER y postflight de privilegios.
- El wrapper transaccional externo `BEGIN/COMMIT` del artefacto de Restore-Test se omitió porque el ejecutor de migraciones administra la transacción.

### Bloqueo de aplicación automatizada

**No ejecutar `supabase db push` todavía.** En el corte del 29/12/2026 Production registra 68 migraciones aplicadas; la rama base antes de este candidato conservaba solo dos archivos SQL y esta rama añade el tercer archivo, que sigue sin aplicar. Además, la migración `lesson_progress_publication_gate` aparece en Production como versión `20261228030141` y en el repositorio/Pilot como `20261223181241`; su cuerpo SQL coincide (solo difiere una línea en blanco final), pero la versión del ledger no. Esa divergencia entre entornos y el historial incompleto deben reconciliarse antes de usar el flujo CLI automático.

La creación de este archivo no autoriza DDL/DML en Production ni Pilot. La aplicación requiere revisión final, respaldo/plan de reversión y autorización explícita.
