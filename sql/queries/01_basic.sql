-- =============================================================================
-- PawCare - queries/01_basic.sql
-- Basic SQL: filtering, sorting, aggregates, GROUP BY / HAVING, all JOIN types.
-- Run:  psql -d pawcare -f sql/queries/01_basic.sql
-- =============================================================================

\echo '=== B1. Все активные пациенты с владельцами (INNER JOIN, сортировка) ==='
SELECT p.pet_id,
       p.name            AS pet,
       s.name_ru         AS species,
       b.name_ru         AS breed,
       p.sex,
       fn_pet_age(p.birth_date) AS age,
       o.full_name       AS owner,
       o.phone
FROM pets p
JOIN owners  o ON o.owner_id   = p.owner_id
JOIN species s ON s.species_id = p.species_id
LEFT JOIN breeds b ON b.breed_id = p.breed_id      -- breed may be unknown -> LEFT
WHERE p.is_active
ORDER BY o.full_name, p.name;

\echo '=== B2. Поиск клиента по части имени или телефона (ILIKE) ==='
SELECT owner_id, full_name, phone, city
FROM owners
WHERE full_name ILIKE '%ив%' OR phone LIKE '%2000%'
ORDER BY full_name;

\echo '=== B3. Приёмы на ближайшие 7 дней (фильтр по диапазону дат) ==='
SELECT scheduled_at, vet_name, pet_name, owner_name, status, reason
FROM v_vet_schedule
WHERE scheduled_at >= LOCALTIMESTAMP
  AND scheduled_at <  LOCALTIMESTAMP + INTERVAL '7 days'
ORDER BY scheduled_at
LIMIT 20;

\echo '=== B4. Сколько пациентов каждого вида (COUNT + GROUP BY) ==='
SELECT s.name_ru AS species, count(*) AS pets
FROM pets p
JOIN species s ON s.species_id = p.species_id
GROUP BY s.name_ru
ORDER BY pets DESC;

\echo '=== B5. Средний, минимальный и максимальный чек (AVG/MIN/MAX/SUM) ==='
SELECT count(*)               AS invoices,
       round(AVG(total), 2)   AS avg_bill,
       MIN(total)             AS min_bill,
       MAX(total)             AS max_bill,
       SUM(total)             AS billed_total,
       SUM(paid_amount)       AS collected_total
FROM invoices
WHERE status <> 'cancelled';

\echo '=== B6. Выручка по месяцам (агрегация с группировкой по дате) ==='
SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month,
       count(*)      AS payments,
       SUM(amount)   AS revenue
FROM payments
GROUP BY 1
ORDER BY 1 DESC;

\echo '=== B7. Врачи и количество приёмов (LEFT JOIN: врач без визитов тоже в списке) ==='
SELECT u.full_name          AS vet,
       vet.specialization,
       count(v.visit_id)    AS visits
FROM veterinarians vet
JOIN users u        ON u.user_id = vet.user_id
LEFT JOIN visits v  ON v.vet_id  = vet.vet_id
GROUP BY u.full_name, vet.specialization
ORDER BY visits DESC;

\echo '=== B8. Услуги, оказанные более 100 раз (HAVING) ==='
SELECT s.code,
       s.name_ru,
       SUM(vs.quantity)                  AS times,
       SUM(vs.quantity * vs.unit_price)  AS revenue
FROM services s
JOIN visit_services vs ON vs.service_id = s.service_id
GROUP BY s.code, s.name_ru
HAVING SUM(vs.quantity) > 100
ORDER BY revenue DESC;

\echo '=== B9. Самые частые диагнозы (JOIN трёх таблиц + GROUP BY) ==='
SELECT dc.code,
       dc.name_ru    AS diagnosis,
       dc.category,
       count(*)      AS cases
FROM visit_diagnoses vd
JOIN diagnosis_catalog dc ON dc.diagnosis_id = vd.diagnosis_id
JOIN visits v             ON v.visit_id = vd.visit_id
WHERE v.visit_date >= CURRENT_DATE - 180
GROUP BY dc.code, dc.name_ru, dc.category
ORDER BY cases DESC
LIMIT 10;

\echo '=== B10. Неоплаченные счета с просрочкой ==='
SELECT invoice_no, owner_name, owner_phone, total, paid_amount,
       balance_due, days_overdue
FROM v_outstanding_invoices
WHERE days_overdue > 0
ORDER BY days_overdue DESC, balance_due DESC
LIMIT 15;

\echo '=== B11. Полная медкарта одного пациента (история визитов) ==='
SELECT visit_date::date AS date,
       vet_name,
       diagnoses,
       temperature_c,
       weight_kg,
       invoice_total
FROM v_visit_details
WHERE pet_id = 1
ORDER BY visit_date DESC
LIMIT 15;

\echo '=== B12. Назначения конкретного визита (JOIN + вычисляемое поле) ==='
SELECT m.name_ru        AS medication,
       m.form,
       pr.dosage,
       pr.frequency,
       pr.duration_days,
       pr.quantity,
       pr.unit_price,
       pr.quantity * pr.unit_price AS line_total
FROM prescriptions pr
JOIN medications m ON m.medication_id = pr.medication_id
WHERE pr.visit_id = (SELECT min(visit_id) FROM prescriptions)
ORDER BY m.name_ru;

\echo '=== B13. Животные без единого визита (LEFT JOIN + IS NULL) ==='
SELECT p.pet_id, p.name, o.full_name AS owner
FROM pets p
JOIN owners o      ON o.owner_id = p.owner_id
LEFT JOIN visits v ON v.pet_id = p.pet_id
WHERE v.visit_id IS NULL
ORDER BY p.name;

\echo '=== B14. Структура оплат по способам (FILTER вместо CASE) ==='
SELECT count(*)                                            AS payments,
       SUM(amount)                                         AS total,
       SUM(amount) FILTER (WHERE method = 'cash')          AS cash,
       SUM(amount) FILTER (WHERE method = 'card')          AS card,
       SUM(amount) FILTER (WHERE method = 'bank_transfer') AS transfer
FROM payments;

\echo '=== B15. Загруженность по часам приёма (EXTRACT + GROUP BY) ==='
SELECT EXTRACT(hour FROM scheduled_at)::int AS hour,
       count(*) AS appointments,
       count(*) FILTER (WHERE status = 'no_show') AS no_shows
FROM appointments
GROUP BY 1
ORDER BY 1;

\echo '=== B16. CROSS JOIN: прайс-лист вакцин по видам животных ==='
SELECT s.name_ru AS species, v.name_ru AS vaccine, v.price
FROM species s
CROSS JOIN vaccines v
WHERE v.species_id IS NULL OR v.species_id = s.species_id
ORDER BY s.name_ru, v.name_ru;
