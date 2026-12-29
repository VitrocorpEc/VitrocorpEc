revoke all on table public.lab_quality_records from anon;
revoke references, trigger, truncate on table public.lab_quality_records from authenticated;