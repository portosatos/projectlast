-- =============================================================================
-- PawCare - 03_functions_triggers.sql
-- Purpose: business logic that lives in the database:
--          helper functions, integrity triggers and stored procedures.
-- =============================================================================
-- Why in the database and not only in the application?
--   Because the rules must hold for EVERY client (web app, psql, pgAdmin,
--   an import script). The application layer can be bypassed; the database
--   cannot.
-- =============================================================================

BEGIN;

-- =============================================================================
-- 0. HELPERS
-- =============================================================================

-- Age of a pet as a human-readable string ("3 года 2 мес.").
CREATE OR REPLACE FUNCTION fn_pet_age(p_birth DATE)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN p_birth IS NULL THEN 'неизвестно'
        ELSE
            CASE WHEN date_part('year', age(CURRENT_DATE, p_birth)) > 0
                 THEN date_part('year', age(CURRENT_DATE, p_birth))::int || ' г. '
                 ELSE '' END
            || date_part('month', age(CURRENT_DATE, p_birth))::int || ' мес.'
    END;
$$;

-- Who is performing the current change? The application sets
--   SET LOCAL app.current_user = 'email (role)';
-- If nothing is set we fall back to the database user.
CREATE OR REPLACE FUNCTION fn_current_actor()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
    SELECT COALESCE(NULLIF(current_setting('app.current_user', TRUE), ''), session_user);
$$;


-- =============================================================================
-- 1. AUDIT TRAIL (generic trigger reused by several tables)
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_audit()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_pk TEXT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_pk := COALESCE(to_jsonb(OLD) ->> TG_ARGV[0], '?');
        INSERT INTO audit_log(table_name, record_id, action, changed_by, old_data)
        VALUES (TG_TABLE_NAME, v_pk, 'DELETE', fn_current_actor(), to_jsonb(OLD));
        RETURN OLD;
    ELSIF TG_OP = 'UPDATE' THEN
        v_pk := COALESCE(to_jsonb(NEW) ->> TG_ARGV[0], '?');
        -- Skip "empty" updates that change nothing.
        IF to_jsonb(OLD) = to_jsonb(NEW) THEN
            RETURN NEW;
        END IF;
        INSERT INTO audit_log(table_name, record_id, action, changed_by, old_data, new_data)
        VALUES (TG_TABLE_NAME, v_pk, 'UPDATE', fn_current_actor(),
                to_jsonb(OLD), to_jsonb(NEW));
        RETURN NEW;
    ELSE
        v_pk := COALESCE(to_jsonb(NEW) ->> TG_ARGV[0], '?');
        INSERT INTO audit_log(table_name, record_id, action, changed_by, new_data)
        VALUES (TG_TABLE_NAME, v_pk, 'INSERT', fn_current_actor(), to_jsonb(NEW));
        RETURN NEW;
    END IF;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_visits      ON visits;
DROP TRIGGER IF EXISTS trg_audit_invoices    ON invoices;
DROP TRIGGER IF EXISTS trg_audit_payments    ON payments;
DROP TRIGGER IF EXISTS trg_audit_appointments ON appointments;
DROP TRIGGER IF EXISTS trg_audit_pets        ON pets;

CREATE TRIGGER trg_audit_visits
    AFTER INSERT OR UPDATE OR DELETE ON visits
    FOR EACH ROW EXECUTE FUNCTION fn_audit('visit_id');

CREATE TRIGGER trg_audit_invoices
    AFTER INSERT OR UPDATE OR DELETE ON invoices
    FOR EACH ROW EXECUTE FUNCTION fn_audit('invoice_id');

CREATE TRIGGER trg_audit_payments
    AFTER INSERT OR UPDATE OR DELETE ON payments
    FOR EACH ROW EXECUTE FUNCTION fn_audit('payment_id');

CREATE TRIGGER trg_audit_appointments
    AFTER INSERT OR UPDATE OR DELETE ON appointments
    FOR EACH ROW EXECUTE FUNCTION fn_audit('appointment_id');

CREATE TRIGGER trg_audit_pets
    AFTER INSERT OR UPDATE OR DELETE ON pets
    FOR EACH ROW EXECUTE FUNCTION fn_audit('pet_id');


-- =============================================================================
-- 2. PRICE SNAPSHOTS (take the current catalogue price if none was given)
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_fill_service_price()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.unit_price IS NULL THEN
        SELECT price INTO NEW.unit_price FROM services WHERE service_id = NEW.service_id;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_visit_services_price ON visit_services;
CREATE TRIGGER trg_visit_services_price
    BEFORE INSERT ON visit_services
    FOR EACH ROW EXECUTE FUNCTION fn_fill_service_price();

CREATE OR REPLACE FUNCTION fn_fill_medication_price()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.unit_price IS NULL THEN
        SELECT price INTO NEW.unit_price FROM medications WHERE medication_id = NEW.medication_id;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prescriptions_price ON prescriptions;
CREATE TRIGGER trg_prescriptions_price
    BEFORE INSERT ON prescriptions
    FOR EACH ROW EXECUTE FUNCTION fn_fill_medication_price();


-- =============================================================================
-- 3. VACCINATION: compute the next due date from the vaccine validity period
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_vaccination_due()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_months INT;
    v_species INT;
    v_pet_species INT;
BEGIN
    SELECT validity_months, species_id INTO v_months, v_species
    FROM vaccines WHERE vaccine_id = NEW.vaccine_id;

    -- A vaccine restricted to one species must not be given to another.
    IF v_species IS NOT NULL THEN
        SELECT species_id INTO v_pet_species FROM pets WHERE pet_id = NEW.pet_id;
        IF v_pet_species <> v_species THEN
            RAISE EXCEPTION
                'Вакцина % не предназначена для этого вида животного', NEW.vaccine_id
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    IF NEW.next_due_on IS NULL THEN
        NEW.next_due_on := NEW.administered_on + make_interval(months => v_months);
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_vaccination_due ON vaccinations;
CREATE TRIGGER trg_vaccination_due
    BEFORE INSERT OR UPDATE ON vaccinations
    FOR EACH ROW EXECUTE FUNCTION fn_vaccination_due();


-- =============================================================================
-- 4. MEDICATION STOCK: dispensing a prescription decreases the stock
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_dispense_medication()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_stock INT;
    v_name  TEXT;
BEGIN
    IF NEW.is_dispensed AND NOT COALESCE(OLD.is_dispensed, FALSE) THEN
        SELECT stock_qty, name_ru INTO v_stock, v_name
        FROM medications WHERE medication_id = NEW.medication_id FOR UPDATE;

        IF v_stock < NEW.quantity THEN
            RAISE EXCEPTION 'Недостаточно препарата "%" на складе: есть %, требуется %',
                v_name, v_stock, NEW.quantity
                USING ERRCODE = 'check_violation';
        END IF;

        UPDATE medications
           SET stock_qty = stock_qty - NEW.quantity
         WHERE medication_id = NEW.medication_id;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_dispense_medication ON prescriptions;
CREATE TRIGGER trg_dispense_medication
    AFTER UPDATE OF is_dispensed ON prescriptions
    FOR EACH ROW EXECUTE FUNCTION fn_dispense_medication();


-- =============================================================================
-- 5. INVOICE NUMBERING
-- =============================================================================
CREATE SEQUENCE IF NOT EXISTS invoice_no_seq START 1000;

CREATE OR REPLACE FUNCTION fn_invoice_number()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.invoice_no IS NULL THEN
        NEW.invoice_no := 'INV-' || to_char(NEW.issued_at, 'YYYY')
                          || '-' || lpad(nextval('invoice_no_seq')::text, 5, '0');
    END IF;
    -- Payment term: 14 days from the day the invoice was issued (NOT from today:
    -- a column DEFAULT cannot reference another column, a trigger can).
    IF NEW.due_date IS NULL THEN
        NEW.due_date := NEW.issued_at::date + 14;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_invoice_number ON invoices;
CREATE TRIGGER trg_invoice_number
    BEFORE INSERT ON invoices
    FOR EACH ROW EXECUTE FUNCTION fn_invoice_number();


-- =============================================================================
-- 6. INVOICE TOTALS: kept consistent by triggers, never by hand
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_invoice_recalc(p_invoice_id INT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_subtotal NUMERIC(12,2);
    v_paid     NUMERIC(12,2);
    v_discount NUMERIC(5,2);
    v_total    NUMERIC(12,2);
    v_status   invoice_status;
BEGIN
    SELECT COALESCE(SUM(line_total), 0) INTO v_subtotal
    FROM invoice_items WHERE invoice_id = p_invoice_id;

    SELECT COALESCE(SUM(amount), 0) INTO v_paid
    FROM payments WHERE invoice_id = p_invoice_id;

    SELECT discount_pct, status INTO v_discount, v_status
    FROM invoices WHERE invoice_id = p_invoice_id;

    v_total := round(v_subtotal * (1 - v_discount / 100), 2);

    -- A cancelled invoice keeps its status whatever happens.
    IF v_status <> 'cancelled' THEN
        IF v_total > 0 AND v_paid >= v_total THEN
            v_status := 'paid';
        ELSIF v_paid > 0 THEN
            v_status := 'partially_paid';
        ELSIF v_status = 'paid' OR v_status = 'partially_paid' THEN
            v_status := 'issued';          -- payment was deleted
        END IF;
    END IF;

    UPDATE invoices
       SET subtotal    = v_subtotal,
           total       = v_total,
           paid_amount = v_paid,
           status      = v_status
     WHERE invoice_id = p_invoice_id;
END;
$$;

CREATE OR REPLACE FUNCTION fn_invoice_recalc_trg()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        PERFORM fn_invoice_recalc(OLD.invoice_id);
        RETURN OLD;
    END IF;
    PERFORM fn_invoice_recalc(NEW.invoice_id);
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_items_recalc    ON invoice_items;
DROP TRIGGER IF EXISTS trg_payments_recalc ON payments;

CREATE TRIGGER trg_items_recalc
    AFTER INSERT OR UPDATE OR DELETE ON invoice_items
    FOR EACH ROW EXECUTE FUNCTION fn_invoice_recalc_trg();

CREATE TRIGGER trg_payments_recalc
    AFTER INSERT OR UPDATE OR DELETE ON payments
    FOR EACH ROW EXECUTE FUNCTION fn_invoice_recalc_trg();


-- =============================================================================
-- 7. APPOINTMENT STATUS GUARD (a finished appointment cannot be re-opened)
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_appointment_status_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status IN ('completed', 'cancelled', 'no_show')
       AND NEW.status <> OLD.status THEN
        RAISE EXCEPTION 'Нельзя изменить статус приёма с "%" на "%"', OLD.status, NEW.status
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_appointment_status ON appointments;
CREATE TRIGGER trg_appointment_status
    BEFORE UPDATE OF status ON appointments
    FOR EACH ROW EXECUTE FUNCTION fn_appointment_status_guard();


-- =============================================================================
-- 8. STORED PROCEDURES - the core business operations
-- =============================================================================
-- Dropped by name first: CREATE OR REPLACE cannot change a function's argument
-- list, it would silently create a second overload instead.
DROP FUNCTION IF EXISTS sp_book_appointment(INT, INT, TIMESTAMP, INT, TEXT, INT);
DROP FUNCTION IF EXISTS sp_start_visit(INT, TEXT);
DROP FUNCTION IF EXISTS sp_close_visit(INT);
DROP FUNCTION IF EXISTS sp_generate_invoice(INT, NUMERIC, INT);
DROP FUNCTION IF EXISTS sp_generate_invoice(INT, NUMERIC, INT, TIMESTAMP);
DROP FUNCTION IF EXISTS sp_register_payment(INT, NUMERIC, payment_method, INT, TEXT);
DROP FUNCTION IF EXISTS sp_register_payment(INT, NUMERIC, payment_method, INT, TEXT, TIMESTAMP);
DROP FUNCTION IF EXISTS sp_refresh_overdue_exams();


-- 8.1 Book an appointment -----------------------------------------------------
-- Validates working hours, the pet, the vet, and relies on the EXCLUDE
-- constraint to reject overlapping slots (translated to a readable message).
CREATE OR REPLACE FUNCTION sp_book_appointment(
    p_pet_id   INT,
    p_vet_id   INT,
    p_at       TIMESTAMP,
    p_minutes  INT,
    p_reason   TEXT,
    p_user_id  INT DEFAULT NULL
)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_id INT;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pets WHERE pet_id = p_pet_id AND is_active) THEN
        RAISE EXCEPTION 'Пациент % не найден или архивирован', p_pet_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM veterinarians WHERE vet_id = p_vet_id) THEN
        RAISE EXCEPTION 'Врач % не найден', p_vet_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF p_at < LOCALTIMESTAMP THEN
        RAISE EXCEPTION 'Нельзя записать на прошедшее время (%)', p_at
            USING ERRCODE = 'check_violation';
    END IF;

    IF EXTRACT(dow FROM p_at) = 0 THEN
        RAISE EXCEPTION 'Воскресенье - выходной день клиники'
            USING ERRCODE = 'check_violation';
    END IF;

    IF EXTRACT(hour FROM p_at) < 9 OR EXTRACT(hour FROM p_at) >= 19 THEN
        RAISE EXCEPTION 'Клиника работает с 09:00 до 19:00'
            USING ERRCODE = 'check_violation';
    END IF;

    BEGIN
        INSERT INTO appointments(pet_id, vet_id, scheduled_at, duration_minutes,
                                 reason, created_by)
        VALUES (p_pet_id, p_vet_id, p_at, p_minutes, p_reason, p_user_id)
        RETURNING appointment_id INTO v_id;
    EXCEPTION
        WHEN exclusion_violation THEN
            RAISE EXCEPTION 'Врач уже занят в это время (%). Выберите другой слот.', p_at
                USING ERRCODE = 'check_violation';
    END;

    RETURN v_id;
END;
$$;

-- 8.2 Open a visit from an appointment -----------------------------------------
CREATE OR REPLACE FUNCTION sp_start_visit(
    p_appointment_id INT,
    p_complaint      TEXT
)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_visit_id INT;
    a          appointments%ROWTYPE;
BEGIN
    SELECT * INTO a FROM appointments WHERE appointment_id = p_appointment_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Приём % не найден', p_appointment_id;
    END IF;
    IF a.status IN ('completed', 'cancelled', 'no_show') THEN
        RAISE EXCEPTION 'Приём % уже закрыт (статус %)', p_appointment_id, a.status;
    END IF;

    INSERT INTO visits(appointment_id, pet_id, vet_id, complaint)
    VALUES (p_appointment_id, a.pet_id, a.vet_id, p_complaint)
    RETURNING visit_id INTO v_visit_id;

    UPDATE appointments SET status = 'in_progress' WHERE appointment_id = p_appointment_id;

    RETURN v_visit_id;
END;
$$;

-- 8.3 Close a visit -------------------------------------------------------------
CREATE OR REPLACE FUNCTION sp_close_visit(p_visit_id INT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_appt INT;
BEGIN
    SELECT appointment_id INTO v_appt FROM visits WHERE visit_id = p_visit_id;
    IF v_appt IS NOT NULL THEN
        UPDATE appointments SET status = 'completed' WHERE appointment_id = v_appt;
    END IF;
END;
$$;

-- 8.4 Generate an invoice for a visit --------------------------------------------
-- One atomic operation: create the invoice header, copy every rendered service
-- and every prescription into invoice lines, dispense the medications and issue
-- the invoice. Either all of it happens, or none of it.
CREATE OR REPLACE FUNCTION sp_generate_invoice(
    p_visit_id     INT,
    p_discount_pct NUMERIC DEFAULT 0,
    p_user_id      INT DEFAULT NULL,
    p_issued_at    TIMESTAMP DEFAULT NULL   -- defaults to the date of the visit
)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_invoice_id INT;
    v_owner_id   INT;
    v_lines      INT;
    v_visit_date TIMESTAMP;
BEGIN
    IF EXISTS (SELECT 1 FROM invoices WHERE visit_id = p_visit_id) THEN
        RAISE EXCEPTION 'Для визита % счёт уже выставлен', p_visit_id
            USING ERRCODE = 'unique_violation';
    END IF;

    SELECT p.owner_id, v.visit_date INTO v_owner_id, v_visit_date
    FROM visits v JOIN pets p ON p.pet_id = v.pet_id
    WHERE v.visit_id = p_visit_id;

    IF v_owner_id IS NULL THEN
        RAISE EXCEPTION 'Визит % не найден', p_visit_id;
    END IF;

    INSERT INTO invoices(visit_id, owner_id, issued_at, discount_pct, created_by, status)
    VALUES (p_visit_id, v_owner_id,
            COALESCE(p_issued_at, v_visit_date, LOCALTIMESTAMP),
            p_discount_pct, p_user_id, 'draft')
    RETURNING invoice_id INTO v_invoice_id;

    -- Services rendered
    INSERT INTO invoice_items(invoice_id, kind, service_id, description, quantity, unit_price)
    SELECT v_invoice_id, 'service', vs.service_id, s.name_ru, vs.quantity, vs.unit_price
    FROM visit_services vs
    JOIN services s ON s.service_id = vs.service_id
    WHERE vs.visit_id = p_visit_id;

    -- Medications prescribed
    INSERT INTO invoice_items(invoice_id, kind, medication_id, description, quantity, unit_price)
    SELECT v_invoice_id, 'medication', pr.medication_id,
           m.name_ru || ' (' || m.form || ')', pr.quantity, pr.unit_price
    FROM prescriptions pr
    JOIN medications m ON m.medication_id = pr.medication_id
    WHERE pr.visit_id = p_visit_id;

    SELECT count(*) INTO v_lines FROM invoice_items WHERE invoice_id = v_invoice_id;
    IF v_lines = 0 THEN
        RAISE EXCEPTION 'Визит % не содержит ни услуг, ни препаратов - счёт пустой', p_visit_id
            USING ERRCODE = 'check_violation';
    END IF;

    -- Hand out the medications (this decreases the stock through a trigger).
    UPDATE prescriptions SET is_dispensed = TRUE
    WHERE visit_id = p_visit_id AND NOT is_dispensed;

    UPDATE invoices SET status = 'issued' WHERE invoice_id = v_invoice_id;

    PERFORM fn_invoice_recalc(v_invoice_id);
    RETURN v_invoice_id;
END;
$$;

-- 8.5 Register a payment ---------------------------------------------------------
CREATE OR REPLACE FUNCTION sp_register_payment(
    p_invoice_id INT,
    p_amount     NUMERIC,
    p_method     payment_method DEFAULT 'cash',
    p_user_id    INT DEFAULT NULL,
    p_reference  TEXT DEFAULT NULL,
    p_paid_at    TIMESTAMP DEFAULT NULL   -- defaults to "now"
)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_payment_id INT;
    v_total      NUMERIC(12,2);
    v_paid       NUMERIC(12,2);
    v_status     invoice_status;
BEGIN
    SELECT total, paid_amount, status INTO v_total, v_paid, v_status
    FROM invoices WHERE invoice_id = p_invoice_id FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Счёт % не найден', p_invoice_id;
    END IF;
    IF v_status = 'cancelled' THEN
        RAISE EXCEPTION 'Счёт % аннулирован, оплата невозможна', p_invoice_id
            USING ERRCODE = 'check_violation';
    END IF;
    IF v_status = 'draft' THEN
        RAISE EXCEPTION 'Счёт % ещё не выставлен', p_invoice_id
            USING ERRCODE = 'check_violation';
    END IF;
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Сумма оплаты должна быть положительной'
            USING ERRCODE = 'check_violation';
    END IF;
    IF v_paid + p_amount > v_total + 0.01 THEN
        RAISE EXCEPTION 'Переплата: к оплате осталось %, получено %',
            v_total - v_paid, p_amount
            USING ERRCODE = 'check_violation';
    END IF;

    INSERT INTO payments(invoice_id, amount, method, received_by, reference, paid_at)
    VALUES (p_invoice_id, p_amount, p_method, p_user_id, p_reference,
            COALESCE(p_paid_at, LOCALTIMESTAMP))
    RETURNING payment_id INTO v_payment_id;

    RETURN v_payment_id;
END;
$$;

-- 8.6 Housekeeping: mark missed examinations as overdue ---------------------------
CREATE OR REPLACE FUNCTION sp_refresh_overdue_exams()
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INT;
BEGIN
    UPDATE scheduled_exams
       SET status = 'overdue'
     WHERE status = 'planned' AND due_date < CURRENT_DATE;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

COMMIT;
