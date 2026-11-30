# VitroCorp Academy — prueba local de deberes y evaluaciones

Esta rama añade el flujo de envío de actividades y revisión docente. **No se debe usar para habilitar escrituras contra el proyecto Supabase real.**

## Separación de entornos

- Rama: `academy/evaluation-flow-local-2026-11-30`
- El despliegue de Vercel es solo una previsualización. Como no corre en `localhost`, permanece en modo de solo lectura y no puede guardar deberes, respuestas ni calificaciones.
- La interfaz solo habilita escrituras si se ejecuta desde `localhost` o `127.0.0.1` y `academy-local-config.js` apunta exactamente a `http://127.0.0.1:20773` (o `http://localhost:20773`) con una clave publishable local.
- No usar la secret key ni la service_role key en el navegador.

## Archivos incluidos

- `academy.html`: formularios de entrega y evaluación; cola docente y guardado de calificaciones.
- `academy-local-config.js`: plantilla local; el marcador de clave debe reemplazarse únicamente en la copia local no versionada.
- `academy-local-evaluation-seed.sql`: fixture local con cuenta de prueba, matrícula temporal, curso de QA, deber, rúbrica, evaluación y claves de respuesta.

## Preparación local (sin tocar la instancia remota)

1. Descarga esta rama como ZIP desde GitHub y descomprímela en una carpeta nueva. No reemplaces el HTML canónico ni copies el archivo sobre la rama de producción.
2. Confirma que el Supabase local independiente está activo. Su Studio debe abrir en `http://127.0.0.1:21388` y su API en `http://127.0.0.1:20773`. **No uses el Studio del proyecto remoto ni Restore-Test.**
3. En la copia local, abre `academy-local-config.js` y sustituye `REEMPLAZAR_CON_LA_PUBLISHABLE_KEY_LOCAL` por la clave **publishable** que corresponde al stack local. No guardes esa clave en GitHub ni la compartas en el chat.
4. Sirve la carpeta local mediante un servidor estático enlazado a localhost. Por ejemplo, si ya tienes la extensión Live Server en VS Code, abre la carpeta y pulsa **Go Live**. No abras `academy.html` mediante `file://`.
5. En la página local, registra la cuenta temporal `qa-estudiante@vitrocorp.local`. Usa una contraseña temporal que no reutilices en otros servicios. No envíes esa contraseña a nadie.
6. En el **Studio local** (`http://127.0.0.1:21388`), abre SQL Editor y ejecuta solo esta instrucción de marcado de entorno:

```sql
ALTER DATABASE postgres SET app.vitrocorp_local_test = 'confirmed';
```

7. Abre una conexión nueva o refresca el SQL Editor del Studio local. Luego abre `academy-local-evaluation-seed.sql` desde esta misma rama, copia su contenido y ejecútalo en el SQL Editor **local**. El bloque DO aborta si no encuentra el marcador local o si no existe primero la cuenta temporal.
8. Vuelve a la Academia servida en localhost, inicia sesión como `qa-estudiante@vitrocorp.local` y comprueba que aparece el curso **QA LOCAL — Deberes y evaluaciones (NO PUBLICAR)**.
9. Como estudiante, abre la lección QA, adjunta un PDF de prueba menor de 10 MB, escribe el comentario opcional y envía el deber. Completa las tres respuestas de la evaluación y envíala.
10. Sin cerrar la cuenta, comprueba el panel docente que aparece para la cuenta QA local. Revisa el archivo y las respuestas, guarda una calificación dentro de los límites y una retroalimentación.
11. Vuelve a la vista estudiante o refresca el panel y verifica que aparecen el estado revisado, la nota y la retroalimentación.

## Resultado esperado

- Un objeto en el bucket privado `academy-assignment-submissions`, dentro de la carpeta del usuario QA y del identificador del deber.
- Un registro `assignment_submissions` con estado inicial `submitted`, que luego pasa a `reviewed`.
- Un registro `assessment_attempts` con las tres respuestas, que luego pasa a `reviewed`.
- La nota y retroalimentación aparecen en la vista de estudiante.
- No se crean ni actualizan matrículas, cursos, entregas ni evaluaciones en el proyecto remoto.

## Límites

- No pulses Activar en las matrículas del proyecto real.
- No publiques cursos reales.
- No ejecutes el SQL de QA en producción ni en Restore-Test.
- No cambies políticas RLS para “hacer que funcione”: las políticas actuales deben seguir comprobando identidad, publicación y matrícula activa.
- Si la página local muestra un error de conexión, detén la prueba. No cambies la URL del proyecto para apuntar a Supabase remoto.
- Este procedimiento es una prueba funcional local, no una certificación ni un pentest.
