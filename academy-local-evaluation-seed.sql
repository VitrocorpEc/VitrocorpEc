-- VITROCORP ACADEMY — DATOS QA PARA SUPABASE LOCAL
-- NO ejecutar en Supabase de producción ni en Restore-Test.
-- Requiere marcar previamente SOLO la base local:
-- ALTER DATABASE postgres SET app.vitrocorp_local_test = 'confirmed';
-- Después, refresca Studio/local DB connection y ejecuta este archivo.
-- Cuenta que debe existir por signup local: qa-estudiante@vitrocorp.local
-- Este usuario será estudiante Y administrador únicamente en la instancia local.

DO $$
DECLARE
  v_user_id uuid;
BEGIN
  IF current_setting('app.vitrocorp_local_test', true) IS DISTINCT FROM 'confirmed' THEN
    RAISE EXCEPTION 'Bloqueado: esta base no está marcada como Supabase local de pruebas.';
  END IF;

  SELECT id INTO v_user_id
  FROM auth.users
  WHERE lower(email) = 'qa-estudiante@vitrocorp.local'
  LIMIT 1;

  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Primero crea qa-estudiante@vitrocorp.local desde el formulario de registro LOCAL.';
  END IF;

  -- Cuenta local de QA: permisos docentes solo en este proyecto local.
  INSERT INTO private.admin_users (user_id)
  VALUES (v_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  INSERT INTO public.student_profiles (user_id, full_name)
  VALUES (v_user_id, 'Estudiante QA VitroCorp')
  ON CONFLICT (user_id) DO UPDATE
  SET full_name = EXCLUDED.full_name, updated_at = now();

  -- Bucket privado para entregas de este entorno local.
  INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  VALUES (
    'academy-assignment-submissions',
    'academy-assignment-submissions',
    false,
    10485760,
    ARRAY['application/pdf','image/jpeg','image/png','image/webp']::text[]
  )
  ON CONFLICT (id) DO UPDATE
  SET public = false,
      file_size_limit = EXCLUDED.file_size_limit,
      allowed_mime_types = EXCLUDED.allowed_mime_types;

  -- Curso de prueba aislado: no corresponde a ningún curso comercial real.
  INSERT INTO public.courses
    (id, slug, title, short_description, description, price, currency,
     access_duration_days, allow_renewal, allow_repurchase, status)
  VALUES
    ('71000000-0000-4000-8000-000000000001',
     'qa-local-evaluaciones-no-publicar',
     'QA LOCAL — Deberes y evaluaciones (NO PUBLICAR)',
     'Curso técnico local para comprobar entregas, respuestas y revisión docente.',
     'Registro ficticio exclusivo de la instancia Supabase local. No importar a producción.',
     0, 'USD', 30, false, false, 'published')
  ON CONFLICT (id) DO UPDATE
  SET slug=EXCLUDED.slug, title=EXCLUDED.title,
      short_description=EXCLUDED.short_description, description=EXCLUDED.description,
      price=0, currency='USD', access_duration_days=30,
      allow_renewal=false, allow_repurchase=false, status='published',
      updated_at=now();

  INSERT INTO public.course_modules
    (id, course_id, title, description, sort_order, is_published)
  VALUES
    ('71000000-0000-4000-8000-000000000002',
     '71000000-0000-4000-8000-000000000001',
     'Módulo QA — Aula y evaluación',
     'Módulo temporal para probar el flujo completo de estudiante y docente.',
     1, true)
  ON CONFLICT (id) DO UPDATE
  SET title=EXCLUDED.title, description=EXCLUDED.description,
      sort_order=1, is_published=true, updated_at=now();

  INSERT INTO public.course_lessons
    (id, module_id, title, description, sort_order, duration_minutes, is_published)
  VALUES
    ('71000000-0000-4000-8000-000000000003',
     '71000000-0000-4000-8000-000000000002',
     'Lección QA — Deber 6 y Evaluación 6',
     'Lección de prueba local para verificar envío de archivos, respuestas abiertas, calificación y retroalimentación.',
     1, 20, true)
  ON CONFLICT (id) DO UPDATE
  SET title=EXCLUDED.title, description=EXCLUDED.description,
      sort_order=1, duration_minutes=20, is_published=true, updated_at=now();

  INSERT INTO public.lesson_assignments
    (id, lesson_id, title, instructions, accepted_file_types,
     max_file_size_mb, max_score, rubric, is_published)
  VALUES
    ('71000000-0000-4000-8000-000000000004',
     '71000000-0000-4000-8000-000000000003',
     'Deber QA — Calendario de divulgación de siete días',
     'Adjunta un PDF con un calendario de siete días para TikTok o Instagram. Incluye tema, formato y objetivo del embudo para cada día.',
     ARRAY['application/pdf','image/jpeg','image/png','image/webp']::text[],
     10, 10,
     '[
       {"criterion":"Planificación de los siete días","points":2},
       {"criterion":"Pertinencia de temas para el público objetivo","points":2},
       {"criterion":"Variedad y adecuación de formatos","points":2},
       {"criterion":"Relación con una etapa del embudo","points":2},
       {"criterion":"Coherencia estratégica y presentación","points":2}
     ]'::jsonb,
     true)
  ON CONFLICT (id) DO UPDATE
  SET title=EXCLUDED.title, instructions=EXCLUDED.instructions,
      accepted_file_types=EXCLUDED.accepted_file_types,
      max_file_size_mb=10, max_score=10, rubric=EXCLUDED.rubric,
      is_published=true, updated_at=now();

  INSERT INTO public.lesson_assessments
    (id, lesson_id, title, instructions, max_score, is_published)
  VALUES
    ('71000000-0000-4000-8000-000000000005',
     '71000000-0000-4000-8000-000000000003',
     'Evaluación QA — Divulgación y negocio',
     'Responde las tres preguntas. Cada respuesta vale 1 punto.',
     3, true)
  ON CONFLICT (id) DO UPDATE
  SET title=EXCLUDED.title, instructions=EXCLUDED.instructions,
      max_score=3, is_published=true, updated_at=now();

  INSERT INTO public.assessment_questions
    (id, assessment_id, prompt, question_type, options, points, sort_order)
  VALUES
    ('71000000-0000-4000-8000-000000000006',
     '71000000-0000-4000-8000-000000000005',
     'Menciona los cuatro pasos del embudo de comunicación y ventas propuesto en clase.',
     'open_text', NULL, 1, 1),
    ('71000000-0000-4000-8000-000000000007',
     '71000000-0000-4000-8000-000000000005',
     'Menciona al menos dos elementos que pueden ayudar a convertir a un seguidor en cliente.',
     'open_text', NULL, 1, 2),
    ('71000000-0000-4000-8000-000000000008',
     '71000000-0000-4000-8000-000000000005',
     '¿Qué métricas conviene observar en la etapa de atención de una estrategia en redes sociales?',
     'open_text', NULL, 1, 3)
  ON CONFLICT (id) DO UPDATE
  SET prompt=EXCLUDED.prompt, question_type='open_text', options=NULL,
      points=1, sort_order=EXCLUDED.sort_order;

  INSERT INTO public.assessment_answer_keys (question_id, expected_answer, teacher_notes)
  VALUES
    ('71000000-0000-4000-8000-000000000006',
     'Atrae, educa, convierte y fideliza.',
     'Aceptar sinónimos si las cuatro etapas mantienen el sentido.'),
    ('71000000-0000-4000-8000-000000000007',
     'Confianza y prueba social; oferta clara y pertinente; evidencia del beneficio; facilidad para comprar o solicitar información. Se esperan al menos dos elementos.',
     'La respuesta debe mencionar al menos dos elementos concretos.'),
    ('71000000-0000-4000-8000-000000000008',
     'Alcance e impresiones o visualizaciones, retención, tiempo de reproducción y porcentaje de visualización.',
     'La métrica adecuada depende del formato y el objetivo.')
  ON CONFLICT (question_id) DO UPDATE
  SET expected_answer=EXCLUDED.expected_answer, teacher_notes=EXCLUDED.teacher_notes,
      updated_at=now();

  INSERT INTO public.enrollments
    (id, user_id, course_id, status, purchase_type, starts_at, expires_at, payment_reference)
  VALUES
    ('71000000-0000-4000-8000-000000000009',
     v_user_id,
     '71000000-0000-4000-8000-000000000001',
     'active', 'complimentary', now()-interval '1 minute',
     now()+interval '30 days', 'LOCAL-QA-ONLY')
  ON CONFLICT (id) DO UPDATE
  SET user_id=EXCLUDED.user_id, course_id=EXCLUDED.course_id,
      status='active', purchase_type='complimentary',
      starts_at=EXCLUDED.starts_at, expires_at=EXCLUDED.expires_at,
      payment_reference='LOCAL-QA-ONLY', updated_at=now();
END
$$;
