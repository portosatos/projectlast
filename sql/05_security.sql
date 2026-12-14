-- =============================================================================
-- PawCare - 05_security.sql
-- Purpose: access control at the DATABASE level.
--          1) PostgreSQL roles + GRANT/REVOKE per application role
--          2) Row Level Security so a pet owner physically cannot read
--             somebody else's pets, visits or invoices.
-- =============================================================================
-- The web application enforces the same rules in its own layer, but these
-- GRANTs and policies are the real guarantee: they also apply to psql/pgAdmin.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Group roles (NOLOGIN - they are granted to real users)
-- -----------------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'pawcare_admin') THEN
        CREATE ROLE pawcare_admin NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'pawcare_vet') THEN
        CREATE ROLE pawcare_vet NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'pawcare_reception') THEN
        CREATE ROLE pawcare_reception NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'pawcare_owner') THEN
        CREATE ROLE pawcare_owner NOLOGIN;
    END IF;
END
$$;

-- Nobody gets anything by default.
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM pawcare_vet, pawcare_reception, pawcare_owner;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM pawcare_vet, pawcare_reception, pawcare_owner;

GRANT USAGE ON SCHEMA public TO pawcare_admin, pawcare_vet, pawcare_reception, pawcare_owner;

-- -----------------------------------------------------------------------------
-- 2. ADMIN - full control over the data
-- -----------------------------------------------------------------------------
GRANT ALL PRIVILEGES ON ALL TABLES    IN SCHEMA public TO pawcare_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO pawcare_admin;

-- -----------------------------------------------------------------------------
-- 3. VETERINARIAN - clinical work, read-only on money
-- -----------------------------------------------------------------------------
GRANT SELECT ON ALL TABLES IN SCHEMA public TO pawcare_vet;
GRANT INSERT, UPDATE ON
      visits, visit_diagnoses, visit_services, prescriptions,
      vaccinations, scheduled_exams, pets
   TO pawcare_vet;
GRANT UPDATE ON appointments TO pawcare_vet;         -- change the status of own appointments
GRANT USAGE  ON ALL SEQUENCES IN SCHEMA public TO pawcare_vet;
-- A veterinarian must never touch money or user accounts.
REVOKE INSERT, UPDATE, DELETE ON invoices, invoice_items, payments, users, roles
   FROM pawcare_vet;

-- -----------------------------------------------------------------------------
-- 4. RECEPTIONIST - clients, scheduling, cash desk; no medical records
-- -----------------------------------------------------------------------------
GRANT SELECT ON ALL TABLES IN SCHEMA public TO pawcare_reception;
GRANT INSERT, UPDATE ON
      owners, pets, appointments, invoices, invoice_items, payments, scheduled_exams
   TO pawcare_reception;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO pawcare_reception;
-- Diagnoses and prescriptions are the doctor's responsibility only.
REVOKE INSERT, UPDATE, DELETE ON visits, visit_diagnoses, prescriptions, vaccinations
   FROM pawcare_reception;

-- -----------------------------------------------------------------------------
-- 5. PET OWNER - read-only, and only their own data (enforced by RLS below)
-- -----------------------------------------------------------------------------
GRANT SELECT ON pets, visits, visit_diagnoses, visit_services, prescriptions,
                vaccinations, scheduled_exams, invoices, invoice_items, payments,
                appointments, species, breeds, services, medications, vaccines,
                diagnosis_catalog, owners
   TO pawcare_owner;

COMMIT;

-- =============================================================================
-- 6. ROW LEVEL SECURITY
-- =============================================================================
-- The application opens every request with
--     SET LOCAL app.owner_id = '<owner_id of the logged-in client>';
-- and the policies below filter every row against that value.
-- =============================================================================

BEGIN;

CREATE OR REPLACE FUNCTION fn_current_owner_id()
RETURNS INT
LANGUAGE sql
STABLE
AS $$
    SELECT NULLIF(current_setting('app.owner_id', TRUE), '')::int;
$$;

-- --- pets ---------------------------------------------------------------------
ALTER TABLE pets ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS pets_staff_all   ON pets;
DROP POLICY IF EXISTS pets_owner_read  ON pets;

CREATE POLICY pets_staff_all ON pets
    FOR ALL
    TO pawcare_admin, pawcare_vet, pawcare_reception
    USING (TRUE) WITH CHECK (TRUE);

CREATE POLICY pets_owner_read ON pets
    FOR SELECT
    TO pawcare_owner
    USING (owner_id = fn_current_owner_id());

-- --- visits -------------------------------------------------------------------
ALTER TABLE visits ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS visits_staff_all  ON visits;
DROP POLICY IF EXISTS visits_owner_read ON visits;

CREATE POLICY visits_staff_all ON visits
    FOR ALL TO pawcare_admin, pawcare_vet, pawcare_reception
    USING (TRUE) WITH CHECK (TRUE);

CREATE POLICY visits_owner_read ON visits
    FOR SELECT TO pawcare_owner
    USING (EXISTS (SELECT 1 FROM pets p
                    WHERE p.pet_id = visits.pet_id
                      AND p.owner_id = fn_current_owner_id()));

-- --- appointments --------------------------------------------------------------
ALTER TABLE appointments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS appt_staff_all  ON appointments;
DROP POLICY IF EXISTS appt_owner_read ON appointments;

CREATE POLICY appt_staff_all ON appointments
    FOR ALL TO pawcare_admin, pawcare_vet, pawcare_reception
    USING (TRUE) WITH CHECK (TRUE);

CREATE POLICY appt_owner_read ON appointments
    FOR SELECT TO pawcare_owner
    USING (EXISTS (SELECT 1 FROM pets p
                    WHERE p.pet_id = appointments.pet_id
                      AND p.owner_id = fn_current_owner_id()));

-- --- invoices ------------------------------------------------------------------
ALTER TABLE invoices ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS inv_staff_all  ON invoices;
DROP POLICY IF EXISTS inv_owner_read ON invoices;

CREATE POLICY inv_staff_all ON invoices
    FOR ALL TO pawcare_admin, pawcare_reception, pawcare_vet
    USING (TRUE) WITH CHECK (TRUE);

CREATE POLICY inv_owner_read ON invoices
    FOR SELECT TO pawcare_owner
    USING (owner_id = fn_current_owner_id());

-- --- owners (a client sees only their own record) ---------------------------------
ALTER TABLE owners ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS owners_staff_all  ON owners;
DROP POLICY IF EXISTS owners_self_read  ON owners;

CREATE POLICY owners_staff_all ON owners
    FOR ALL TO pawcare_admin, pawcare_vet, pawcare_reception
    USING (TRUE) WITH CHECK (TRUE);

CREATE POLICY owners_self_read ON owners
    FOR SELECT TO pawcare_owner
    USING (owner_id = fn_current_owner_id());

COMMIT;

-- =============================================================================
-- 7. Demo login roles (used only to show RBAC/RLS live during the defense)
--    Passwords are intentionally trivial - this is a classroom demo.
-- =============================================================================
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'demo_vet') THEN
        CREATE ROLE demo_vet       LOGIN PASSWORD 'demo' IN ROLE pawcare_vet;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'demo_reception') THEN
        CREATE ROLE demo_reception LOGIN PASSWORD 'demo' IN ROLE pawcare_reception;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'demo_owner') THEN
        CREATE ROLE demo_owner     LOGIN PASSWORD 'demo' IN ROLE pawcare_owner;
    END IF;
END
$$;
