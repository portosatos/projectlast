# 🐾 PawCare — Veterinary Clinic Management System

**AUCA · Software Engineering · Databases (COM-424.1) · Final Project**

Полноценная система управления ветеринарной клиникой: PostgreSQL + веб-приложение
на Flask. Бизнес-логика живёт в базе данных (ограничения, триггеры, хранимые
функции, Row Level Security), приложение — тонкий слой поверх честного SQL,
без ORM.

> **Project summary (EN).** A complete veterinary clinic management system.
> PostgreSQL database of 22 tables in 3NF with enum types, check constraints,
> an `EXCLUDE … USING gist` constraint that makes double-booking a doctor
> impossible, 33 indexes (composite, partial, trigram/GIN, JSONB/GIN),
> 11 views plus a materialized view, 13 triggers and 6 stored procedures that
> implement the clinic's business rules. Access control is enforced twice:
> in the application and in the database itself (four PostgreSQL roles with
> GRANT/REVOKE plus Row Level Security). The web layer is Flask + Jinja2 with
> plain SQL — no ORM, because the SQL is the point of the course.

---

## Содержание

- [Что умеет система](#что-умеет-система)
- [Быстрый старт на macOS](#быстрый-старт-на-macos)
- [Демо-доступы](#демо-доступы)
- [Структура проекта](#структура-проекта)
- [База данных](#база-данных)
- [Разграничение доступа](#разграничение-доступа)
- [Демонстрации SQL](#демонстрации-sql)
- [Резервное копирование](#резервное-копирование)
- [Соответствие требованиям курса](#соответствие-требованиям-курса)

---

## Что умеет система

| Модуль | Возможности |
|--------|-------------|
| **Пользователи и роли** | Регистрация, вход, 4 роли (администратор, ветврач, регистратор, владелец животного), включение/отключение учётных записей, пароли PBKDF2-SHA256 |
| **Клиенты и пациенты** | Карточка клиента с балансом, карточки питомцев: вид, порода, возраст, вес, микрочип, стерилизация, архивирование |
| **Расписание** | Запись на приём с проверкой рабочих часов и **запретом накладок у врача на уровне БД**, отмена, неявка, переход приёма в визит |
| **Медкарты** | Осмотр, температура/вес/пульс, диагнозы из справочника (основной + сопутствующие), рекомендации, дата повторного приёма |
| **Лечение** | Оказанные услуги по прайсу, назначения препаратов с дозировкой и курсом, списание со склада |
| **Профилактика** | Вакцинации с автоматическим расчётом даты ревакцинации, плановые осмотры, лента напоминаний |
| **Финансы** | Формирование счёта из визита одной транзакцией, скидки, частичные оплаты, 4 способа оплаты, дебиторская задолженность |
| **Отчёты** | Выручка по месяцам, KPI клиники (материализованное представление), топ услуг, нагрузка врачей, структура заболеваемости, должники |
| **Аудит** | Журнал всех изменений ключевых таблиц: кто, когда, что было и что стало (JSONB) |

---

## Быстрый старт на macOS

Нужен PostgreSQL 12 или новее и Python 3.8+.

### 1. PostgreSQL

Самый простой путь — **[Postgres.app](https://postgresapp.com)**: скачать,
перетащить в «Программы», запустить, нажать *Initialize*. Ничего собирать
не нужно.

Добавьте `psql` в PATH (один раз):

```bash
echo 'export PATH="/Applications/Postgres.app/Contents/Versions/latest/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

Альтернатива через Homebrew:

```bash
brew install postgresql@16
brew services start postgresql@16
```

### 2. Python

```bash
python3 --version     # если команда не найдена:
xcode-select --install
```

### 3. Установка проекта

```bash
git clone https://github.com/portosatos/projectlast.git
cd projectlast/pawcare
./setup.sh
```

`setup.sh` создаёт базу `pawcare`, загружает схему, индексы, триггеры,
представления, права и демо-данные (14 месяцев работы клиники — загрузка
занимает около минуты), затем ставит Python-зависимости в локальный `.venv`.

### 4. Запуск

```bash
./run.sh
```

Открыть <http://127.0.0.1:5000> и войти как `admin@pawcare.kg` / `pawcare123`.

### Если что-то пошло не так

| Проблема | Решение |
|----------|---------|
| `psql: command not found` | добавить PATH из шага 1 |
| `PostgreSQL server is not running` | запустить Postgres.app или `brew services start postgresql@16` |
| `role "..." does not exist` | `createuser -s $(whoami)` либо `export PGUSER=postgres` |
| `pip install psycopg2-binary` падает | не беда: проект сам переключается на **pg8000** — драйвер на чистом Python, который ставится везде |
| psycopg2 установлен, но падает при подключении | `PAWCARE_DRIVER=pg8000 ./run.sh` — принудительно включает чистый Python |
| порт 5000 занят (AirPlay) | `PORT=5050 ./run.sh` |

Проект сознательно лёгкий: один процесс Python, никакого Node, никакой сборки
фронтенда, никакого Docker. База с демо-данными занимает около 75 МБ.

---

## Демо-доступы

Пароль у всех: **`pawcare123`**

| Роль | Логин | Что видит |
|------|-------|-----------|
| Администратор | `admin@pawcare.kg` | всё, включая отчёты, пользователей и аудит |
| Ветврач, терапевт | `petrova@pawcare.kg` | расписание, медкарты, назначения; **не видит** счета и отчёты |
| Ветврач, хирург | `abdyldaev@pawcare.kg` | то же |
| Регистратор | `reception@pawcare.kg` | клиенты, запись, счета и оплаты; **не ведёт** медкарты |
| Владелец животного | `ivanov@mail.kg` | **только своих** питомцев, визиты и счета |

---

## Структура проекта

```
pawcare/
├── README.md
├── setup.sh                  установка одной командой
├── run.sh                    запуск приложения
├── requirements.txt
├── sql/
│   ├── 01_schema.sql         22 таблицы, enum-типы, ограничения, связи
│   ├── 02_indexes.sql        33 индекса с объяснением, зачем каждый
│   ├── 03_functions_triggers.sql  аудит, пересчёт счетов, склад, 6 процедур
│   ├── 04_views.sql          11 представлений + материализованное
│   ├── 05_security.sql       роли PostgreSQL, GRANT/REVOKE, Row Level Security
│   ├── 06_seed.sql           демо-данные: 14 месяцев работы клиники
│   └── queries/
│       ├── 01_basic.sql         16 базовых запросов
│       ├── 02_advanced.sql      15 продвинутых запросов
│       ├── 03_transactions.sql  ACID: COMMIT, ROLLBACK, SAVEPOINT, изоляция
│       └── 04_indexing.sql      EXPLAIN ANALYZE до и после индексов
├── app/
│   ├── webapp.py             Flask: 36 маршрутов
│   ├── db.py                 слой доступа к БД (psycopg2 / pg8000)
│   ├── security.py           хэширование паролей
│   ├── templates/            22 шаблона Jinja2
│   └── static/style.css
├── backup/
│   ├── backup.sh             pg_dump: custom + plain + schema-only
│   └── restore.sh            pg_restore с проверкой целостности
└── docs/
    ├── er-diagram.svg        ER-диаграмма картинкой (для отчёта и печати)
    ├── ER-diagram.md         та же схема + Mermaid, рисуется прямо на GitHub
    ├── er_diagram_render.py  генератор SVG из метаданных базы
    ├── schema-metadata.json  выгрузка information_schema (вход генератора)
    ├── pawcare.dbml          схема для dbdiagram.io
    ├── normalization.md      разбор 1НФ → 2НФ → 3НФ
    ├── presentation.html     презентация к защите (открывается в браузере)
    ├── demo-script.md        пошаговый сценарий защиты
    └── oracle/               скриншот часов и курсов Oracle MyLearn
```

---

## База данных

### Объём демо-данных

| Таблица | Строк |
|---------|-------|
| Клиенты | 300 |
| Пациенты | ~543 |
| Приёмы | ~7 400 |
| Визиты (медкарты) | ~6 300 |
| Диагнозы в визитах | ~7 800 |
| Назначения | ~6 200 |
| Вакцинации | ~1 200 |
| Счета | ~6 300 |
| Оплаты | ~5 900 |
| Журнал аудита | ~49 000 |

Данные генерируются детерминированно (`setseed`), поэтому у всех участников
команды база получается одинаковой.

### Бизнес-логика в базе

| Механизм | Что делает |
|----------|------------|
| `EXCLUDE USING gist (vet_id WITH =, slot WITH &&)` | врач физически не может быть записан на два пересекающихся приёма |
| `fn_invoice_recalc()` + 2 триггера | `subtotal`, `total`, `paid_amount` и статус счёта пересчитываются автоматически |
| `fn_dispense_medication()` | выдача препарата списывает его со склада, при нехватке — откат всей операции |
| `fn_vaccination_due()` | дата ревакцинации считается из срока действия вакцины; вакцина «не для этого вида» отклоняется |
| `fn_appointment_status_guard()` | завершённый или отменённый приём нельзя «переоткрыть» |
| `fn_audit()` | снимок строки до и после изменения в `audit_log` (JSONB) |
| `fn_invoice_number()` | номер счёта вида `INV-2026-01234` и срок оплаты от даты выставления |
| `sp_book_appointment()` | рабочие часы, выходной, прошедшее время, занятость врача |
| `sp_generate_invoice()` | счёт из визита: позиции, списание со склада, выставление — одной транзакцией |
| `sp_register_payment()` | блокировка строки счёта, проверка переплаты, регистрация оплаты |

### Представления

`v_pet_card`, `v_visit_details`, `v_vet_schedule`, `v_vaccination_status`,
`v_outstanding_invoices`, `v_owner_balance`, `v_revenue_monthly`,
`v_service_stats`, `v_vet_workload`, `v_reminders`, `v_stock_alerts`
и материализованное `mv_clinic_kpi`.

---

## Разграничение доступа

Защита реализована **дважды** — и это принципиально, потому что приложение
можно обойти, подключившись к базе напрямую, а базу обойти нельзя.

**В приложении:** декоратор `@roles('admin', 'receptionist')` и проверка
владения (`owner_may_see_pet`).

**В PostgreSQL:** четыре роли с собственными правами —

```sql
GRANT SELECT ON ALL TABLES IN SCHEMA public TO pawcare_vet;
GRANT INSERT, UPDATE ON visits, visit_diagnoses, prescriptions … TO pawcare_vet;
REVOKE INSERT, UPDATE, DELETE ON invoices, invoice_items, payments FROM pawcare_vet;
```

и Row Level Security для владельцев животных:

```sql
CREATE POLICY pets_owner_read ON pets
    FOR SELECT TO pawcare_owner
    USING (owner_id = fn_current_owner_id());
```

Проверить вживую:

```sql
SET ROLE pawcare_owner;
SET app.owner_id = '1';
SELECT count(*) FROM pets;      -- только питомцы клиента №1
RESET ROLE;
SELECT count(*) FROM pets;      -- все 543
```

---

## Демонстрации SQL

```bash
psql -d pawcare -f sql/queries/01_basic.sql        # выборки, агрегаты, JOIN
psql -d pawcare -f sql/queries/02_advanced.sql     # CTE, оконные функции, LATERAL
psql -d pawcare -f sql/queries/03_transactions.sql # ACID
psql -d pawcare -f sql/queries/04_indexing.sql     # EXPLAIN ANALYZE
```

Что показывает `04_indexing.sql` (замеры на демо-данных):

| Запрос | Без индекса | С индексом |
|--------|-------------|------------|
| История визитов пациента | Seq Scan, 591 страница, 0.71 мс | Index Scan, 21 страница, 0.05 мс |
| Расписание врача на день | Seq Scan, 283 страницы, 0.64 мс | Bitmap Index Scan, 6 страниц, 0.06 мс |
| Просроченные счета | Seq Scan, 0.77 мс | Index Only Scan, 0.06 мс (частичный индекс 40 КБ против таблицы 4.5 МБ) |
| Поиск по JSONB в аудите | Seq Scan, 8.4 мс | Bitmap Index Scan (GIN), 0.06 мс |

Отдельно разобран случай, когда индекс **не** нужен: на таблице в 300 строк
планировщик правильно выбирает Seq Scan, и это показано через
`SET enable_seqscan = off`.

---

## Резервное копирование

```bash
./backup/backup.sh
# backups/pawcare_<timestamp>.dump         custom, сжатый — для pg_restore
# backups/pawcare_<timestamp>.sql          plain SQL — читаемый, для git diff
# backups/pawcare_<timestamp>_schema.sql   только схема

./backup/restore.sh backups/pawcare_<timestamp>.dump
# восстанавливает в отдельную БД pawcare_restored и сверяет количество строк
```

Стратегия: ежедневный полный `pg_dump` в custom-формате (сжатие, параллельное
восстановление), еженедельно — plain SQL для долгого хранения и ревизии схемы.
Восстановление всегда выполняется в **новую** базу, чтобы не потерять рабочую
копию при ошибке.

---

## Соответствие требованиям курса

| Требование | Где смотреть |
|------------|--------------|
| ER-диаграмма и нормализованная схема | `docs/er-diagram.svg`, `docs/ER-diagram.md`, `docs/normalization.md` |
| Реализация в PostgreSQL | `sql/01_schema.sql` … `sql/06_seed.sql` |
| Базовые SQL-запросы | `sql/queries/01_basic.sql` |
| Продвинутые SQL-запросы | `sql/queries/02_advanced.sql` |
| Транзакции | `sql/queries/03_transactions.sql`, `sp_generate_invoice()` |
| Индексы и анализ производительности | `sql/queries/04_indexing.sql`, `sql/02_indexes.sql` |
| Пользователи и права в PostgreSQL | `sql/05_security.sql` |
| Резервное копирование и восстановление | `backup/backup.sh`, `backup/restore.sh` |
| Полноценное управление процессами клиники | веб-приложение, `app/` |
| Курсы Oracle (21 час, 30 курсов) | [`docs/oracle/`](docs/oracle/) — скриншот личного кабинета MyLearn |

Сценарий защиты по пунктам — в [`docs/demo-script.md`](docs/demo-script.md),
презентация — [`docs/presentation.html`](docs/presentation.html)
(открыть двойным кликом, листать стрелками ← →).
