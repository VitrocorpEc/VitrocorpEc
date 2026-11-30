# VitroCorp Academy — auditoría de finalización
Fecha: 2026-11-30

## Alcance y límites
Revisión estática de la rama `academy/verified-lesson-progress-qa-2026-11-30`, principalmente `academy.html`, `academy-verified-lesson-progress-local.sql`, `academy-local-evaluation-seed.sql` y sus guías de prueba. No se modificó Supabase, no se desplegó, no se hizo merge y no se escribieron datos de producción.

La rama está 31 commits por delante de `main`, sin commits detrás. `academy.html` aparece como archivo añadido en esta rama; todavía no forma parte de `main`. Antes de cualquier lanzamiento hay que decidir cómo se integra y cuál proyecto de Vercel lo despliega.

## Estado comprobado

### Código presente y pruebas locales reportadas
- Autenticación y recuperación de contraseña.
- Panel de estudiante y panel administrativo con detección de rol mediante `is_current_user_admin`.
- Catálogo, edición de cursos, creación de módulos y lecciones.
- Acceso del alumno condicionado a matrícula vigente.
- Material complementario privado y descarga de entregas mediante enlaces firmados.
- Envío de PDF, envío de respuestas abiertas y revisión docente con nota y retroalimentación.
- Consulta, impresión y verificación pública de certificados ya emitidos.
- Control de progreso con trigger PostgreSQL en el script local de QA.

Las pruebas locales anteriores reportaron recuperación de contraseña, acceso a materiales privados, entrega de deberes, revisión docente y finalización de una sesión después de las aprobaciones requeridas. Estas pruebas no equivalen a certificación formal ni autorizan a desplegar el trigger local en producción.

## Bloqueadores de lanzamiento

### P0 — La rama actual es de solo lectura cuando se sirve en un dominio
En `academy.html` (aprox. líneas 440–514), `ACADEMY_PREVIEW_READ_ONLY` se calcula como verdadero fuera de localhost con el Supabase local aislado. En ese estado se bloquean escrituras, registro, cambios de cuenta y otras acciones. Es correcto para una preview, pero impide operar la academia al publicarla tal cual. La versión comercial necesita una configuración de producción explícita, separada de QA, y nunca debe eliminarse este control mediante un simple cambio que conecte accidentalmente la web a la base real.

### P0 — El proceso de compra e inscripción no está conectado
- El catálogo muestra que pago e inscripción estarán disponibles próximamente (`loadPublicCatalog`, aprox. línea 620).
- El botón de solicitar inscripción queda siempre deshabilitado (`renderDashboard`, aprox. líneas 1120–1128).
- El alumno solo puede consultar pagos existentes; la página no inicia la solicitud ni adjunta un comprobante.
- La administración solo consulta comprobantes y muestra que aprobar/rechazar está desactivado (`loadAdminPayments`, aprox. líneas 808–819).

El siguiente trabajo debe conectar la interfaz con las funciones de pago bancario ya evaluadas en el backend, verificar sus contratos reales y probar el ciclo completo en un entorno aislado: solicitud, comprobante, revisión, matrícula, vigencia, renovación y nueva compra. No inventar nombres de RPC ni cambiar políticas para hacer pasar el flujo.

### P0 — Las acciones de matrícula están deshabilitadas
La lista y los filtros de matrículas están conectados, pero activar, ampliar y revocar generan botones deshabilitados (`renderAdminEnrollments`, aprox. líneas 860–866). Hay que conectar las operaciones administrativas existentes, con auditoría de quién ejecutó cada cambio y motivo.

### P0 — La emisión de certificados está bloqueada
La consulta y verificación de certificados ya están conectadas, pero el formulario de emisión solo muestra «Emisión bloqueada» y la revocación está deshabilitada (`loadAdminCertificates` y `adminCertificateForm`, aprox. líneas 801–805 y 1057–1058). Hay que integrar la emisión con la función administrativa existente y probar elegibilidad, unicidad del código, impresión, verificación y revocación.

### P0 — El control de progreso está en un script de prueba local
`academy-verified-lesson-progress-local.sql` crea el trigger que exige matrícula vigente y que todas las actividades/evaluaciones publicadas estén revisadas y aprobadas con al menos 65%. El propio archivo prohíbe ejecutarlo en remoto, producción o Restore-Test. Antes del lanzamiento hay que convertir el diseño validado en una migración revisada, ensayarla en staging y hacer una prueba de restauración. No copiar el SQL local directamente a producción.

## Correcciones importantes de producto y trazabilidad

### P1 — No existe historial de entregas ya calificadas en el panel
`loadAdminReviewQueue` consulta únicamente filas con estado `submitted`. Al guardar la revisión, el estado pasa a `reviewed` y el registro desaparece de la cola. Por eso un deber ya calificado no aparece en «Deberes pendientes». Añadir una sección de historial con filtros por estudiante, curso, actividad, fecha y estado, en modo lectura para revisiones ya guardadas.

### Nota sobre la prueba de evaluación (aclaración del usuario)
Las respuestas `qQ`, `Q` y `Q` fueron introducidas deliberadamente como marcadores rápidos para acelerar la prueba del flujo. No se consideran un error del usuario ni un fallo de guardado. La prueba demuestra que el docente puede registrar una nota y retroalimentación, el estudiante puede consultar el resultado y el trigger permite completar la sesión cuando las actividades aparecen aprobadas. El sistema de preguntas abiertas utiliza calificación docente manual; las claves y notas docentes sirven de referencia y no existe corrección automática del texto. Esto es una decisión de producto que debe documentarse: para respuestas abiertas, la aprobación académica depende del docente; no se debe inferir que el sistema evalúa semánticamente la respuesta.

### P1 — Los avisos muestran denominador incorrecto
En `loadStudentNotifications` (aprox. líneas 701–712), la consulta de `assessment_attempts` no incluye `lesson_assessments.max_score`, aunque el render intenta mostrarlo; por eso aparece `3/—`. Para deberes se usa un denominador fijo de 10. Incluir `max_score` en las relaciones consultadas y mostrar el denominador real de cada actividad.

### P1 — El cálculo general de progreso debe filtrar al usuario actual
En `loadDashboardCourseProgress` (aprox. líneas 660–700), se consulta `lesson_progress` por ID de lección, pero no se añade explícitamente `.eq('user_id', user.id)`. La política RLS debe seguir siendo la barrera de seguridad; aun así, el cálculo de la interfaz debe filtrar también por el usuario actual para no mezclar progreso si una sesión administrativa puede leer filas de varios estudiantes.

### P2 — Contenido ligado a IDs y rutas estáticas
Los materiales y lecturas de vista previa se asignan mediante IDs de cursos/lecciones codificados en el HTML (aprox. líneas 1160–1180 y 1240 en adelante). Para escalar cursos, se necesita que el contenido y las rutas privadas se gestionen desde datos del curso, sin editar el HTML por cada nuevo curso. El módulo de contenido actual permite crear módulos y lecciones, pero la carga de material privado no está resuelta desde ese flujo.

## Verificación adicional del backend de pagos y automatizaciones (solo lectura)

En la revisión de metadatos y definiciones de funciones del proyecto Supabase remoto (sin escrituras ni cambios) se confirmó que ya existen estas operaciones:

- `create_bank_transfer_payment(p_course_id)`: crea una solicitud pendiente con el precio y moneda actuales del curso; evita solicitudes duplicadas y matrícula activa concurrente.
- `get_bank_transfer_details(p_payment_id)`: entrega los datos bancarios solo al titular de la solicitud.
- `attach_bank_transfer_proof(p_payment_id, p_proof_path, p_payment_reference)`: valida que el archivo pertenece al usuario y a la solicitud y pasa el pago a revisión.
- `admin_review_payment_submission(p_payment_id, p_approve, p_rejection_reason)`: valida el comprobante y el importe; al aprobar, crea automáticamente la matrícula activa con la duración del curso. Al rechazar, registra el motivo.
- `admin_manage_enrollment(p_enrollment_id, p_action, p_days, p_reason)`: existe como RPC público autenticado; administra activación, ampliación y revocación, y guarda historial.
- `admin_issue_academy_certificate(p_user_id, p_course_id, p_student_name)`: valida matrícula, publicación, progreso y actividades/evaluaciones aprobadas antes de emitir.
- `verify_academy_certificate(p_code)`: permite verificar un código.

También se verificó sin leer ni revelar números de cuenta que el bucket privado de comprobantes existe y que la configuración de transferencia bancaria está completa. Por tanto, el bloqueo inmediato es la integración de interfaz, no la ausencia del backend de pagos.

### Prioridad recomendada
Implementar primero el ciclo de pago bancario en la rama aislada de QA: botón de inscripción → crear solicitud → mostrar datos bancarios al titular → subir comprobante a ruta del usuario/solicitud → adjuntar comprobante → revisión administrativa con aprobar/rechazar → matrícula creada automáticamente al aprobar. La verificación de depósito sigue siendo manual mientras se use transferencia bancaria; la matrícula posterior sí es automática. Una pasarela de pago con confirmación por webhook sería una fase posterior, no debe improvisarse antes de cerrar este ciclo.

Después conectar en la interfaz las RPC de gestión de matrículas y emisión de certificados que ya existen. No se ha ejecutado ninguna de estas funciones de escritura en el proyecto remoto durante esta revisión.

## Implementación inicial de interfaz — flujo de transferencia bancaria (pendiente de prueba local)

Se añadió a `academy.html` en esta rama QA una primera integración de interfaz para las funciones existentes:

- Botón de inscripción para cursos con precio mayor que cero, conectado a `create_bank_transfer_payment`.
- Visualización de datos bancarios de la solicitud mediante `get_bank_transfer_details`.
- Formulario de comprobante que acepta PDF/JPG/PNG/WEBP hasta 5 MB, carga al bucket privado `academy-payment-proofs` en la ruta `user_id/payment_id/filename` y llama a `attach_bank_transfer_proof`.
- Panel administrativo con enlace temporal al comprobante y botones de aprobar/rechazar mediante `admin_review_payment_submission`; al aprobar, el backend crea la matrícula.
- Las acciones se mantienen deshabilitadas fuera del Supabase local aislado por el guardado de solo lectura ya existente.

Esta es una modificación de código en la rama QA solamente. Aún no se ha descargado ni ejecutado en el navegador local, y no se ha realizado una compra de prueba, carga de comprobante ni aprobación. Se debe validar el flujo de extremo a extremo en el stack local antes de considerarlo completado. Los cursos gratuitos siguen sin flujo de autoservicio y requieren una decisión de producto/operación.

## Orden recomendado para terminar con el menor retrabajo

1. Crear una rama de candidato de lanzamiento separada de QA y definir configuración de producción/staging sin reutilizar la clave local.
2. Conectar compra y pagos bancarios existentes; después conectar aprobación/rechazo y creación automática de matrícula.
3. Habilitar activar/ampliar/revocar matrículas con auditoría.
4. Conectar emisión y revocación de certificados a las operaciones backend existentes.
5. Incorporar historial de entregas calificadas y corregir la presentación de notas y progreso.
6. Convertir el trigger local de progreso en migración de producción solo después de ensayarlo en staging y validar RLS, funciones y Storage.
7. Ejecutar una matriz final de pruebas: registro, acceso, compra, pago rechazado/aprobado, matrícula, expiración, renovación, lecciones, actividad insuficiente, actividad aprobada, certificado, revocación, acceso a materiales y restauración.
8. Revisar configuración de Auth, dominios de redirección, protección contra contraseñas filtradas, RLS, Storage y permisos administrativos antes de publicar.

## Punto de recuperación
El respaldo local del usuario se identifica como `C:\\VitroCorp-Backup\\QA-2026-11-30` e incluye código, dumps SQL, Storage y manifiesto SHA-256. Está exportado, pero todavía no se ha validado mediante una restauración completa.
