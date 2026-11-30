# VitroCorp Academy — prueba local de finalización verificada de lecciones

## Objetivo

Una sesión no se puede marcar como completada solo con pulsar un botón. La base de datos exige que la lección esté publicada, que el estudiante tenga una matrícula vigente y que todas las actividades y evaluaciones publicadas de esa lección estén revisadas y aprobadas con al menos el 65 %.

La comprobación se realiza en PostgreSQL mediante un trigger. Esto también bloquea intentos de saltarse la interfaz enviando escrituras directas desde el navegador.

## Separación de entornos

- Rama: `academy/verified-lesson-progress-qa-2026-11-30`
- La vista previa de Vercel permanece en solo lectura.
- Las escrituras solo se habilitan desde una página servida en `localhost` o `127.0.0.1`, apuntando al Supabase local aislado `http://127.0.0.1:20773`.
- No ejecutar el SQL incluido en Supabase remoto, producción ni Restore-Test.
- No publicar cursos comerciales ni modificar matrículas reales.

## Regla académica adoptada

1. La lección, su módulo y el curso deben estar publicados.
2. El estudiante debe tener una matrícula activa, dentro de sus fechas.
3. La lección debe tener al menos una actividad o evaluación publicada.
4. Si hay una o varias actividades publicadas, todas deben tener entrega revisada y aprobada (>= 65 %).
5. Si hay una o varias evaluaciones publicadas, todas deben tener intento revisado y aprobado (>= 65 %).
6. Si la lección no tiene actividad ni evaluación publicada, no se permite completarla. El docente debe configurar un requisito verificable.

Esta regla es coherente con el requisito de emisión de certificados, que ya vuelve a comprobar las actividades y evaluaciones publicadas del curso.

## Preparación local

1. Descarga el ZIP de esta rama y descomprímelo en una carpeta nueva. No sobrescribas la copia anterior ni la rama de producción.
2. Confirma que el stack local aislado está activo: Studio en `http://127.0.0.1:21388` y API en `http://127.0.0.1:20773`.
3. En la copia local, configura `academy-local-config.js` con la clave publishable del stack local. No uses una clave secreta ni `service_role`, y no subas la clave a GitHub.
4. Sirve la carpeta desde localhost.
5. Si todavía no lo hiciste, ejecuta primero `academy-local-evaluation-seed.sql` en el Studio LOCAL. Ese fixture crea el curso QA, su deber y su evaluación.
6. Desde el formulario de registro de la Academia LOCAL, crea una segunda cuenta:
   - Correo: `qa-estudiante-progreso@vitrocorp.local`
   - Contraseña: una contraseña temporal nueva que guardes localmente; no la compartas.
   - No concedas a esta cuenta ningún rol administrativo.
7. Abre `academy-verified-lesson-progress-local.sql` y ejecútalo en el SQL Editor del Studio LOCAL. El script comprueba el marcador de entorno, rechaza una cuenta con rol administrativo, matricula al nuevo estudiante en el curso ficticio y crea el trigger de validación.
8. Inicia sesión como `qa-estudiante-progreso@vitrocorp.local` y abre el curso QA.

## Prueba negativa

Antes de entregar o aprobar cualquier actividad/evaluación, pulsa **Solicitar finalización de sesión**.

Resultado esperado:
- La operación es rechazada por la base de datos.
- El mensaje indica que la actividad o evaluación debe revisarse y aprobarse.
- El progreso permanece sin completar.

## Prueba positiva

1. Con la cuenta estudiante, envía el deber y completa la evaluación.
2. Cierra sesión.
3. Inicia sesión con `qa-estudiante@vitrocorp.local`, la cuenta de QA que tiene permisos administrativos SOLO en el Supabase local.
4. Revisa el deber y la evaluación y asigna notas de al menos el 65 % (por ejemplo, 10/10 y 3/3).
5. Cierra sesión y vuelve a entrar con `qa-estudiante-progreso@vitrocorp.local`.
6. Refresca la página, abre la misma lección y pulsa **Solicitar finalización de sesión**.

Resultado esperado:
- La sesión queda completada.
- El progreso pasa a 100 % para el curso de una sola lección.
- El registro aparece en `public.lesson_progress` con `completed_at` no nulo.

## Consulta de verificación (Studio LOCAL)

```sql
select
  p.user_id,
  u.email,
  p.lesson_id,
  p.completed_at
from public.lesson_progress p
join auth.users u on u.id = p.user_id
where lower(u.email) = 'qa-estudiante-progreso@vitrocorp.local';
```

## Reglas de seguridad adicionales

- No probar con `estudiante-prueba@vitrocorp.local` si tiene rol administrativo.
- No cambiar políticas RLS para hacer pasar la prueba.
- No modificar manualmente `completed_at` para simular un resultado.
- El trigger vuelve a validar la matrícula y las calificaciones cuando el estudiante registra la finalización.
- La emisión de certificados conserva sus controles independientes: todas las actividades y evaluaciones publicadas del curso deben seguir aprobadas.

## Alcance

Esta rama contiene código de interfaz y SQL para pruebas locales. El script no se ha ejecutado en el Supabase remoto. La verificación debe completarse en el stack local antes de considerar la corrección apta para despliegue.
