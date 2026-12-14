-- =============================================================================
-- PawCare - 02_indexes.sql
-- Purpose: performance indexes. Every index below answers a concrete query
--          used by the application (see sql/queries/ and app/).
-- =============================================================================
-- Reminder: PostgreSQL already creates an index for every PRIMARY KEY and
-- UNIQUE constraint. Foreign keys are NOT indexed automatically - that is why
-- most of the indexes below sit on FK columns used for joins and filtering.
-- =============================================================================

BEGIN;

-- Fuzzy search by name ("Барсик", "Иванов") in the receptionist UI.
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- --- Identity ----------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_users_role            ON users(role_id);
CREATE INDEX IF NOT EXISTS idx_users_active          ON users(is_active) WHERE is_active;

-- --- Clients and patients ------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_owners_phone          ON owners(phone);
CREATE INDEX IF NOT EXISTS idx_owners_name_trgm      ON owners USING gin (full_name gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_pets_owner            ON pets(owner_id);
CREATE INDEX IF NOT EXISTS idx_pets_species          ON pets(species_id);
CREATE INDEX IF NOT EXISTS idx_pets_name_trgm        ON pets USING gin (name gin_trgm_ops);
-- Lists of current patients ignore archived pets, so a partial index is smaller.
CREATE INDEX IF NOT EXISTS idx_pets_active           ON pets(owner_id) WHERE is_active;

-- --- Scheduling ------------------------------------------------------------------
-- Main calendar query: "schedule of vet X for day D".
CREATE INDEX IF NOT EXISTS idx_appointments_vet_time ON appointments(vet_id, scheduled_at);
CREATE INDEX IF NOT EXISTS idx_appointments_pet      ON appointments(pet_id);
-- Dashboard query: upcoming (not yet closed) appointments only.
CREATE INDEX IF NOT EXISTS idx_appointments_open
    ON appointments(scheduled_at)
    WHERE status IN ('scheduled', 'confirmed', 'in_progress');

-- --- Clinical records ---------------------------------------------------------------
-- Medical history of a pet, newest first.
CREATE INDEX IF NOT EXISTS idx_visits_pet_date       ON visits(pet_id, visit_date DESC);
CREATE INDEX IF NOT EXISTS idx_visits_vet_date       ON visits(vet_id, visit_date DESC);
CREATE INDEX IF NOT EXISTS idx_visits_date           ON visits(visit_date);

CREATE INDEX IF NOT EXISTS idx_visit_diag_diagnosis  ON visit_diagnoses(diagnosis_id);
CREATE INDEX IF NOT EXISTS idx_visit_services_visit  ON visit_services(visit_id);
CREATE INDEX IF NOT EXISTS idx_visit_services_srv    ON visit_services(service_id);
CREATE INDEX IF NOT EXISTS idx_prescriptions_visit   ON prescriptions(visit_id);
CREATE INDEX IF NOT EXISTS idx_prescriptions_med     ON prescriptions(medication_id);

-- --- Preventive care ---------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_vacc_pet_date         ON vaccinations(pet_id, administered_on DESC);
-- "Who must be re-vaccinated in the next 30 days?"
CREATE INDEX IF NOT EXISTS idx_vacc_due              ON vaccinations(next_due_on)
    WHERE next_due_on IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_exams_due             ON scheduled_exams(due_date)
    WHERE status = 'planned';
CREATE INDEX IF NOT EXISTS idx_exams_pet             ON scheduled_exams(pet_id);

-- --- Billing --------------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_invoices_owner        ON invoices(owner_id);
CREATE INDEX IF NOT EXISTS idx_invoices_issued       ON invoices(issued_at);
-- Accounts-receivable report touches only unpaid invoices.
CREATE INDEX IF NOT EXISTS idx_invoices_unpaid
    ON invoices(due_date, owner_id)
    WHERE status IN ('issued', 'partially_paid');

CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice ON invoice_items(invoice_id);
CREATE INDEX IF NOT EXISTS idx_payments_invoice      ON payments(invoice_id);
CREATE INDEX IF NOT EXISTS idx_payments_date         ON payments(paid_at);

-- --- Audit ------------------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_audit_table_record    ON audit_log(table_name, record_id);
CREATE INDEX IF NOT EXISTS idx_audit_changed_at      ON audit_log(changed_at DESC);
-- JSONB containment search: "find every change that set status = 'paid'".
CREATE INDEX IF NOT EXISTS idx_audit_new_data        ON audit_log USING gin (new_data);

COMMIT;

-- Refresh planner statistics so that EXPLAIN uses the new indexes.
ANALYZE;
