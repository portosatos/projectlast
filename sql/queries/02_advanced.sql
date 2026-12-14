-- =============================================================================
-- PawCare - queries/02_advanced.sql
-- Advanced SQL: subqueries, correlated subqueries, CTE, recursive CTE,
--               window functions, LATERAL, GROUPING SETS, set operations,
--               JSONB queries over the audit trail.
-- Run:  psql -d pawcare -f sql/queries/02_advanced.sql
-- =============================================================================

\echo '=== A1. Клиенты, чей средний чек выше среднего по клинике (подзапрос в WHERE) ==='
SELECT o.full_name,
       count(i.invoice_id)          AS invoices,
       round(AVG(i.total), 2)       AS avg_bill
FROM owners o
JOIN invoices i ON i.owner_id = o.owner_id AND i.status <> 'cancelled'
GROUP BY o.owner_id, o.full_name
HAVING AVG(i.total) > (SELECT AVG(total) FROM invoices WHERE status <> 'cancelled')
ORDER BY avg_bill DESC;

\echo '=== A2. Последний визит каждого пациента (коррелированный подзапрос) ==='
SELECT p.name AS pet,
       o.full_name AS owner,
       (SELECT max(v.visit_date)
          FROM visits v
         WHERE v.pet_id = p.pet_id)                AS last_visit,
       (SELECT count(*)
          FROM visits v
         WHERE v.pet_id = p.pet_id)                AS visits_total,
       (SELECT dc.name_ru
          FROM visits v
          JOIN visit_diagnoses vd ON vd.visit_id = v.visit_id AND vd.is_primary
          JOIN diagnosis_catalog dc ON dc.diagnosis_id = vd.diagnosis_id
         WHERE v.pet_id = p.pet_id
         ORDER BY v.visit_date DESC
         LIMIT 1)                                 AS last_diagnosis
FROM pets p
JOIN owners o ON o.owner_id = p.owner_id
ORDER BY last_visit DESC NULLS LAST;

\echo '=== A3. Животные, которым НИ РАЗУ не делали прививку от бешенства (NOT EXISTS) ==='
SELECT p.pet_id, p.name, s.name_ru AS species, o.full_name AS owner, o.phone
FROM pets p
JOIN species s ON s.species_id = p.species_id
JOIN owners  o ON o.owner_id = p.owner_id
WHERE p.is_active
  AND NOT EXISTS (
        SELECT 1
        FROM vaccinations vc
        JOIN vaccines vx ON vx.vaccine_id = vc.vaccine_id
        WHERE vc.pet_id = p.pet_id
          AND vx.disease ILIKE '%бешенств%'
  )
ORDER BY p.name;

\echo '=== A4. ТОП-3 услуги в каждой категории (оконная функция RANK) ==='
WITH ranked AS (
    SELECT s.category,
           s.name_ru,
           SUM(vs.quantity * vs.unit_price) AS revenue,
           RANK() OVER (PARTITION BY s.category
                        ORDER BY SUM(vs.quantity * vs.unit_price) DESC) AS rnk
    FROM services s
    JOIN visit_services vs ON vs.service_id = s.service_id
    GROUP BY s.category, s.name_ru
)
SELECT category, rnk, name_ru, revenue
FROM ranked
WHERE rnk <= 3
ORDER BY category, rnk;

\echo '=== A5. Динамика выручки: нарастающий итог и рост к прошлому месяцу (LAG, SUM OVER) ==='
WITH monthly AS (
    SELECT date_trunc('month', paid_at)::date AS month,
           SUM(amount)                        AS revenue
    FROM payments
    GROUP BY 1
)
SELECT to_char(month, 'YYYY-MM')                                    AS month,
       revenue,
       SUM(revenue)  OVER (ORDER BY month)                          AS running_total,
       LAG(revenue)  OVER (ORDER BY month)                          AS prev_month,
       round(100.0 * (revenue - LAG(revenue) OVER (ORDER BY month))
             / NULLIF(LAG(revenue) OVER (ORDER BY month), 0), 1)    AS growth_pct,
       round(AVG(revenue) OVER (ORDER BY month
                                ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS moving_avg_3m
FROM monthly
ORDER BY month;

\echo '=== A6. Рейтинг клиентов по сумме оплат с децилями (NTILE, DENSE_RANK) ==='
SELECT DENSE_RANK() OVER (ORDER BY SUM(pm.amount) DESC) AS rank,
       o.full_name,
       SUM(pm.amount)                                   AS paid,
       NTILE(4) OVER (ORDER BY SUM(pm.amount) DESC)     AS quartile,
       round(100.0 * SUM(pm.amount) / SUM(SUM(pm.amount)) OVER (), 2) AS share_pct
FROM payments pm
JOIN invoices i ON i.invoice_id = pm.invoice_id
JOIN owners  o  ON o.owner_id = i.owner_id
GROUP BY o.owner_id, o.full_name
ORDER BY paid DESC;

\echo '=== A7. Для каждого врача - три последних визита (LATERAL JOIN) ==='
SELECT u.full_name AS vet, last_visits.visit_date, last_visits.pet_name
FROM veterinarians vet
JOIN users u ON u.user_id = vet.user_id
CROSS JOIN LATERAL (
    SELECT v.visit_date, p.name AS pet_name
    FROM visits v
    JOIN pets p ON p.pet_id = v.pet_id
    WHERE v.vet_id = vet.vet_id
    ORDER BY v.visit_date DESC
    LIMIT 3
) AS last_visits
ORDER BY vet, last_visits.visit_date DESC;

\echo '=== A8. Отчёт с промежуточными итогами (ROLLUP) ==='
SELECT COALESCE(s.category, 'ИТОГО')            AS category,
       COALESCE(to_char(date_trunc('month', v.visit_date), 'YYYY-MM'), 'все месяцы') AS month,
       SUM(vs.quantity * vs.unit_price)         AS revenue
FROM visit_services vs
JOIN services s ON s.service_id = vs.service_id
JOIN visits v   ON v.visit_id = vs.visit_id
WHERE v.visit_date >= CURRENT_DATE - 90
GROUP BY ROLLUP (s.category, date_trunc('month', v.visit_date))
ORDER BY category, month;

\echo '=== A9. Календарь последних 12 месяцев, включая месяцы без визитов (РЕКУРСИВНЫЙ CTE) ==='
WITH RECURSIVE months(month) AS (
    SELECT date_trunc('month', CURRENT_DATE - INTERVAL '11 months')::date
    UNION ALL
    SELECT (month + INTERVAL '1 month')::date
    FROM months
    WHERE month < date_trunc('month', CURRENT_DATE)::date
)
SELECT to_char(m.month, 'YYYY-MM')              AS month,
       COALESCE(k.visits, 0)                    AS visits,
       COALESCE(k.billed, 0)                    AS billed,
       COALESCE(k.collected, 0)                 AS collected
FROM months m
LEFT JOIN mv_clinic_kpi k ON k.month = m.month
ORDER BY m.month;

\echo '=== A10. Сегментация клиентов по активности (CTE + CASE + подзапрос) ==='
WITH activity AS (
    SELECT o.owner_id,
           o.full_name,
           count(DISTINCT v.visit_id)                         AS visits,
           max(v.visit_date)::date                            AS last_visit,
           COALESCE(SUM(i.paid_amount), 0)                    AS paid
    FROM owners o
    LEFT JOIN pets p     ON p.owner_id = o.owner_id
    LEFT JOIN visits v   ON v.pet_id = p.pet_id
    LEFT JOIN invoices i ON i.visit_id = v.visit_id
    GROUP BY o.owner_id, o.full_name
)
SELECT full_name, visits, last_visit, paid,
       CASE
           WHEN visits = 0                                   THEN 'новый / без визитов'
           WHEN last_visit < CURRENT_DATE - 180              THEN 'потерянный'
           WHEN visits >= 100                                THEN 'VIP'
           WHEN visits >= 40                                 THEN 'постоянный'
           ELSE                                                   'обычный'
       END AS segment
FROM activity
ORDER BY paid DESC;

\echo '=== A11. Сравнение двух периодов через UNION ALL + EXCEPT ==='
-- Услуги, которые оказывались 90 дней назад, но перестали оказываться сейчас:
SELECT s.name_ru AS "услуга пропала из оказанных"
FROM (
    SELECT DISTINCT vs.service_id
    FROM visit_services vs JOIN visits v ON v.visit_id = vs.visit_id
    WHERE v.visit_date BETWEEN CURRENT_DATE - 180 AND CURRENT_DATE - 90
    EXCEPT
    SELECT DISTINCT vs.service_id
    FROM visit_services vs JOIN visits v ON v.visit_id = vs.visit_id
    WHERE v.visit_date > CURRENT_DATE - 90
) gone
JOIN services s ON s.service_id = gone.service_id
ORDER BY 1;

\echo '=== A12. Пациенты с хроническим течением: один диагноз 2+ раза (GROUP BY + HAVING + IN) ==='
SELECT p.name AS pet, o.full_name AS owner, dc.name_ru AS diagnosis, count(*) AS episodes
FROM visits v
JOIN visit_diagnoses vd   ON vd.visit_id = v.visit_id
JOIN diagnosis_catalog dc ON dc.diagnosis_id = vd.diagnosis_id
JOIN pets p               ON p.pet_id = v.pet_id
JOIN owners o             ON o.owner_id = p.owner_id
WHERE dc.category NOT IN ('Профилактика')
GROUP BY p.name, o.full_name, dc.name_ru
HAVING count(*) >= 8
ORDER BY episodes DESC
LIMIT 15;

\echo '=== A13. Аудит: кто и когда менял счета (запрос по JSONB) ==='
SELECT al.changed_at,
       al.action,
       al.changed_by,
       al.record_id                       AS invoice_id,
       al.old_data ->> 'status'           AS status_before,
       al.new_data ->> 'status'           AS status_after,
       (al.new_data ->> 'paid_amount')::numeric AS paid_after
FROM audit_log al
WHERE al.table_name = 'invoices'
  AND al.action = 'UPDATE'
  AND al.new_data @> '{"status": "paid"}'::jsonb
ORDER BY al.changed_at DESC
LIMIT 10;

\echo '=== A14. Среднее время между визитами пациента (оконная функция по интервалам) ==='
WITH gaps AS (
    SELECT v.pet_id,
           v.visit_date,
           v.visit_date - LAG(v.visit_date) OVER (PARTITION BY v.pet_id ORDER BY v.visit_date) AS gap
    FROM visits v
)
SELECT p.name AS pet,
       count(g.gap)                                  AS intervals,
       justify_interval(AVG(g.gap))                  AS avg_gap,
       justify_interval(MIN(g.gap))                  AS min_gap
FROM gaps g
JOIN pets p ON p.pet_id = g.pet_id
WHERE g.gap IS NOT NULL
GROUP BY p.name
ORDER BY AVG(g.gap)
LIMIT 10;

\echo '=== A15. Доля отменённых и неявок по врачам (ANY/ALL + агрегация) ==='
SELECT u.full_name AS vet,
       count(*)                                                        AS total,
       count(*) FILTER (WHERE a.status = 'cancelled')                  AS cancelled,
       count(*) FILTER (WHERE a.status = 'no_show')                    AS no_show,
       round(100.0 * count(*) FILTER (WHERE a.status = 'no_show') / count(*), 1) AS no_show_pct
FROM appointments a
JOIN veterinarians vet ON vet.vet_id = a.vet_id
JOIN users u           ON u.user_id = vet.user_id
GROUP BY u.full_name
HAVING count(*) > ALL (SELECT 50)
ORDER BY no_show_pct DESC;
