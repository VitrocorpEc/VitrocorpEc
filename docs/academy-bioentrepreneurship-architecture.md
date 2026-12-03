# VitroCorp Academy — Arquitectura de ecosistema y Bioemprendimiento Lab

**Estado:** especificación de la primera entrega de preview  
**Fecha:** 2026-12-02  
**Alcance:** experiencia de bioemprendimiento, sin cambios de producción ni de base de datos.

## 1. Objetivo

Evolucionar VitroCorp Academy hacia un ecosistema de aprendizaje, experimentación, innovación y emprendimiento biotecnológico. La primera prioridad es Bioemprendimiento: ayudar al estudiante a transformar conocimientos científicos en una oportunidad de negocio validable y económicamente analizada.

## 2. Capacidades existentes que se conservan

La revisión de `academy.html` en la rama base identificó:
- Autenticación Supabase y perfiles de estudiantes.
- Catálogo de cursos y matrículas.
- Cursos organizados en módulos y lecciones.
- Videos y presentaciones.
- Panel de estudiante, progreso y avisos.
- Actividades, evaluaciones y revisión docente.
- Pagos, certificados y panel administrativo.

Estos módulos siguen siendo la fuente de verdad. Bioemprendimiento Lab no crea usuarios, cursos, matrículas, evaluaciones ni certificados paralelos.

## 3. Arquitectura funcional

### Capa académica existente
- Cursos, módulos, lecciones, recursos y evaluaciones.
- Se mantienen los cursos de Bioemprendimiento y Cáñamo industrial como cursos separados.
- Los recursos externos se asignan a su curso y sesión correspondiente.

### Nueva experiencia: Bioemprendimiento Lab
1. **Idea Builder:** problema, cliente, solución y diferenciación.
2. **Market Validation:** hipótesis, método de validación, evidencia y alternativas.
3. **Bioeconomics Simulator:** ingresos, costos variables, costos fijos, margen de contribución, punto de equilibrio, ventas de equilibrio, capacidad y recuperación simple de inversión.
4. **Business Model:** canal, modelo de ingresos y primer cliente objetivo.
5. **Startup Pitch Builder:** resumen estructurado a partir de los datos ingresados.

### Portafolio de innovación (fase posterior)
- Proyectos guardados por estudiante.
- Versiones y evidencias.
- Entregables y retroalimentación docente.
- Presentación de proyectos y oportunidades de vinculación.

## 4. Arquitectura técnica de preview

- Integración visual desde el panel autenticado de estudiante.
- Página independiente `bioemprendimiento-lab.html` para encapsular la nueva experiencia y evitar reescribir el aula existente.
- JavaScript nativo para los cálculos; sin API de IA ni dependencias pagadas.
- La autenticación reutiliza el cliente Supabase y la sesión existente de Academy.
- La primera versión no realiza INSERT, UPDATE, DELETE, RPC ni Storage en Supabase.
- Exportación local del proyecto a JSON y del resumen de pitch a TXT.
- La página muestra una advertencia clara: los datos no persisten en servidor y deben exportarse.
- No se debe habilitar persistencia en navegador compartido como sustituto de un portafolio autenticado.

## 5. Modelo de datos futuro — propuesta, no implementada

Cuando se apruebe persistencia, diseñar y validar con el esquema real antes de migrar:

### `entrepreneurial_projects`
- `id` UUID PK
- `owner_id` UUID NOT NULL → auth.users
- `course_id` UUID NULL → courses
- `title` TEXT NOT NULL
- `sector` TEXT NULL
- `stage` TEXT NOT NULL
- `project_data` JSONB NOT NULL
- `created_at`, `updated_at` TIMESTAMPTZ

### `entrepreneurial_project_artifacts`
- `id` UUID PK
- `project_id` UUID NOT NULL
- `owner_id` UUID NOT NULL
- `artifact_type` TEXT NOT NULL
- `file_path` TEXT NULL
- `content` JSONB/TEXT NULL
- `created_at` TIMESTAMPTZ

### Reglas de seguridad propuestas
- RLS habilitado y obligatorio.
- El estudiante solo puede leer y modificar proyectos propios.
- Docentes/admins acceden según roles y asignación académica explícita.
- Validar ownership y curso en servidor; no confiar en el cliente.
- No almacenar secretos ni credenciales en el navegador.
- No permitir que un proyecto modifique matrículas, pagos, calificaciones o certificados.

No crear estas tablas ni políticas en esta fase.

## 6. Criterios de aceptación

- La entrada al laboratorio aparece solo en el panel de estudiante autenticado.
- La página vuelve a solicitar inicio de sesión si no existe sesión válida.
- Los campos se pueden editar y los indicadores se recalculan.
- El punto de equilibrio se calcula solo si el precio supera el costo variable.
- Se advierte si el punto de equilibrio supera la capacidad declarada.
- El pitch se genera con los datos ingresados.
- JSON y TXT se descargan sin enviar datos al servidor.
- No se realizan escrituras a Supabase.
- No se alteran las funcionalidades existentes de Academy.
- La revisión se realiza en Vercel Preview; no se fusiona ni despliega a producción.

## 7. Pruebas manuales requeridas

1. Abrir preview sin sesión: debe ofrecer volver a Academy para iniciar sesión.
2. Iniciar sesión con cuenta de prueba autorizada.
3. Abrir Bioemprendimiento Lab desde el dashboard.
4. Cambiar precio, costo variable, costos fijos y unidades.
5. Verificar margen, resultado operativo y punto de equilibrio.
6. Probar precio menor o igual al costo variable.
7. Probar punto de equilibrio superior a capacidad.
8. Completar el canvas y generar el pitch.
9. Exportar JSON y TXT y comprobar sus contenidos.
10. Revisar Network: no debe haber INSERT/UPDATE/DELETE/RPC/Storage desde el laboratorio.
11. Verificar que cursos, progreso, pagos, evaluaciones y certificados sigan accesibles.

## 8. Fuera de alcance

- Migraciones o modificaciones Supabase.
- Persistencia de proyectos.
- IA generativa o APIs pagadas.
- Integración de pagos.
- Cambios de certificados, matrículas o evaluaciones.
- Merge a main o despliegue de producción.
