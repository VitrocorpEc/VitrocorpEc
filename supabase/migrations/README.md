# VitroCorp Academy — migraciones Supabase

Este directorio contiene el snapshot versionado del historial de migraciones de **Production** de VitroCorp Academy. Incluye el corte histórico de 68 migraciones documentado en el manifiesto y la migración `20261229150622_academy_certificate_lifecycle`, aplicada posteriormente en Production el 29/12/2026.

## Estado del repositorio y del historial — corte 29/12/2026

Se recuperaron 68 filas del ledger de Production, incluyendo la sentencia SQL de cada registro. El manifiesto `supabase/reconciliation/production-migration-ledger-20261229.csv` representa ese corte previo a la migración de certificados y conserva `statement_count`, `sql_chars` y `sql_md5`. Verificación de integridad del HEAD revisado: **68/68 archivos coinciden exactamente en MD5 y longitud** con sus filas del manifiesto. Production registra actualmente 69 versiones, incluida `20261229150622_academy_certificate_lifecycle`.

Esta rama es **Production-canonical**. Pilot mantiene una discrepancia independiente para `lesson_progress_publication_gate`: Pilot registra `20261223181241`, mientras Production registra `20261228030141`. El cuerpo SQL es el mismo salvo una línea en blanco final. La copia de Pilot se conserva fuera de `supabase/migrations/` en `supabase/reconciliation/pilot-history/`; no usar esta rama para un `db push` hacia Pilot.

La recuperación/versionado del historial no ejecuta SQL. La migración `20261229150622_academy_certificate_lifecycle` se aplicó después en Production mediante la operación autorizada de aplicación de migración de Supabase y quedó registrada en el ledger; el postflight confirmó el esquema y los permisos esperados y cero certificados emitidos. `supabase/config.jsonc` es configuración local de CLI y no enlaza ni modifica por sí sola un proyecto remoto. No ejecutar `db push` ni `migration repair` como parte de esta reconciliación. Cualquier DDL/DML futura en Production requiere autorización expresa.

### Aplicación verificada en Recovery QA

La migración fue aplicada al proyecto aislado `vitrocorp-academy-pilot` (`pbhqkrwqujkpbawclhfs`) mediante la operación de aplicación de migración de Supabase, no mediante `supabase db push`.

- Archivo fuente: `20261223181241_lesson_progress_publication_gate.sql`.
- Registro creado por Supabase en el historial de Pilot: `20261223181241 — lesson_progress_publication_gate`.
- **Reconciliación completada:** se comparó `supabase_migrations.schema_migrations.statements[1]` de la versión remota `20261223181241` con el artefacto que inicialmente estaba nombrado `20261223173400_lesson_progress_publication_gate.sql`. El SQL coincidió exactamente, salvo el salto de línea final. El archivo de esta rama se renombró a `20261223181241_lesson_progress_publication_gate.sql` para que el versionado local coincida con el registro aplicado en Pilot. No se volvió a ejecutar la migración.
- En el corte de QA del 23/12/2026 no se había aplicado en `vitrocorp-ec`. Posteriormente Production registró el mismo SQL bajo su versión propia `20261228030141`; esa copia canónica está en `supabase/migrations/`, mientras la versión Pilot `20261223181241` permanece fuera de esa carpeta.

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

## Reconciliación y estado final de Production — corte 29/12/2026

**Reconciliación del historial: PASS.**

- Production registra **69 migraciones**.
- El manifiesto conserva el corte histórico de 68 filas anterior al ciclo de certificados. Sus 68 archivos locales coinciden exactamente en MD5 y longitud con el manifiesto (68/68).
- Las 69 versiones del ledger tienen archivo correspondiente en el árbol de `supabase/migrations/`, con versión/nombre coincidentes.
- La migración `20261228030141_lesson_progress_publication_gate` es la versión canónica de Production. Pilot conserva la misma lógica bajo `20261223181241`, fuera de `supabase/migrations/`.
- La migración `20261229150622_academy_certificate_lifecycle` es la 69.ª versión y fue aplicada en Production con autorización expresa el 29/12/2026.

### Aplicación y postflight del ciclo de certificados

- La configuración local `supabase/config.jsonc` fue validada con Supabase CLI 3.4.0; `project_id=vitrocorp-ec`, PostgreSQL 17. La validación no enlaza ni modifica el proyecto remoto.
- La migración de certificados se aplicó mediante la operación de aplicación de migración de Supabase, no mediante `supabase db push`.
- La lectura posterior del ledger confirmó 69 entradas, incluida exactamente la versión `20261229150622` con nombre `academy_certificate_lifecycle`.
- El postflight de solo lectura confirmó `public.academy_certificates`, las cuatro funciones del ciclo, RLS y ACL esperados; el conteo de certificados emitidos persistidos fue **0**.
- No se ejecutó `migration repair` ni se volvió a aplicar el SQL durante la reconciliación del repositorio.

### Integridad y límites

- El manifiesto de 68 filas no incluye la migración de certificados porque representa el corte previo a su aplicación. No afirmar que el MD5 de ese CSV cubra la migración 69.
- Las cabeceras de las migraciones históricas se conservan sin edición para preservar el SQL recuperado/ejecutado. Algunas anotaciones de estado, incluida la del candidato de certificados, describen el momento en que se preparó el archivo antes de la aplicación; **el estado actual se determina por el ledger de Production y este registro**, no por esas anotaciones históricas.
- No usar esta rama Production-canonical para ejecutar migraciones contra Pilot. Su historial mantiene una versión independiente para `lesson_progress_publication_gate`.
- Esta reconciliación no autoriza nuevas escrituras en Production. Cualquier futura migración o cambio de datos requiere revisión, backup/plan de reversión y autorización expresa.

## Alcance de la migración

La migración:
- Crea o reemplaza `public.academy_guard_lesson_progress_identity()`, recuperada de la definición validada en QA.
- Crea el trigger `academy_lesson_progress_identity_guard` como `BEFORE UPDATE` sobre `public.lesson_progress`. Impide modificar `id`, `user_id`, `lesson_id` y `created_at`.
- Reemplaza únicamente estas políticas:
  - `Students can create progress for active enrollments` (INSERT).
  - `Students can update their own lesson progress` (UPDATE, `USING` y `WITH CHECK`).

Las políticas INSERT/UPDATE exigen propietario por `auth.uid()`, curso publicado, módulo publicado, sesión publicada y matrícula del mismo usuario activa, iniciada y no vencida. No modifica políticas SELECT/admin, datos de Producción, Storage, pagos, matrículas ni estados editoriales.

**Estado:** aplicada y validada en Recovery QA/Pilot bajo `20261223181241`; Production registra posteriormente el mismo SQL bajo su versión canónica `20261228030141`. Mantener ambas versiones separadas por entorno; no aplicar la versión Pilot en Production.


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

## Ciclo de certificados — aplicación autorizada en Production — 29/12/2026

Archivo: `20261229150622_academy_certificate_lifecycle.sql`.

- Creado con Supabase CLI 3.4.0 (`supabase migration new academy_certificate_lifecycle`).
- El SQL funcional se derivó del candidato probado en Restore-Test. El wrapper transaccional exterior `BEGIN/COMMIT` se retiró para que el ejecutor de migraciones gestione la transacción.
- SHA-256 de la fuente funcional probada en Restore-Test: `8e6cbc9f8eae7059470edd3cf1ceb7d2f87ad0b9601968f284ec3eaea27ab460`.
- Antes de la aplicación se ejecutó un preflight de solo lectura en Production: columnas requeridas completas; tabla y RLS presentes; ACL de `private` compatible; ausencia de cores previos y duplicados emitidos; restricción única permanente y política DML esperadas.
- La migración incluye metadatos de revocación, índice parcial para un solo certificado emitido por estudiante/curso, RPC privadas `SECURITY DEFINER` con `search_path=''`, wrappers públicos `SECURITY INVOKER` y postflight de privilegios.
- La elegibilidad requiere matrícula activa/vigente, curso publicado, todas las sesiones publicadas completadas, última entrega de cada tarea publicada con al menos 70% y último intento de la evaluación vigente por encima de su `passing_score`. El Proyecto Final continúa siendo voluntario.

### Aplicación y verificación posterior

- Aplicada en Production con autorización expresa mediante la operación de aplicación de migración de Supabase.
- Ledger posterior: versión `20261229150622`, nombre `academy_certificate_lifecycle`; Production totalizó 69 migraciones.
- Postflight: tabla y cuatro funciones presentes; permisos/RLS confirmados; **0 certificados emitidos persistidos**.
- No se emitió ni revocó ningún certificado real como parte de esta aplicación.

### Nota de preservación histórica

Las anotaciones de estado al inicio del archivo SQL se conservaron tal como estaban en el artefacto presentado para aplicación. Por ello, la frase que indicaba que la migración todavía no se había aplicado representa el estado del candidato en el momento de redactarla, no el estado actual. La referencia vigente es el ledger de Production (69 entradas) y el postflight anterior. No editar retrospectivamente el SQL de una migración aplicada; cualquier cambio funcional futuro debe ser una nueva migración versionada y autorizada.

