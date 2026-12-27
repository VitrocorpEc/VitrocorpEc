# VitroCorp — inventario del ledger Supabase de Production

Corte de solo lectura: 27/12/2026. Proyecto: `vitrocorp-ec` (`saxwbaiebvqfltumuqqo`), PostgreSQL 17.12.

## Resumen

El ledger remoto contiene **66 registros** con 1 sentencia almacenada por fila y 233,358 caracteres SQL en el inventario histórico anterior a la última migración, más la nueva migración de visibilidad del catálogo. La clasificación por dominio queda así:

| Grupo | Registros | Tratamiento |
| --- | ---: | --- |
| Academy | 15 | Mantener el historial, pero reconciliar dependencias y estado real antes de convertirlo en cadena reproducible. |
| Seguridad compartida | 3 | Revisar como base común, no asumir que son exclusivas de Academy. |
| QA temporal | 6 | Mantener como evidencia histórica; no reproducir en un bootstrap limpio. |
| Catálogo de ebooks | 1 | Dominio separado de Academy. |
| Laboratorio / otros dominios (no Academy) | 41 | Excluir del baseline de Academy. Mantener separados; solo entran en una reconciliación global si el repositorio pasa a gestionar esos dominios. |
| **Total** | **66** | |

> Importante: la existencia de una fila en `supabase_migrations.schema_migrations` prueba que hay un registro de historial y conserva su SQL, pero no demuestra por sí sola que el esquema vivo siga coincidiendo exactamente con el efecto de esa sentencia. Debe contrastarse con el catálogo PostgreSQL antes de reejecutar, reparar o automatizar.

## 1. Migraciones Academy (15)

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

La migración de hardening RLS de cursos está aplicada y verificada en Production y Pilot. La misma sentencia de 548 bytes y SHA-256 `a9402b953d4869031849da10f7c180af951eba2cac16268c054270f87038b3b5` está registrada bajo la versión común `20261227230721`.

## 2. Seguridad compartida (3)

| Versión | Nombre |
| --- | --- |
| `20261120223304` | `secure_single_admin_access` |
| `20261120223316` | `add_authenticated_admin_status_check` |
| `20261121071603` | `revoke_client_truncate_on_public_tables` |

Estas migraciones cruzan límites de dominio: `private.admin_users`, helpers de administrador y privilegios sobre el esquema `public`. Cualquier baseline dedicado a Academy tendrá que declarar estas dependencias, no asumir que ya están presentes.

## 3. Acceso temporal de QA (6)

| Versión | Nombre |
| --- | --- |
| `20261121020012` | `temporary_student_draft_course_test_access` |
| `20261121020233` | `remove_temporary_student_draft_course_test_access` |
| `20261121020238` | `remove_temporary_student_draft_course_test_access_exact` |
| `20261121021110` | `temporary_bioemprendimiento_student_test_access` |
| `20261121021452` | `remove_temporary_bioemprendimiento_test_access` |
| `20261121021519` | `temporary_canamo_student_test_access` |

El grupo contiene creación y eliminación de políticas temporales. No copiarlo a un baseline limpio ni reproducir permisos de acceso a borradores. Conservar los registros como trazabilidad de QA.

## 4. Catálogo de ebooks (1)

| Versión | Nombre |
| --- | --- |
| `20261120192138` | `create_ebooks_catalog` |

No forma parte del modelo Academy.

## 5. Laboratorio y otros dominios (41)

| Versión | Nombre |
| --- | --- |
| `20261122001751` | `create_atomic_subculture_batch` |
| `20261122001821` | `validate_subculture_rpc_inputs` |
| `20261122004059` | `extend_content_activity_event_actions` |
| `20261122004129` | `audit_content_post_edits` |
| `20261122004132` | `refine_content_edit_audit_fields` |
| `20261122004236` | `add_atomic_batch_quantity_adjustment` |
| `20261122012123` | `expand_lab_location_hierarchy_and_atomic_batch_transfers` |
| `20261122014959` | `add_lab_location_positions_and_occupancy` |
| `20261122015025` | `align_position_permissions_and_indexes` |
| `20261122015037` | `enforce_position_organization_integrity` |
| `20261122015917` | `audit_physical_position_occupancy_and_maintenance` |
| `20261122022725` | `create_lab_inventory_management` |
| `20261122022907` | `enforce_inventory_ledger_stock_consistency` |
| `20261122024740` | `create_lab_supplier_purchase_management` |
| `20261122024801` | `add_atomic_purchase_order_receiving` |
| `20261122030316` | `create_media_preparation_management` |
| `20261122031530` | `expand_media_recipe_library` |
| `20261122031652` | `allow_unspecified_recipe_quantities` |
| `20261122031805` | `support_zero_lower_bound_media_ranges` |
| `20261122031851` | `add_plant_media_protocol_library` |
| `20261122031855` | `preserve_protocol_organization_fk` |
| `20261122031943` | `grant_protocol_library_access` |
| `20261122032120` | `index_media_module_foreign_keys` |
| `20261122144646` | `supplier_management_actions` |
| `20261122152835` | `safe_delete_production_records` |
| `20261122161402` | `protect_lab_organization_ownership_and_remove_duplicate_indexes` |
| `20261122172623` | `allow_balance_adjustments_for_planned_batches` |
| `20261122182916` | `validate_media_consumption_item_matches_lot` |
| `20261122191111` | `add_lab_quality_inspections_and_corrective_actions` |
| `20261122191156` | `tighten_lab_quality_records_table_privileges` |
| `20261122195620` | `enable_audited_batch_event_description_corrections` |
| `20261122195641` | `identify_privileged_batch_event_corrections` |
| `20261122200839` | `harden_lab_inventory_purchases_and_media_transactions` |
| `20261122200923` | `isolate_lab_write_transactions_in_private_schema` |
| `20261122201050` | `enforce_lab_ledger_immutability_and_order_submission` |
| `20261122201219` | `preserve_legacy_lab_ui_with_guarded_database_writes` |
| `20261122201236` | `allow_triggered_stock_ledger_balance_updates` |
| `20261122201248` | `allow_receipt_order_status_transitions` |
| `20261223023646` | `lab_management_integrity_workflows` |
| `20261223023648` | `subculture_quantity_transfer` |
| `20261223223605` | `recipe_obsolete_lifecycle` |

### Alcance de las tres migraciones de laboratorio — fuera de Academy

Los tres registros siguientes pertenecen funcionalmente al dominio de gestión del laboratorio. **No implementan capacidades de Academy, no forman parte de su baseline y no son bloqueos para habilitar cursos.** Se conservaron en este manifiesto solo porque pertenecen al inventario global de Production.

#### 1. `20261223023646_lab_management_integrity_workflows`

Corresponde a integridad de lotes, formulaciones de medios y auditoría de registros de calidad. En Production están presentes las funciones, triggers, tabla de historial, política RLS e índice descritos en su SQL. Las funciones de protección de recetas evolucionaron posteriormente con el ciclo de obsolescencia.

#### 2. `20261223023648_subculture_quantity_transfer`

Corresponde a transferencias de cantidad entre lotes de subcultivo. Las dos sobrecargas de `public.create_subculture_batch` coinciden con el SQL guardado: la firma de siete argumentos usa factor de conversión y la de seis argumentos funciona como adaptador para clientes antiguos, limitando la transferencia a unidades iguales. Ambas permiten ejecución a `authenticated` y la niegan a `anon`.

#### 3. `20261223223605_recipe_obsolete_lifecycle`

Corresponde al ciclo de vida de formulaciones del laboratorio. Las cinco funciones cotejadas coinciden en su cuerpo con el SQL guardado; también están la constraint que admite `obsolete` y los triggers de protección.

### Dictamen de alcance y procedencia

- **Fuera del alcance de Academy:** estos tres registros y sus objetos pertenecen al dominio Lab. No deben copiarse a un baseline académico ni contabilizarse como requisitos de lanzamiento de Academy.
- **Estado de objetos:** los efectos revisados están presentes en Production y las definiciones cotejadas coinciden con el SQL archivado o con su evolución posterior.
- **Vía histórica exacta:** el catálogo por sí solo no demuestra si se aplicaron mediante esas migraciones, SQL manual u otra automatización. Esta incertidumbre histórica no crea un bloqueo para Academy.
- No reejecutar, reparar ni eliminar las entradas del ledger.
- Solo requieren seguimiento adicional si VitroCorp decide versionar/reconstruir también el backend del laboratorio. Para Academy basta con mantenerlas separadas.

## 6. Comparación con Pilot

Pilot registra cuatro migraciones:

| Versión | Nombre | Tamaño aproximado del SQL guardado |
| --- | --- | ---: |
| `20261221205000` | `academy_core_schema` | 97,366 caracteres / 283 sentencias |
| `20261221205100` | `academy_storage_setup` | 5,933 caracteres / 13 sentencias |
| `20261223181241` | `lesson_progress_publication_gate` | 4,054 caracteres / 1 sentencia |
| `20261227230721` | `harden_course_select_policy_require_published_active_enrollment` | 548 caracteres / 1 sentencia |

Pilot utiliza una base consolidada (`academy_core_schema`) que no corresponde uno-a-uno a la secuencia incremental de Production. Además, Pilot contiene objetos/columnas exclusivos que Production no tiene. No usar el historial de Pilot como sustituto literal del historial de Production.

## 7. Estado del repositorio y decisión de despliegue

- `main` y la base del PR #11 no tenían `supabase/` ni `supabase/config.toml`.
- El head del PR #11 incorporó la migración de progreso y README.
- La rama `academy/migration-reconciliation-20261227` incorpora el hardening RLS de cursos y la documentación del inventario.
- La nueva migración de cursos usa versión canónica `20261227230721` en ambos proyectos. La sentencia guardada es idéntica, 548 bytes, SHA-256 `a9402b953d4869031849da10f7c180af951eba2cac16268c054270f87038b3b5`.

**Decisión para el alcance Academy:** construir un baseline académico únicamente con las migraciones Academy y las dependencias realmente compartidas que se identifiquen y documenten. Excluir del baseline los 41 registros de laboratorio/otros dominios (incluidos los tres revisados arriba), el catálogo de ebooks y los accesos temporales de QA. Revisar de forma puntual las tres migraciones de seguridad compartida como posibles dependencias de autenticación/administración. La reconciliación completa de los dominios Lab solo será necesaria si se decide que este repositorio también gobierne ese backend. No ejecutar `supabase db push` ni promover PR #11 hasta cerrar y validar el baseline de Academy. Este inventario es evidencia, no un plan de replay.
