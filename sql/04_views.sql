-- =============================================================================
-- PawCare - 04_views.sql
-- Purpose: reporting views. The application reads these instead of repeating
--          long JOINs in the code.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Pet card: patient + owner + species/breed + age
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_pet_card AS
SELECT
    p.pet_id,
    p.name                                   AS pet_name,
    sp.name_ru                               AS species,
    b.name_ru                                AS breed,
    p.sex,
    p.birth_date,
    fn_pet_age(p.birth_date)                 AS age,
    p.weight_kg,
    p.microchip_no,
    p.is_sterilized,
    p.is_active,
    o.owner_id,
    o.full_name                              AS owner_name,
    o.phone                                  AS owner_phone,
    o.user_id                                AS owner_user_id,
    (SELECT max(v.visit_date) FROM visits v WHERE v.pet_id = p.pet_id) AS last_visit_at,
    (SELECT count(*)          FROM visits v WHERE v.pet_id = p.pet_id) AS visits_count
FROM pets p
JOIN owners  o  ON o.owner_id  = p.owner_id
JOIN species sp ON sp.species_id = p.species_id
LEFT JOIN breeds b ON b.breed_id = p.breed_id;

-- -----------------------------------------------------------------------------
-- 2. Visit details: one row per visit with aggregated diagnoses and money
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_visit_details AS
SELECT
    v.visit_id,
    v.visit_date,
    v.is_emergency,
    p.pet_id,
    p.name                                    AS pet_name,
    o.owner_id,
    o.full_name                               AS owner_name,
    vet.vet_id,
    u.full_name                               AS vet_name,
    v.complaint,
    v.examination,
    v.weight_kg,
    v.temperature_c,
    v.recommendations,
    v.follow_up_date,
    (SELECT string_agg(dc.name_ru, ', ' ORDER BY vd.is_primary DESC, dc.name_ru)
       FROM visit_diagnoses vd
       JOIN diagnosis_catalog dc ON dc.diagnosis_id = vd.diagnosis_id
      WHERE vd.visit_id = v.visit_id)         AS diagnoses,
    (SELECT COALESCE(SUM(vs.quantity * vs.unit_price), 0)
       FROM visit_services vs WHERE vs.visit_id = v.visit_id) AS services_amount,
    (SELECT COALESCE(SUM(pr.quantity * pr.unit_price), 0)
       FROM prescriptions pr WHERE pr.visit_id = v.visit_id)  AS medications_amount,
    i.invoice_id,
    i.invoice_no,
    i.status                                  AS invoice_status,
    i.total                                   AS invoice_total
FROM visits v
JOIN pets p           ON p.pet_id = v.pet_id
JOIN owners o         ON o.owner_id = p.owner_id
JOIN veterinarians vet ON vet.vet_id = v.vet_id
JOIN users u          ON u.user_id = vet.user_id
LEFT JOIN invoices i  ON i.visit_id = v.visit_id;

-- -----------------------------------------------------------------------------
-- 3. Veterinarian schedule
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_vet_schedule AS
SELECT
    a.appointment_id,
    a.scheduled_at,
    a.duration_minutes,
    (a.scheduled_at + make_interval(mins => a.duration_minutes)) AS ends_at,
    a.status,
    a.reason,
    a.vet_id,
    u.full_name  AS vet_name,
    vet.room_number,
    p.pet_id,
    p.name       AS pet_name,
    sp.name_ru   AS species,
    o.owner_id,
    o.full_name  AS owner_name,
    o.phone      AS owner_phone,
    v.visit_id
FROM appointments a
JOIN veterinarians vet ON vet.vet_id = a.vet_id
JOIN users u           ON u.user_id = vet.user_id
JOIN pets p            ON p.pet_id = a.pet_id
JOIN species sp        ON sp.species_id = p.species_id
JOIN owners o          ON o.owner_id = p.owner_id
LEFT JOIN visits v     ON v.appointment_id = a.appointment_id;

-- -----------------------------------------------------------------------------
-- 4. Vaccination status: latest shot per pet+vaccine and whether it is due
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_vaccination_status AS
WITH latest AS (
    SELECT DISTINCT ON (vc.pet_id, vc.vaccine_id)
           vc.pet_id, vc.vaccine_id, vc.administered_on, vc.next_due_on, vc.batch_number
    FROM vaccinations vc
    ORDER BY vc.pet_id, vc.vaccine_id, vc.administered_on DESC
)
SELECT
    l.pet_id,
    p.name        AS pet_name,
    o.owner_id,
    o.full_name   AS owner_name,
    o.phone       AS owner_phone,
    vac.vaccine_id,
    vac.name_ru   AS vaccine,
    vac.disease,
    l.administered_on,
    l.next_due_on,
    (l.next_due_on - CURRENT_DATE) AS days_left,
    CASE
        WHEN l.next_due_on IS NULL              THEN 'не требуется'
        WHEN l.next_due_on < CURRENT_DATE       THEN 'просрочена'
        WHEN l.next_due_on <= CURRENT_DATE + 30 THEN 'скоро'
        ELSE 'актуальна'
    END AS state
FROM latest l
JOIN pets p     ON p.pet_id = l.pet_id
JOIN owners o   ON o.owner_id = p.owner_id
JOIN vaccines vac ON vac.vaccine_id = l.vaccine_id;

-- -----------------------------------------------------------------------------
-- 5. Accounts receivable
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_outstanding_invoices AS
SELECT
    i.invoice_id,
    i.invoice_no,
    i.issued_at,
    i.due_date,
    i.status,
    i.total,
    i.paid_amount,
    (i.total - i.paid_amount)           AS balance_due,
    GREATEST(CURRENT_DATE - i.due_date, 0) AS days_overdue,
    o.owner_id,
    o.full_name                         AS owner_name,
    o.phone                             AS owner_phone,
    p.name                              AS pet_name
FROM invoices i
JOIN owners o      ON o.owner_id = i.owner_id
LEFT JOIN visits v ON v.visit_id = i.visit_id
LEFT JOIN pets p   ON p.pet_id = v.pet_id
WHERE i.status IN ('issued', 'partially_paid');

-- -----------------------------------------------------------------------------
-- 6. Owner balance (one row per client)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_owner_balance AS
SELECT
    o.owner_id,
    o.full_name,
    o.phone,
    count(DISTINCT p.pet_id)                              AS pets_count,
    count(DISTINCT i.invoice_id)                          AS invoices_count,
    COALESCE(SUM(i.total), 0)                             AS billed_total,
    COALESCE(SUM(i.paid_amount), 0)                       AS paid_total,
    COALESCE(SUM(i.total - i.paid_amount)
             FILTER (WHERE i.status IN ('issued','partially_paid')), 0) AS balance_due
FROM owners o
LEFT JOIN pets p     ON p.owner_id = o.owner_id
LEFT JOIN invoices i ON i.owner_id = o.owner_id AND i.status <> 'cancelled'
GROUP BY o.owner_id, o.full_name, o.phone;

-- -----------------------------------------------------------------------------
-- 7. Revenue by month
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_revenue_monthly AS
SELECT
    date_trunc('month', pm.paid_at)::date AS month,
    count(DISTINCT pm.invoice_id)         AS invoices_paid,
    count(*)                              AS payments_count,
    SUM(pm.amount)                        AS revenue,
    SUM(pm.amount) FILTER (WHERE pm.method = 'cash') AS cash,
    SUM(pm.amount) FILTER (WHERE pm.method = 'card') AS card,
    round(AVG(pm.amount), 2)              AS avg_payment
FROM payments pm
GROUP BY 1;

-- -----------------------------------------------------------------------------
-- 8. Service popularity / revenue contribution
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_service_stats AS
SELECT
    s.service_id,
    s.code,
    s.name_ru,
    s.category,
    s.price,
    COALESCE(SUM(vs.quantity), 0)                    AS times_rendered,
    COALESCE(SUM(vs.quantity * vs.unit_price), 0)    AS revenue,
    count(DISTINCT vs.visit_id)                      AS visits_count
FROM services s
LEFT JOIN visit_services vs ON vs.service_id = s.service_id
GROUP BY s.service_id, s.code, s.name_ru, s.category, s.price;

-- -----------------------------------------------------------------------------
-- 9. Veterinarian workload
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_vet_workload AS
SELECT
    vet.vet_id,
    u.full_name                                  AS vet_name,
    vet.specialization,
    count(DISTINCT v.visit_id)                   AS visits_count,
    count(DISTINCT v.pet_id)                     AS unique_patients,
    count(DISTINCT a.appointment_id) FILTER (WHERE a.status = 'no_show') AS no_shows,
    COALESCE(SUM(i.total), 0)                    AS revenue_generated
FROM veterinarians vet
JOIN users u            ON u.user_id = vet.user_id
LEFT JOIN visits v      ON v.vet_id = vet.vet_id
LEFT JOIN appointments a ON a.vet_id = vet.vet_id
LEFT JOIN invoices i    ON i.visit_id = v.visit_id AND i.status <> 'cancelled'
GROUP BY vet.vet_id, u.full_name, vet.specialization;

-- -----------------------------------------------------------------------------
-- 10. Reminders: vaccinations due + planned examinations, in one feed
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_reminders AS
SELECT
    'vaccination'::text AS kind,
    vs.pet_id,
    vs.pet_name,
    vs.owner_name,
    vs.owner_phone,
    vs.vaccine          AS subject,
    vs.next_due_on      AS due_date,
    vs.state            AS state
FROM v_vaccination_status vs
WHERE vs.next_due_on IS NOT NULL
  AND vs.next_due_on <= CURRENT_DATE + 30
UNION ALL
SELECT
    'examination',
    se.pet_id,
    p.name,
    o.full_name,
    o.phone,
    se.exam_type,
    se.due_date,
    se.status::text
FROM scheduled_exams se
JOIN pets p   ON p.pet_id = se.pet_id
JOIN owners o ON o.owner_id = p.owner_id
WHERE se.status IN ('planned', 'overdue')
  AND se.due_date <= CURRENT_DATE + 30;

-- -----------------------------------------------------------------------------
-- 11. Stock alerts
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_stock_alerts AS
SELECT
    m.medication_id,
    m.name_ru,
    m.form,
    m.stock_qty,
    m.reorder_level,
    m.expiry_date,
    CASE
        WHEN m.expiry_date IS NOT NULL AND m.expiry_date < CURRENT_DATE THEN 'просрочен'
        WHEN m.stock_qty = 0                                            THEN 'нет в наличии'
        WHEN m.stock_qty <= m.reorder_level                             THEN 'мало'
        WHEN m.expiry_date IS NOT NULL
             AND m.expiry_date <= CURRENT_DATE + 60                     THEN 'истекает срок'
    END AS alert
FROM medications m
WHERE m.is_active
  AND (m.stock_qty <= m.reorder_level
       OR (m.expiry_date IS NOT NULL AND m.expiry_date <= CURRENT_DATE + 60));

-- -----------------------------------------------------------------------------
-- 12. Materialized view: clinic KPI snapshot for the dashboard.
--     Heavy aggregation computed once and refreshed on demand:
--         REFRESH MATERIALIZED VIEW mv_clinic_kpi;
-- -----------------------------------------------------------------------------
DROP MATERIALIZED VIEW IF EXISTS mv_clinic_kpi;
CREATE MATERIALIZED VIEW mv_clinic_kpi AS
SELECT
    date_trunc('month', v.visit_date)::date              AS month,
    count(*)                                            AS visits,
    count(*) FILTER (WHERE v.is_emergency)              AS emergencies,
    count(DISTINCT v.pet_id)                            AS patients,
    count(DISTINCT p.owner_id)                          AS clients,
    COALESCE(SUM(i.total), 0)                           AS billed,
    COALESCE(SUM(i.paid_amount), 0)                     AS collected,
    round(COALESCE(AVG(i.total), 0), 2)                 AS avg_bill
FROM visits v
JOIN pets p          ON p.pet_id = v.pet_id
LEFT JOIN invoices i ON i.visit_id = v.visit_id AND i.status <> 'cancelled'
GROUP BY 1
ORDER BY 1;

CREATE UNIQUE INDEX IF NOT EXISTS idx_mv_clinic_kpi_month ON mv_clinic_kpi(month);

COMMIT;
