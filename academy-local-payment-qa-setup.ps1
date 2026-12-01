$ErrorActionPreference = 'Stop'

# VitroCorp Academy — preparar curso aislado para QA de pagos.
# Solo usa Supabase LOCAL. Nunca usa --linked ni --remote.
$workdir = 'C:\Users\JAVIER\VitroCorp-Supabase-Academy-Stack-20261130'
$sqlFile = Join-Path $env:TEMP 'vitrocorp-academy-payment-qa-seed.sql'

Write-Host 'VitroCorp Academy | Preparación de prueba de pagos' -ForegroundColor Cyan

if (-not (Test-Path (Join-Path $workdir 'supabase\config.toml'))) {
    throw "No se encontró supabase\config.toml en: $workdir. No se ejecutó ningún SQL."
}

$cli = Get-Command 'supabase.cmd' -ErrorAction Stop
$versionText = (& $cli.Source --version 2>&1 | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw "No se pudo comprobar Supabase CLI: $versionText" }
if ($versionText -match '(\d+)\.(\d+)\.(\d+)') {
    $version = [version]("$($Matches[1]).$($Matches[2]).$($Matches[3])")
    if ($version -lt [version]'2.79.0') {
        throw "Supabase CLI $version no incluye el comando db query requerido. Actualiza la CLI antes de continuar."
    }
} else {
    throw "No se pudo interpretar la versión de Supabase CLI: $versionText"
}
Write-Host "CLI detectada: $versionText"

$apiCheck = Test-NetConnection -ComputerName '127.0.0.1' -Port 20773 -WarningAction SilentlyContinue
$dbCheck = Test-NetConnection -ComputerName '127.0.0.1' -Port 23029 -WarningAction SilentlyContinue
if (-not $apiCheck.TcpTestSucceeded -or -not $dbCheck.TcpTestSucceeded) {
    throw 'El API local (20773) o PostgreSQL local (23029) no responde. No se ejecutó ningún SQL.'
}

$status = & $cli.Source --workdir $workdir status 2>&1
if ($LASTEXITCODE -ne 0) {
    throw ("Supabase CLI no confirmó el stack de este proyecto: " + ($status | Out-String))
}
Write-Host 'Stack Supabase local detectado. Se usará explícitamente --local.'

$sql = @'
DO $qa$
DECLARE
  v_student_id uuid;
  v_admin_id uuid;
  v_has_bank_settings boolean;
BEGIN
  IF current_setting('app.vitrocorp_local_test', true) IS DISTINCT FROM 'confirmed' THEN
    RAISE EXCEPTION 'BLOQUEADO: esta base no tiene el marcador app.vitrocorp_local_test = confirmed. No se creó el curso.';
  END IF;

  IF to_regclass('public.courses') IS NULL
     OR to_regclass('public.enrollments') IS NULL
     OR to_regclass('public.payment_submissions') IS NULL
     OR to_regclass('private.admin_users') IS NULL
     OR to_regclass('private.academy_payment_settings') IS NULL THEN
    RAISE EXCEPTION 'Faltan tablas requeridas para el flujo de pagos. No se creó el curso.';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='create_bank_transfer_payment' AND p.pronargs=1)
     OR NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='get_bank_transfer_details' AND p.pronargs=1)
     OR NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='attach_bank_transfer_proof' AND p.pronargs=3)
     OR NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='admin_review_payment_submission' AND p.pronargs=3) THEN
    RAISE EXCEPTION 'Falta una o más funciones RPC del flujo bancario. No se creó el curso.';
  END IF;

  SELECT id INTO v_student_id
  FROM auth.users
  WHERE lower(email)='qa-estudiante-progreso@vitrocorp.local'
  LIMIT 1;

  IF v_student_id IS NULL THEN
    RAISE EXCEPTION 'No existe qa-estudiante-progreso@vitrocorp.local en Auth local. No se creó el curso.';
  END IF;

  IF EXISTS (SELECT 1 FROM private.admin_users WHERE user_id=v_student_id) THEN
    RAISE EXCEPTION 'La cuenta de estudiante QA tiene permisos administrativos. No se creó el curso.';
  END IF;

  SELECT id INTO v_admin_id
  FROM auth.users
  WHERE lower(email)='qa-estudiante@vitrocorp.local'
  LIMIT 1;

  IF v_admin_id IS NULL OR NOT EXISTS (SELECT 1 FROM private.admin_users WHERE user_id=v_admin_id) THEN
    RAISE EXCEPTION 'No está preparada la cuenta administrativa local qa-estudiante@vitrocorp.local. No se creó el curso.';
  END IF;

  EXECUTE 'SELECT EXISTS (SELECT 1 FROM private.academy_payment_settings)'
    INTO v_has_bank_settings;

  IF NOT v_has_bank_settings THEN
    RAISE EXCEPTION 'La configuración bancaria local está vacía. No se creó el curso.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM storage.buckets
    WHERE id='academy-payment-proofs'
      AND public=false
      AND file_size_limit >= 5242880
      AND (allowed_mime_types IS NULL OR
           ARRAY['application/pdf','image/jpeg','image/png','image/webp']::text[] <@ allowed_mime_types)
  ) THEN
    RAISE EXCEPTION 'El bucket privado academy-payment-proofs falta o no admite los archivos requeridos. No se creó el curso.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.enrollments
    WHERE course_id='73000000-0000-4000-8000-000000000001'
  ) OR EXISTS (
    SELECT 1 FROM public.payment_submissions
    WHERE course_id='73000000-0000-4000-8000-000000000001'
  ) THEN
    RAISE EXCEPTION 'El curso QA de pagos ya tiene matrículas o solicitudes. Se detuvo para no sobrescribir resultados de prueba.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.courses
    WHERE slug='qa-local-pago-comprobantes-no-publicar'
      AND id <> '73000000-0000-4000-8000-000000000001'
  ) THEN
    RAISE EXCEPTION 'El slug reservado para QA ya pertenece a otro curso. No se creó el curso.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.courses
    WHERE id='73000000-0000-4000-8000-000000000001'
      AND (slug <> 'qa-local-pago-comprobantes-no-publicar'
        OR title <> 'QA LOCAL — Pago y comprobantes (NO PUBLICAR)')
  ) THEN
    RAISE EXCEPTION 'El ID reservado para QA pertenece a otro curso. No se modificó.';
  END IF;

  INSERT INTO public.courses
    (id,slug,title,short_description,description,price,currency,
     access_duration_days,allow_renewal,allow_repurchase,status)
  VALUES
    ('73000000-0000-4000-8000-000000000001',
     'qa-local-pago-comprobantes-no-publicar',
     'QA LOCAL — Pago y comprobantes (NO PUBLICAR)',
     'Curso ficticio de un solo uso para probar solicitud, comprobante y aprobación bancaria.',
     'Registro exclusivo del Supabase local. No contiene contenido comercial y no debe publicarse ni importarse a producción.',
     0.01,'USD',30,false,false,'published')
  ON CONFLICT (id) DO UPDATE
  SET slug=EXCLUDED.slug,
      title=EXCLUDED.title,
      short_description=EXCLUDED.short_description,
      description=EXCLUDED.description,
      price=EXCLUDED.price,
      currency=EXCLUDED.currency,
      access_duration_days=EXCLUDED.access_duration_days,
      allow_renewal=false,
      allow_repurchase=false,
      status='published',
      updated_at=now();
END;
$qa$;

SELECT
  id,
  title,
  slug,
  price,
  currency,
  access_duration_days,
  status,
  'Sin matrículas ni pagos previos' AS estado_inicial
FROM public.courses
WHERE id='73000000-0000-4000-8000-000000000001';
'@

[System.IO.File]::WriteAllText($sqlFile, $sql, [System.Text.UTF8Encoding]::new($false))

Write-Host 'Ejecutando preflight e inserción idempotente en la base LOCAL...' -ForegroundColor Yellow
$result = & $cli.Source --workdir $workdir db query --local --file $sqlFile --output table 2>&1
$exitCode = $LASTEXITCODE
$result | ForEach-Object { Write-Host $_ }
Remove-Item -LiteralPath $sqlFile -Force -ErrorAction SilentlyContinue

if ($exitCode -ne 0) {
    throw "La preparación no terminó correctamente (código $exitCode). No continúes con la prueba de pago hasta revisar el error."
}

Write-Host ''
Write-Host 'CURSO QA PREPARADO EN SUPABASE LOCAL.' -ForegroundColor Green
Write-Host 'No se creó ninguna solicitud de pago ni matrícula y no se efectuó ninguna transferencia.'
Write-Host 'No se utilizó Supabase remoto.'
