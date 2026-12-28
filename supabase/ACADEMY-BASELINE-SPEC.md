# VitroCorp Academy — baseline de esquema delimitado

Corte de auditoría: 27/12/2026. Proyectos consultados en solo lectura:

- Production: `vitrocorp-ec` (`saxwbaiebvqfltumuqqo`).
- Pilot: `vitrocorp-academy-pilot` (`pbhqkrwqujkpbawclhfs`).

## Estado del trabajo

**Alcance del baseline: definido. Fuentes históricas: recuperadas y versionadas. Baseline SQL reproducible: todavía no cerrado.**

Se recuperaron 14 migraciones Academy y 2 dependencias compartidas desde el ledger de Production y se compararon con las sentencias guardadas: las 16 versiones quedaron verificadas; la migración de seguridad de administrador se sanitizó para no sembrar un UUID de usuario fijo. La carpeta ahora contiene además el gate de progreso (Pilot solamente) y el hardening de visibilidad de cursos.

Este documento identifica los objetos de Academy y sus dependencias. No es una migración ejecutable, no incluye datos de estudiantes ni de pagos y no autoriza `db push`.

### Regla de autoridad

Se toma el catálogo vivo de **Production como referencia inicial de compatibilidad** porque es el destino de lanzamiento y contiene los flujos de pago manual que ya fueron aceptados. Pilot se trata como entorno de validación y como fuente de funcionalidades candidatas; sus objetos adicionales no se incorporan automáticamente.

## 1. Por qué no sirve un dump general de esquemas

En Production existen 57 tablas en `public`; Pilot tiene 15. Production comparte ese esquema con el sistema del laboratorio, ebooks y otros módulos. Los esquemas `public` y `private` no son exclusivos de Academy.

Por tanto, una exportación genérica de `public`/ `private` no es un baseline Academy: incluiría objetos ajenos. El filtro `--schema` del CLI selecciona esquemas completos, no una lista de tablas de producto. El flujo correcto es trabajar con la lista explícita de objetos de este documento y sus dependencias.

La documentación actual de Supabase explica que `db schema declarative generate --remote` exporta objetos del esquema seleccionado; que `sync` compara archivos declarativos contra el historial de migraciones y no contra cambios directos del catálogo; y que los buckets de Storage son filas de datos, no objetos de esquema capturados por el diff. Además, CLI v3 cambió el destino predeterminado de los comandos DB a local: se debe especificar `--remote` cuando corresponda y no ejecutar cambios alojados sin consentimiento.

Referencias:
- [Declarative database schemas](https://supabase.com/docs/guides/local-development/declarative-database-schemas)
- [Diff engines: pg-delta and migra](https://supabase.com/docs/guides/local-development/diff-engines)
- [Migrating to Supabase CLI v3](https://supabase.com/docs/guides/local-development/cli/migrating-to-v3)
- [Breaking change: CLI v3 is local by default](https://supabase.com/changelog/supabase-cli-v3)

## 2. Inventario de objetos Academy presentes en Production

### Tablas públicas

1. `public.courses`
2. `public.course_modules`
3. `public.course_lessons`
4. `public.student_profiles`
5. `public.enrollments`
6. `public.lesson_progress`
7. `public.payment_submissions`
8. `public.lesson_assignments`
9. `public.lesson_assessments`
10. `public.assessment_questions`
11. `public.assessment_answer_keys`
12. `public.assessment_attempts`
13. `public.assignment_submissions`
14. `public.academy_certificates`

Las 14 tablas anteriores tienen RLS habilitado en Production.

### Tablas privadas Academy

- `private.enrollment_admin_actions`: historial de activación, revocación y extensión de matrículas.
- `private.academy_payment_settings`: configuración bancaria privada. La tabla existe en Production y tiene una fila, pero **no aparece en ninguna de las 66 sentencias guardadas en el ledger de Production**. Es una deriva de origen que debe capturarse explícitamente en el baseline.
- `private.academy_payment_settings` tiene RLS habilitado y no concede SELECT directo a `anon` ni a `authenticated`. La app obtiene los datos de una solicitud propia mediante `private.get_bank_transfer_details(uuid)`, función `SECURITY DEFINER` con verificación de `auth.uid()` y estado de pago. El DDL de ambos objetos, sin la fila bancaria, está capturado para revisión en [`supabase/reconciliation/ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql`](reconciliation/ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql). Este artefacto no es una migración versionada ni se ha ejecutado.

No exportar ni versionar el contenido bancario de `academy_payment_settings`. El baseline debe crear la estructura vacía; los valores se provisionan por una operación administrativa separada.

### Funciones y dependencias de seguridad

Dependencias compartidas obligatorias:

- `private.admin_users` (tabla compartida de autorización de administradores).
- `private.is_admin()` (helper usado por políticas y RPC de administración).
- `public.is_current_user_admin()` (comprobación usada por la aplicación).
- Esquemas gestionados por Supabase: `auth` y `storage`.
- Funciones gestionadas usadas por Academy: `auth.uid()`, `storage.foldername()` y `storage.filename()`.
- Extensión `pgcrypto` para generación de identificadores/códigos.

Funciones Academy verificadas en Production, además de las dependencias anteriores:

- \`private.get_bank_transfer_details(uuid)\`
- \`private.admin_manage_enrollment(uuid,text,integer,text)\`
- \`private.admin_list_enrollments()\`
- \`private.admin_list_enrollment_actions()\`
- \`public.create_bank_transfer_payment(uuid)\`
- \`public.attach_bank_transfer_proof(uuid,text,text)\`
- \`public.admin_review_payment_submission(uuid,boolean,text)\`
- \`public.admin_manage_enrollment(uuid,text,integer,text)\`
- \`public.admin_list_enrollments()\`
- \`public.admin_list_enrollment_actions()\`
- \`public.admin_issue_academy_certificate(uuid,uuid,text)\`
- \`public.verify_academy_certificate(text)\`
- \`public.get_bank_transfer_details(uuid)\`

El cotejo exacto del ledger confirmó que no hay sentencias de creación para cuatro RPCs consumidos por \`academy.html\`: \`private.admin_list_enrollments()\`, \`public.admin_list_enrollments()\`, \`private.get_bank_transfer_details(uuid)\` y \`public.get_bank_transfer_details(uuid)\`. Las cuatro definiciones se capturaron desde \`pg_get_functiondef\` de Production en \`ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql\`; se compararon con el catálogo y sus cuerpos coinciden tras normalizar espacios y saltos de línea. También coinciden los atributos SECURITY DEFINER/INVOKER y search_path. El candidato revoca EXECUTE a PUBLIC/anon y concede EXECUTE a authenticated en las cuatro funciones, como en Production. También se verificó el metadato vivo: la lista privada es SECURITY DEFINER con search_path vacío y valida \`auth.uid()\` y \`private.is_admin()\`; los wrappers públicos son SECURITY INVOKER; los cuatro pertenecen a postgres, conceden EXECUTE a authenticated y lo niegan a anon. El RPC bancario privado mantiene search_path \`public, private, auth\` y valida propiedad, método y estado de pago.

El cuerpo de Pilot conserva la misma autorización, pero algunos mensajes de error tienen \`??\` en vez de tildes. No copiar ni sustituir la variante Pilot automáticamente. No se incluyen filas ni datos personales en el candidato.

\`public.verify_academy_certificate(text)\` está expuesta intencionalmente para verificación pública; la implementación actual devuelve el nombre del estudiante enmascarado. Las demás RPC administrativas/de pago revisadas niegan ejecución a \`anon\` y permiten la invocación autenticada con validación interna.

La fila de \`private.admin_users\` que identifica al administrador es dato operativo, no parte del DDL. El SQL histórico \`secure_single_admin_access\` contiene un INSERT con un UUID de usuario concreto. El baseline portátil debe excluir ese INSERT: crear tabla/helper/políticas no debe otorgar automáticamente privilegios de administrador a una cuenta fija.

## 3. Almacenamiento Academy en Production

Buckets actuales, privados:

| Bucket | Tamaño máximo | MIME permitidos |
| --- | ---: | --- |
| `academy-payment-proofs` | 5 MiB | PDF, JPEG, PNG, WEBP |
| `academy-assignment-submissions` | 10 MiB | PDF, JPEG, PNG, WEBP |
| `academy-course-materials` | 50 MiB | PDF, text/markdown, text/plain |

Production tiene 8 políticas relacionadas con Academy en `storage.objects`. Se debe conservar el control por propietario/matrícula/admin y la ruta de carpeta que valida los objetos de cada curso/usuario.

Los buckets son configuración almacenada en `storage.buckets`; no se debe suponer que un diff de esquema los recreará. Versionar su configuración de forma explícita, sin copiar objetos ni archivos de estudiantes.

## 4. Migraciones históricas Academy en Production

Production tiene 15 registros Academy. Esta es la cadena que debe recuperarse desde el ledger y cotejarse con el catálogo antes de declarar el baseline reproducible:

| Versión | Nombre |
| --- | --- |
| `20261120201344` | `create_academy_courses` |
| `20261120201352` | `restrict_course_catalog_permissions` |
| `20261120201503` | `create_student_profiles_and_enrollments` |
| `20261120223354` | `grant_course_write_operations_to_authenticated` |
| `20261121015136` | `create_lesson_progress_with_student_rls` |
| `20261121022104` | `academy_payment_submissions_foundation` |
| `20261121022338` | `secure_bank_transfer_payment_workflow` |
| `20261121033032` | `admin_enrollment_controls_and_audit` |
| `20261121034529` | `admin_enrollment_action_history` |
| `20261121043457` | `academy_assignments_and_assessments` |
| `20261121043823` | `secure_assignment_submission_paths` |
| `20261121063345` | `academy_certificates_and_public_verification` |
| `20261121063409` | `admin_issue_course_completion_certificates` |
| `20261123212908` | `create_private_academy_course_materials_bucket` |
| `20261227230721` | `harden_course_select_policy_require_published_active_enrollment` |

La rama de GitHub incluye `20261227230721` y las fuentes históricas recuperadas. El gate `20261223181241_lesson_progress_publication_gate.sql` sigue formando parte de PR #11 y está aplicado en Pilot, pero no en Production. En esta rama de reconciliación se conserva en `supabase/reconciliation/pilot-only/`, fuera de la cadena ejecutable del baseline Production-compatible.

### Fuentes históricas recuperadas a GitHub — 27/12/2026

Se versionaron en `supabase/migrations/`:

- 14 archivos de migración Academy desde el ledger Production, con comparación exacta del contenido de sus sentencias almacenadas.
- 2 dependencias de seguridad compartida: `secure_single_admin_access` y `add_authenticated_admin_status_check`.
- La migración `secure_single_admin_access` se modificó intencionalmente para eliminar el INSERT de una identidad Auth fija. La membresía administrativa se provisiona aparte, cuando la cuenta exista. No queda UUID de usuario fijo en el archivo.
- La migración global `revoke_client_truncate_on_public_tables` no se incorporó porque afecta permisos de todas las tablas `public`, no solo Academy.

Los 16 archivos recuperados pasaron una comparación de contenido contra las sentencias del ledger; 15 son idénticos y el de seguridad compartida solo difiere en la eliminación documentada del seed administrativo. El SQL no se aplicó a ninguna base.

**Advertencia de promoción:** el gate `20261223181241` está archivado en `supabase/reconciliation/pilot-only/` y excluido de `supabase/migrations/`. No incorporarlo a la cadena Production-compatible. Cualquier promoción futura requiere replay y revisión separados, además de autorización expresa. El baseline sigue sin estar listo para ejecución por los objetos fuera de ledger, overrides y validaciones pendientes.


### Dependencias compartidas del historial

- `20261120223304 secure_single_admin_access`: necesaria para `private.admin_users`, `private.is_admin()` y las políticas de administración. Su inserción de un UUID de usuario específico debe separarse del baseline portable.
- `20261120223316 add_authenticated_admin_status_check`: necesaria para `public.is_current_user_admin()`.
- `20261121071603 revoke_client_truncate_on_public_tables`: endurecimiento global que afecta todas las tablas de `public`, no solo Academy. Mantenerlo en el inventario compartido, fuera de la cadena específica Academy.

No incluir las 6 migraciones temporales de QA, la migración de ebooks ni las 41 migraciones de laboratorio/otros dominios en el baseline de Academy.

## 5. Diferencias Production/Pilot que impiden tratar Pilot como espejo

### Objetos adicionales de Pilot

- `public.academy_virtual_lab_resources`, con trigger de validación, helper y cuatro políticas RLS.
- `course_modules.cover_image_url`.
- `course_lessons.markdown_storage_path`.
- `academy_certificates.revoked_at`, `revoked_by` y `revocation_reason`.
- Bucket público `academy-course-covers` y una política Storage asociada.

`academy_virtual_lab_resources` es una función de **VitroCorp Academy** (catálogo de recursos didácticos), no del sistema de gestión de lotes/formulaciones del laboratorio. Sin embargo, el `academy.html` de PR #11 no consulta esa tabla ni las columnas adicionales de módulo/lección. Por ello se clasifican como extensión Academy de Pilot, pendiente de decidir si se adopta para el lanzamiento inicial; no entran automáticamente en el baseline mínimo.

El código de PR #11 sí consume `courses.cover_image_url`, columna que existe en ambos proyectos.

### Diferencias de funciones

| Función | Production | Pilot | Tratamiento |
| --- | --- | --- | --- |
| `public.is_current_user_admin()` | `anon` no puede ejecutar | `anon` sí puede ejecutar | Corregir la concesión de Pilot para alinearla con el SQL de origen antes de promover. |
| `public.admin_review_payment_submission(...)` | Sin advisory lock por usuario/curso | Incluye advisory lock | Revisar promoción del hardening de concurrencia. No reejecutar el E2E de pago ya cerrado. |
| `public.admin_issue_academy_certificate(...)` | Criterio de 65% en tareas/evaluaciones y lógica de intentos históricos | 70% en tareas, 2/3 en evaluaciones y última entrega | Decisión funcional pendiente; no mezclar versiones sin aprobación del criterio de certificado. |
| `public.admin_revoke_academy_certificate(...)` | No existe | Existe | Depende de adoptar el ciclo de revocación y sus tres columnas. |
| `public.admin_list_payment_submissions()` | No existe | Existe | La copia actual de `academy.html` no la invoca; no es una dependencia mínima probada. |

En ambos proyectos `public.verify_academy_certificate(text)` permite ejecución pública y la definición viva enmascara el nombre del estudiante. **La migración histórica recuperada no enmascara ese nombre** y devuelve `student_name` sin transformación. Al reconstruir el baseline, preservar la versión enmascarada y no restaurar el comportamiento histórico más expositivo. La función `private.get_bank_transfer_details(uuid)` existe en ambos y requiere autenticación/propiedad de la solicitud.

También se confirma el drift de emisión de certificados: el SQL histórico establece `certificate_code` con `gen_random_bytes(6)`, pero los catálogos vivos de Production y Pilot usan actualmente `gen_random_bytes(16)`. Para reproducir el entorno de lanzamiento, el baseline técnico conservará 16 bytes. El RPC histórico `admin_issue_academy_certificate` solo exige matrícula vigente, curso publicado y completar todas las sesiones publicadas. La función viva de Production añade aprobación de todas las tareas/evaluaciones publicadas con umbral del 65% y acepta cualquier entrega calificada que cumpla el umbral; Pilot exige 70% en la última entrega de cada tarea y 2/3 en evaluaciones. Como Production es la referencia de compatibilidad, el baseline inicial reproducirá su función del 65%; cualquier cambio futuro al umbral o a la regla de última entrega será una decisión de política académica separada, no una sustitución silenciosa por la versión de Pilot.

### Diferencias en políticas y Storage

- El gate de progreso de `lesson_progress` está en Pilot: exige curso, módulo y lección publicados, además de matrícula vigente. Production conserva las políticas antiguas sin esas tres comprobaciones de publicación. La migración `20261223181241` debe ser evaluada para promoción controlada; no se marcó como aplicada en Production.
- La política de administración del bucket `academy-course-materials` difiere. En Production limita la ruta a un ID de curso existente; en Pilot la condición es más amplia. Mantener la condición más específica de Production salvo revisión formal.
- `academy-course-materials` tiene 50 MiB y MIME permitidos en Production, frente a 10 MiB y MIME sin restricción configurada en Pilot.
- El bucket `academy-course-covers` solo existe en Pilot; se clasifica como extensión opcional mientras no exista uso confirmado en el código de lanzamiento.

## 6. Criterios para cerrar el baseline ejecutable

1. **Completado:** recuperar/versionar los 14 SQL históricos Academy y las dos dependencias compartidas; eliminar del archivo portable el INSERT de administrador con UUID fijo. Mantener la migración global TRUNCATE fuera del baseline Academy.
2. **Candidato capturado, pendiente de validación:** `supabase/reconciliation/ACADEMY-OUT-OF-LEDGER-CAPTURE-CANDIDATE.sql` contiene el DDL de `private.academy_payment_settings` y `private.get_bank_transfer_details(uuid)` sin datos bancarios. Revisarlo, validarlo localmente y convertirlo en una migración con timestamp usando el flujo CLI aprobado; el candidato no se ha ejecutado.
3. Para reproducir Production, conservar su `admin_issue_academy_certificate` vivo (umbral 65%) y el default vivo de 16 bytes; documentar por separado cualquier cambio futuro de la política de aprobación. No copiar la variante Pilot en el baseline inicial.
4. Definir la promoción de `lesson_progress_publication_gate` a Production, previa revisión y autorización.
5. Alinear la concesión de `public.is_current_user_admin()` en Pilot y revisar el hardening de concurrencia del RPC de aprobación de pagos.
6. Decidir si recursos virtuales, covers de módulos, Markdown por sesión y revocación de certificados son parte del lanzamiento o una segunda fase.
7. Validar la secuencia completa en Restore-Test/local y comprobar que reconstruye el esquema previsto, sin copiar datos de usuarios, pagos, matrículas o certificados.
8. Mantener Storage buckets/policies como configuración explícita y verificar los límites/MIME resultantes.

**No ejecutar todavía `supabase db push`, `migration repair`, ni merge/deploy.** Las fuentes históricas ya están en GitHub, pero el directorio no es aún un baseline ejecutable: faltan los objetos fuera del ledger y resolver las divergencias de funciones/columnas entre Production y Pilot. El documento y su manifiesto son una especificación auditable, no una autorización de replay. Production, Pilot, PR #11 y los datos de negocio permanecen sin cambios por este trabajo.


## 6.1 Tablas de contenido Academy ausentes del ledger — hallazgo 27/12/2026

Un barrido exacto de las 66 filas del ledger de Production confirmó que no existe ninguna sentencia CREATE TABLE para public.course_modules ni public.course_lessons. Ambas tablas sí existen en Production y Pilot. En Production tienen RLS, dos políticas cada una (administración y lectura de contenido publicado por matrícula vigente), una clave primaria, una clave foránea, restricciones de título/formato/duración y un índice de orden. Se extrajo su estructura viva completa en [ACADEMY-CORE-CONTENT-TABLES-CANDIDATE.sql](reconciliation/ACADEMY-CORE-CONTENT-TABLES-CANDIDATE.sql), sin insertar filas.

Las columnas de Production son:
- course_modules: id, course_id, title, description, sort_order, is_published, created_at, updated_at.
- course_lessons: id, module_id, title, description, youtube_video_id, presentation_url, sort_order, duration_minutes, is_published, created_at, updated_at.

Pilot agrega cover_image_url a course_modules y markdown_storage_path a course_lessons. Esas extensiones no se incluyen en la candidata Production-compatible.

La candidata debe ejecutarse en el replay aislado después de migration 20261120223354 y antes de 20261121015136_create_lesson_progress_with_student_rls.sql, que depende de course_lessons. Es un artefacto fuera de migrations/, no validado por replay ni autorizado para Production/Pilot.

## 7. Cotejo de solo lectura de los cuatro pendientes — 27/12/2026

Se reconsultaron Production y Pilot mediante consultas SQL de solo lectura. Ambos proyectos están ACTIVE_HEALTHY y ejecutan PostgreSQL 17. El cotejo no modificó tablas, datos, permisos, migraciones, buckets ni objetos de Storage.

### 7.1 Configuración bancaria fuera del ledger

- private.academy_payment_settings existe en ambos proyectos con las mismas seis columnas, PRIMARY KEY (setting_key), CHECK (setting_key = bank_transfer) y RLS habilitado.
- authenticated tiene USAGE sobre el esquema private, pero no CREATE; anon no tiene CREATE. La tabla no concede privilegios directos a clientes: los grants de tabla visibles pertenecen solo a postgres.
- private.get_bank_transfer_details(uuid) pertenece a postgres, es SECURITY DEFINER, permite EXECUTE a authenticated y lo niega a anon. Comprueba auth.uid(), propiedad de la solicitud, método bank_transfer y estado pending/under_review antes de devolver los datos bancarios.
- El candidato de reconciliation reproduce el DDL y la definición viva de Production, sin exportar la fila bancaria. No está validado por replay en Restore-Test.
- Pilot presenta una diferencia de integridad de texto: sus mensajes de error guardan ?? en lugar de caracteres acentuados (por ejemplo, sesi??n y a??n). La lógica de autorización/datos consultada coincide en lo sustancial, pero la función no tiene hash ni texto idéntico a Production. No sobrescribir Pilot silenciosamente con el candidato de Production; corregir y validar esa codificación por separado.

### 7.2 Certificados: baseline técnico y extensión Pilot

- El default vivo de certificate_code es gen_random_bytes(16) tanto en Production como en Pilot; la migración histórica original decía 6 bytes. Para un replay fiel del entorno de lanzamiento se conserva el default vivo de 16 bytes.
- Los overrides de Production —default 16 bytes, verify_academy_certificate con nombre enmascarado y admin_issue_academy_certificate con el umbral Production del 65%— están capturados en [ACADEMY-CERTIFICATE-PRODUCTION-OVERRIDES-CANDIDATE.sql](reconciliation/ACADEMY-CERTIFICATE-PRODUCTION-OVERRIDES-CANDIDATE.sql). Es un candidato fuera de migrations/, no ejecutado y pendiente de replay local.
- La función de emisión de Production requiere matrícula vigente, curso publicado, completar todas las sesiones publicadas y aprobar tareas/evaluaciones publicadas con al menos 65%. Para tareas acepta una entrega revisada que cumpla el umbral, aunque exista otra posterior.
- Pilot usa 70% para la última entrega de cada tarea y 2/3 para evaluaciones. Production es la referencia técnica del primer baseline; la política de aprobación se registra como criterio funcional que puede revisarse antes de emitir certificados reales.
- verify_academy_certificate(text) está expuesta para verificación pública en ambos proyectos y enmascara cada palabra del nombre del estudiante (inicial + ***). Conservar esta protección; no restaurar la función histórica que exponía el nombre completo.
- Las columnas revoked_at, revoked_by, revocation_reason y admin_revoke_academy_certificate(...) solo existen en Pilot. Se clasifican como extensión de ciclo de vida de certificados, fuera del baseline mínimo compatible con Production.

### 7.3 Progreso y gate de publicación

- Production conserva cuatro políticas RLS de lesson_progress, pero sus políticas INSERT/UPDATE solo comprueban propietario y matrícula activa/vigente; no validan publicación de curso, módulo y lección. No hay trigger de identidad sobre esa tabla.
- Pilot mantiene cuatro políticas, pero las reglas INSERT/UPDATE también exigen curso, módulo y lección publicados. Tiene además academy_lesson_progress_identity_guard como BEFORE UPDATE para proteger id, user_id, lesson_id y created_at.
- Esto confirma que 20261223181241_lesson_progress_publication_gate.sql está aplicado solo en Pilot. En la rama de reconciliación está archivado en `supabase/reconciliation/pilot-only/`, fuera del baseline fiel a Production. La promoción seguirá siendo un hardening separado, posterior a Restore-Test y a autorización explícita para Production.

### 7.4 Storage y políticas

Configuración viva de los buckets principales:

| Bucket | Production | Pilot |
| --- | --- | --- |
| academy-payment-proofs | Privado, 5 MiB, PDF/JPEG/PNG/WEBP | Igual |
| academy-assignment-submissions | Privado, 10 MiB, PDF/JPEG/PNG/WEBP | Igual |
| academy-course-materials | Privado, 50 MiB, PDF/Markdown/texto | Privado, 10 MiB, sin MIME allowlist |

- Production tiene 8 políticas Academy identificadas en storage.objects; Pilot tiene 10.
- La política de administración de academy-course-materials en Production requiere administrador y que el primer segmento de la ruta sea un ID de curso existente. La política de Pilot solo requiere administrador y bucket, sin validar que la ruta corresponda a un curso existente. La condición de Production es la referencia segura.
- Pilot tiene un cuarto bucket academy-course-covers, público, de 5 MiB y solo imágenes; Production no lo tiene. Se considera extensión opcional, no necesaria para el baseline mínimo.
- El baseline debe versionar expresamente los tres buckets privados, sus límites/MIME y las políticas de Production. No copiar objetos ni archivos de usuarios.
- El [snapshot de las ocho políticas](reconciliation/ACADEMY-STORAGE-PRODUCTION-CANDIDATE.sql) es solo evidencia del catálogo y **no se debe ejecutar**: las ocho políticas ya son creadas por las migraciones históricas `20261121022104`, `20261121043457` y `20261123212908`. Siete conservan la lógica histórica revisada; la política `Students upload own payment proofs` tiene una restricción adicional en Production: valida que el segundo segmento de la ruta sea una solicitud del usuario, con método `bank_transfer` y estado `pending`. Ese único delta está aislado en [ACADEMY-STORAGE-POLICY-DELTA-CANDIDATE.sql](reconciliation/ACADEMY-STORAGE-POLICY-DELTA-CANDIDATE.sql). No se ha ejecutado ni probado con replay.
- El [fragmento TOML de buckets](reconciliation/ACADEMY-STORAGE-PRODUCTION-BUCKETS.config.toml) es solo referencia: las tres migraciones históricas ya insertan los buckets. No cargarlo en `supabase/config.toml` mientras se repliquen esas migraciones; la migración de `academy-course-materials` inserta sin `ON CONFLICT` y podría colisionar.

### 7.5 Dependencias compartidas y pagos

- public.is_current_user_admin() tiene el mismo cuerpo lógico en los dos proyectos (select private.is_admin()), pero Production niega EXECUTE a anon; Pilot lo concede a anon y service_role. Para paridad, Pilot debe retirar la concesión adicional a anon antes de promover la aplicación.
- public.admin_review_payment_submission(...) de Production no contiene bloqueo advisory por usuario/curso. Pilot sí serializa aprobaciones con pg_advisory_xact_lock antes de comprobar matrículas activas. Es una mejora de concurrencia candidata; no se repitió el E2E de pago ya cerrado y no se promovió el cambio.
- academy_virtual_lab_resources es una extensión didáctica de Academy exclusiva de Pilot; no es una tabla del sistema de gestión del laboratorio. Se mantiene fuera del baseline mínimo mientras la versión de lanzamiento no la consuma.

### 7.6 Cruce estático con academy.html — 27/12/2026

Se inspeccionó el archivo academy.html de esta rama (blob SHA 2d3edaf9a457a36de79d413424435101adafe161), sin ejecutarlo. Se extrajeron las referencias estáticas:
- 13 nombres de tablas en llamadas .from(): academy_certificates, assessment_attempts, assessment_questions, assignment_submissions, course_lessons, course_modules, courses, enrollments, lesson_assessments, lesson_assignments, lesson_progress, payment_submissions y student_profiles. Además, hay 2 referencias .from() a buckets Storage: academy-assignment-submissions y academy-course-materials.
- 6 RPCs: admin_list_enrollments, admin_review_payment_submission, attach_bank_transfer_proof, create_bank_transfer_payment, get_bank_transfer_details e is_current_user_admin.
- 3 buckets mencionados por su nombre: academy-assignment-submissions, academy-course-materials y academy-payment-proofs.

Los .from() de buckets corresponden a Storage, no a tablas públicas. Todas las tablas/RPCs/buckets consumidos por ese archivo quedan ahora mapeados a migraciones activas o a candidatos fuera del ledger. Las únicas dependencias DDL sin fuente de creación en el ledger que requiere la app son course_modules, course_lessons, academy_payment_settings y los cuatro RPCs capturados. No se encontraron referencias estáticas a academy_virtual_lab_resources, academy-course-covers, markdown_storage_path ni cover_image_url en este archivo.

### 7.7 ACL efectivo de las tablas de contenido — 27/12/2026

La consulta de solo lectura de `pg_class.relacl` y `has_table_privilege` confirmó en Production que `course_modules` y `course_lessons` tienen el mismo patrón efectivo:
- `anon`: sin SELECT/INSERT/UPDATE/DELETE ni TRUNCATE.
- `authenticated`: SELECT/INSERT/UPDATE/DELETE y MAINTAIN; sin TRUNCATE, REFERENCES ni TRIGGER.
- `service_role`: sin CRUD; conserva los privilegios operativos de plataforma, incluido TRUNCATE.

El `pg_default_acl` de Production contiene concesiones de plataforma que pueden incluir TRUNCATE para nuevos objetos, aunque las tablas existentes ya tienen ese permiso retirado a clientes. Por ello, excluir la migración global `revoke_client_truncate_on_public_tables` del baseline no debe dejar las dos tablas reconstruidas expuestas a ese permiso: el candidato ahora aplica revocaciones explícitas y acotadas a `course_modules` y `course_lessons`. También retira REFERENCES/TRIGGER de authenticated para reproducir el ACL observado. No se incorpora ni ejecuta la migración global, que afectaría tablas ajenas a Academy.

Se amplió el validador a **22 controles**. El nuevo control 22 comprueba el ACL efectivo anterior y que `private.academy_payment_settings` no conceda privilegios directos a anon, authenticated ni service_role. La nueva versión se ejecutó mediante SELECT-only contra Production: 21 PASS y 1 FAIL esperado únicamente en el control de ausencia de datos reales; el control 22 de ACL pasó. Esto comprueba sintaxis y ACL vivo, pero no sustituye el replay en una base vacía.

### Resultado y límites

El cotejo está completo a nivel de catálogo, funciones, permisos, políticas RLS y configuración de buckets. Se ha identificado qué versión debe reproducir el baseline fiel a Production y qué diferencias quedan como hardening o extensiones.

El baseline ejecutable aún no está cerrado: el candidato bancario requiere validación de replay en Restore-Test; las migraciones históricas deben ordenarse y validarse en una base vacía; Storage debe empaquetarse como configuración reproducible; y debe validarse que el replay respete políticas y funciones vivas sin datos reales. No ejecutar db push, migration repair, merge, deploy ni cambios en Production como consecuencia de este cotejo.

La documentación actual de Supabase CLI v3 indica que los comandos DB apuntan a local por defecto y requieren --remote para destinos alojados; los cambios alojados piden confirmación. Cualquier futura instrucción debe fijar el destino de forma explícita. Referencias: [CLI v3](https://supabase.com/docs/guides/local-development/cli/migrating-to-v3) y [database migrations](https://supabase.com/docs/guides/local-development/database-migrations).


## 8. Secuencia de replay propuesta — todavía no validada

La secuencia ordenada de 17 migraciones activas y los tres overrides Production-compatible está documentada en [ACADEMY-BASELINE-REPLAY-PLAN.md](ACADEMY-BASELINE-REPLAY-PLAN.md). El documento distingue artefactos ejecutables futuros, snapshots de evidencia, referencias de configuración y el gate de Pilot excluido. No constituye una instrucción para ejecutar el replay.

Estado: secuencia documentada; replay local no ejecutado; baseline todavía NO READY.

El `supabase_db_VitroCorp-Restore-Test` actual conserva evidencia de QA previa (incluida una evaluación revisada y progreso/contenidos existentes); no debe resetearse ni utilizarse como base vacía. La validación requiere una nueva instancia desechable o una copia verificada vacía. El verificador SQL de solo lectura está en [ACADEMY-BASELINE-POST-REPLAY-CHECKS.sql](reconciliation/ACADEMY-BASELINE-POST-REPLAY-CHECKS.sql).
