-- =============================================================================
-- PawCare - queries/03_transactions.sql
-- Transactions and ACID.
-- Run:  psql -d pawcare -f sql/queries/03_transactions.sql
-- NOTE: do NOT use -v ON_ERROR_STOP=1 here - section 2 deliberately raises
--       an error to demonstrate ROLLBACK.
--
-- A = Atomicity    - all statements succeed, or none of them do
-- C = Consistency  - constraints and triggers keep the data valid
-- I = Isolation    - concurrent transactions do not see each other's drafts
-- D = Durability   - after COMMIT the data survives a crash (WAL)
-- =============================================================================

\echo ''
\echo '############ 1. ATOMICITY: successful transaction (COMMIT) ############'
\echo 'Booking an appointment AND creating a follow-up reminder must happen together.'

BEGIN;

    SELECT sp_book_appointment(
        (SELECT pet_id FROM pets WHERE name = 'Рекс' LIMIT 1),
        1,
        -- two days from now at 09:00, skipping Sunday (the clinic is closed)
        date_trunc('day', LOCALTIMESTAMP) + INTERVAL '2 days'
            + CASE WHEN EXTRACT(dow FROM LOCALTIMESTAMP + INTERVAL '2 days') = 0
                   THEN INTERVAL '1 day' ELSE INTERVAL '0 day' END
            + INTERVAL '9 hours',
        30,
        'Демонстрация транзакции: плановый осмотр',
        5
    ) AS new_appointment_id;

    INSERT INTO scheduled_exams (pet_id, exam_type, due_date, created_by, notes)
    VALUES ((SELECT pet_id FROM pets WHERE name = 'Рекс' LIMIT 1),
            'Контроль после демонстрационного приёма',
            CURRENT_DATE + 16, 5, 'Создано внутри транзакции');

    SELECT count(*) AS exams_inside_tx FROM scheduled_exams
     WHERE notes = 'Создано внутри транзакции';

COMMIT;

\echo '--> COMMIT: both rows are now visible to everyone'
SELECT count(*) AS exams_after_commit FROM scheduled_exams
 WHERE notes = 'Создано внутри транзакции';


\echo ''
\echo '############ 2. ATOMICITY: failed transaction (ROLLBACK) ############'
\echo 'We try to overpay an invoice. The second statement raises an error,'
\echo 'so the first INSERT must disappear as well.'

SELECT invoice_id, invoice_no, total, paid_amount, status
FROM invoices
WHERE status = 'issued'
ORDER BY invoice_id
LIMIT 1 \gset inv_

\echo 'Invoice chosen for the experiment:'
SELECT :inv_invoice_id AS invoice_id, :'inv_invoice_no' AS invoice_no;

BEGIN;
    -- a legal partial payment
    SELECT sp_register_payment(:inv_invoice_id, 100, 'cash', 5) AS payment_1;

    -- and now an illegal one: far more than the remaining balance
    SELECT sp_register_payment(:inv_invoice_id, 999999, 'cash', 5) AS payment_2;
COMMIT;

\echo '--> the transaction was aborted; the 100 KGS payment is NOT in the table:'
SELECT invoice_id, total, paid_amount, status FROM invoices WHERE invoice_id = :inv_invoice_id;
SELECT count(*) AS payments_of_that_invoice FROM payments WHERE invoice_id = :inv_invoice_id;


\echo ''
\echo '############ 3. SAVEPOINT: partial rollback ############'
BEGIN;
    INSERT INTO owners (full_name, phone, city)
    VALUES ('Тестовый Клиент Один', '+996 555 999001', 'Бишкек');

    SAVEPOINT after_first_client;

    INSERT INTO owners (full_name, phone, city)
    VALUES ('Тестовый Клиент Два', '+996 555 999002', 'Бишкек');

    -- we changed our mind about the second client only
    ROLLBACK TO SAVEPOINT after_first_client;

    SELECT full_name FROM owners WHERE phone LIKE '+996 555 99900%' ORDER BY full_name;
COMMIT;

\echo '--> only the first client survived:'
SELECT full_name, phone FROM owners WHERE phone LIKE '+996 555 99900%';

-- clean up the demo rows
DELETE FROM owners WHERE phone LIKE '+996 555 99900%';
DELETE FROM scheduled_exams WHERE notes = 'Создано внутри транзакции';
DELETE FROM appointments WHERE reason = 'Демонстрация транзакции: плановый осмотр';


\echo ''
\echo '############ 4. CONSISTENCY: triggers keep money correct ############'
\echo 'invoices.total and invoices.paid_amount are never written by hand -'
\echo 'they are recalculated by triggers. Proof: the stored values always'
\echo 'match the sum of the lines and the sum of the payments.'

SELECT count(*) AS invoices_with_wrong_total
FROM invoices i
WHERE i.subtotal <> COALESCE((SELECT SUM(line_total) FROM invoice_items WHERE invoice_id = i.invoice_id), 0)
   OR i.paid_amount <> COALESCE((SELECT SUM(amount)   FROM payments      WHERE invoice_id = i.invoice_id), 0);
\echo '(must be 0)'


\echo ''
\echo '############ 5. ROW LOCKING: SELECT ... FOR UPDATE ############'
\echo 'sp_register_payment() locks the invoice row before reading the balance,'
\echo 'so two cashiers cannot both see "unpaid" and both accept full payment.'

BEGIN;
    SELECT invoice_id, total, paid_amount
    FROM invoices
    WHERE invoice_id = :inv_invoice_id
    FOR UPDATE;          -- another transaction doing the same will wait here
    \echo '(row is locked until COMMIT/ROLLBACK)'
ROLLBACK;


\echo ''
\echo '######################################################################'
\echo '# 6. ISOLATION - run this part in TWO psql windows side by side       '
\echo '######################################################################'
\echo '#                                                                     '
\echo '# --- READ COMMITTED (PostgreSQL default) ---------------------------  '
\echo '# session A:  BEGIN;                                                   '
\echo '#             SELECT stock_qty FROM medications WHERE medication_id=1;  '
\echo '# session B:  UPDATE medications SET stock_qty = stock_qty - 10         '
\echo '#              WHERE medication_id = 1;   -- autocommit                 '
\echo '# session A:  SELECT stock_qty FROM medications WHERE medication_id=1;  '
\echo '#             -- the value CHANGED inside one transaction               '
\echo '#             --> non-repeatable read                                   '
\echo '#             COMMIT;                                                  '
\echo '#                                                                     '
\echo '# --- REPEATABLE READ -------------------------------------------------'
\echo '# session A:  BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;        '
\echo '#             SELECT stock_qty FROM medications WHERE medication_id=1;  '
\echo '# session B:  UPDATE medications SET stock_qty = stock_qty - 10         '
\echo '#              WHERE medication_id = 1;                                 '
\echo '# session A:  SELECT stock_qty FROM medications WHERE medication_id=1;  '
\echo '#             -- SAME value: A works with its own snapshot              '
\echo '#             COMMIT;                                                  '
\echo '#                                                                     '
\echo '# --- WRITE CONFLICT in REPEATABLE READ --------------------------------'
\echo '# session A:  BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;        '
\echo '#             UPDATE medications SET stock_qty = 100 WHERE medication_id=1;'
\echo '# session B:  BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;        '
\echo '#             UPDATE medications SET stock_qty = 200 WHERE medication_id=1;'
\echo '#             -- B waits for A                                          '
\echo '# session A:  COMMIT;                                                   '
\echo '#             -- B gets: ERROR could not serialize access due to        '
\echo '#             --         concurrent update   -> B must retry            '
\echo '######################################################################'

\echo ''
\echo '############ 7. DURABILITY ############'
SELECT name, setting, short_desc
FROM pg_settings
WHERE name IN ('fsync', 'synchronous_commit', 'wal_level', 'full_page_writes');
\echo 'With fsync=on and synchronous_commit=on every COMMIT is flushed to the'
\echo 'write-ahead log before the client is told "COMMIT", so a power failure'
\echo 'right after COMMIT cannot lose the transaction.'
