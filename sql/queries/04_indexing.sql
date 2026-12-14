-- =============================================================================
-- PawCare - queries/04_indexing.sql
-- Indexes and query plans: measured, not guessed.
-- Run:  psql -d pawcare -f sql/queries/04_indexing.sql
--
-- Each experiment: run the query WITHOUT the index, then WITH it, and compare
-- the plan node (Seq Scan vs Index Scan) and the execution time.
-- =============================================================================

\timing on
ANALYZE;

\echo ''
\echo '========== 0. What indexes do we have, and how big are they? =========='
SELECT c.relname                       AS index_name,
       t.relname                       AS table_name,
       pg_size_pretty(pg_relation_size(c.oid)) AS size,
       idx.idx_scan                    AS times_used
FROM pg_class c
JOIN pg_index i      ON i.indexrelid = c.oid
JOIN pg_class t      ON t.oid = i.indrelid
JOIN pg_namespace n  ON n.oid = c.relnamespace
LEFT JOIN pg_stat_user_indexes idx ON idx.indexrelid = c.oid
WHERE n.nspname = 'public' AND c.relkind = 'i'
ORDER BY pg_relation_size(c.oid) DESC
LIMIT 15;

SELECT pg_size_pretty(pg_database_size(current_database())) AS database_size;


\echo ''
\echo '========== 1. Medical history of one pet =========='
\echo '--- 1a. WITHOUT the index (dropped on purpose) ---'
DROP INDEX IF EXISTS idx_visits_pet_date;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT visit_id, visit_date, complaint
FROM visits
WHERE pet_id = 7
ORDER BY visit_date DESC
LIMIT 20;

\echo '--- 1b. WITH the composite index (pet_id, visit_date DESC) ---'
CREATE INDEX idx_visits_pet_date ON visits(pet_id, visit_date DESC);
ANALYZE visits;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT visit_id, visit_date, complaint
FROM visits
WHERE pet_id = 7
ORDER BY visit_date DESC
LIMIT 20;
\echo '>>> full scan of the whole table  ==>  index scan.'
\echo '>>> Watch "Buffers: shared hit": hundreds of pages become a handful.'


\echo ''
\echo '========== 2. Doctor schedule for one day =========='
\echo '--- 2a. WITHOUT the index ---'
DROP INDEX IF EXISTS idx_appointments_vet_time;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT appointment_id, scheduled_at, status
FROM appointments
WHERE vet_id = 2
  AND scheduled_at >= CURRENT_DATE - 30
  AND scheduled_at <  CURRENT_DATE - 29;

\echo '--- 2b. WITH the index ---'
CREATE INDEX idx_appointments_vet_time ON appointments(vet_id, scheduled_at);
ANALYZE appointments;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT appointment_id, scheduled_at, status
FROM appointments
WHERE vet_id = 2
  AND scheduled_at >= CURRENT_DATE - 30
  AND scheduled_at <  CURRENT_DATE - 29;


\echo ''
\echo '========== 3. PARTIAL index: only unpaid invoices =========='
\echo 'The receivables report only ever looks at unpaid invoices, so the index'
\echo 'stores only those rows (WHERE status IN (...)) and stays tiny.'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*)
FROM invoices
WHERE status IN ('issued', 'partially_paid')
  AND due_date < CURRENT_DATE - 300;

\echo '--- the same query without the partial index ---'
DROP INDEX IF EXISTS idx_invoices_unpaid;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*)
FROM invoices
WHERE status IN ('issued', 'partially_paid')
  AND due_date < CURRENT_DATE - 300;

CREATE INDEX idx_invoices_unpaid ON invoices(due_date, owner_id)
    WHERE status IN ('issued', 'partially_paid');
ANALYZE invoices;

SELECT pg_size_pretty(pg_relation_size('idx_invoices_unpaid')) AS partial_index_size,
       pg_size_pretty(pg_relation_size('invoices'))            AS table_size;
\echo '>>> The partial index covers ~15% of the rows and is ~27x smaller'
\echo '>>> than the table, yet it answers the whole report.'


\echo ''
\echo '========== 4. TRIGRAM index for substring search (ILIKE %...%) =========='
\echo 'A B-tree index cannot help with a leading wildcard; GIN + pg_trgm can.'
\echo '--- 4a. WITHOUT the trigram index ---'
DROP INDEX IF EXISTS idx_owners_name_trgm;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT owner_id, full_name FROM owners WHERE full_name ILIKE '%сан%';

\echo '--- 4b. WITH the trigram index ---'
CREATE INDEX idx_owners_name_trgm ON owners USING gin (full_name gin_trgm_ops);
ANALYZE owners;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT owner_id, full_name FROM owners WHERE full_name ILIKE '%сан%';

\echo '--- 4c. the same query with sequential scan disabled ---'
\echo 'owners has only a few hundred rows and fits in 6 pages, so the planner is'
\echo 'RIGHT to prefer Seq Scan: reading 6 pages is cheaper than an index lookup.'
\echo 'Forcing the index proves it works and would win on a big table:'
SET enable_seqscan = off;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT owner_id, full_name FROM owners WHERE full_name ILIKE '%сан%';
RESET enable_seqscan;
\echo '>>> Lesson: an index is not automatically faster. Always measure.'


\echo ''
\echo '========== 5. GIN index over JSONB (audit trail) =========='
\echo 'Highly selective JSONB condition over ~50 000 audit records:'
\echo '"were there any payments made through insurance?"'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*)
FROM audit_log
WHERE new_data @> '{"method": "insurance"}'::jsonb;

\echo '--- the same question without the GIN index ---'
DROP INDEX IF EXISTS idx_audit_new_data;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*)
FROM audit_log
WHERE new_data @> '{"method": "insurance"}'::jsonb;
CREATE INDEX idx_audit_new_data ON audit_log USING gin (new_data);
ANALYZE audit_log;
\echo '>>> GIN answers from the index alone; without it PostgreSQL has to read'
\echo '>>> and de-serialize every JSONB document in the table.'


\echo ''
\echo '========== 6. INDEX ONLY SCAN =========='
\echo 'All the columns the query needs are in the index, so PostgreSQL never'
\echo 'touches the table itself.'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT pet_id, count(*) FROM visits GROUP BY pet_id ORDER BY pet_id LIMIT 10;


\echo ''
\echo '========== 7. A JOIN-heavy report: plan of the monthly revenue query =========='
EXPLAIN (ANALYZE, COSTS OFF)
SELECT date_trunc('month', p.paid_at)::date AS month,
       SUM(p.amount) AS revenue,
       count(DISTINCT i.owner_id) AS clients
FROM payments p
JOIN invoices i ON i.invoice_id = p.invoice_id
GROUP BY 1
ORDER BY 1;


\echo ''
\echo '========== 8. Index usage statistics after all of the above =========='
SELECT relname AS table_name,
       indexrelname AS index_name,
       idx_scan   AS index_scans,
       seq_scan   AS table_seq_scans
FROM pg_stat_user_indexes
JOIN pg_stat_user_tables USING (relid, relname)
WHERE idx_scan > 0
ORDER BY idx_scan DESC
LIMIT 15;

\echo ''
\echo 'Unused indexes (candidates for removal - every index slows down writes):'
SELECT relname AS table_name, indexrelname AS index_name,
       pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_stat_user_indexes
WHERE idx_scan = 0
ORDER BY pg_relation_size(indexrelid) DESC;

\timing off
