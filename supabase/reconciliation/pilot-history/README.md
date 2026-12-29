# Historial de migraciones exclusivo de Pilot

Este archivo se conserva fuera de `supabase/migrations/` porque su versión corresponde al historial remoto del proyecto `vitrocorp-academy-pilot`, no al ledger de Production.

- Versión Pilot: `20261223181241`.
- Nombre: `lesson_progress_publication_gate`.
- Archivo fuente conservado sin cambios desde la rama anterior.
- Production registra el mismo SQL como versión `20261228030141`; el cuerpo es idéntico salvo una línea en blanco al final.
- No aplicar este archivo en Production ni usar esta rama como base para un `db push` hacia Pilot.
- No se ejecutó `migration repair` ni se cambió el historial remoto de Pilot.

La rama de release que contiene este archivo conserva el historial **canónico de Production**. Para operaciones sobre Pilot, mantener un branch/manifesto separado que respete su versión `20261223181241`.
