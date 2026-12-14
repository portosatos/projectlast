# Нормализация базы данных PawCare

Схема приведена к **третьей нормальной форме (3НФ)**; несколько мест сознательно
денормализованы, и ниже объяснено почему.

---

## 1НФ — первая нормальная форма

> Каждое поле атомарно, нет повторяющихся групп, у каждой строки есть ключ.

Что пришлось сделать:

| Было бы нарушением | Как сделано в PawCare |
|--------------------|-----------------------|
| `pets.vaccinations = 'Нобивак 12.01.2025; Рабикан 03.2025'` | отдельная таблица `vaccinations`, строка на прививку |
| `visits.services = 'приём, УЗИ, анализ крови'` | таблица связи `visit_services` |
| `visits.diagnosis = 'гастрит + глисты'` | `visit_diagnoses` + справочник `diagnosis_catalog` |
| `owners.pets = 'Рекс, Муся'` | `pets.owner_id` |
| `invoices.items = '...'` | `invoice_items` |

У каждой таблицы объявлен первичный ключ: суррогатный `*_id` (IDENTITY) либо
составной — `visit_diagnoses (visit_id, diagnosis_id)`.

---

## 2НФ — вторая нормальная форма

> 1НФ + каждый неключевой атрибут зависит от **всего** ключа, а не от его части.

Проверяются только таблицы с составным ключом — у нас это `visit_diagnoses`.

```
visit_diagnoses (visit_id, diagnosis_id) -> is_primary, severity, notes
```

* `severity` (тяжесть) — свойство *конкретного диагноза у конкретного визита*,
  зависит от обоих частей ключа. ✔
* Название диагноза зависело бы только от `diagnosis_id` — поэтому оно вынесено
  в `diagnosis_catalog`, а не хранится здесь. ✔

Остальные таблицы имеют односоставной ключ и находятся в 2НФ автоматически.

---

## 3НФ — третья нормальная форма

> 2НФ + нет транзитивных зависимостей: неключевой атрибут не зависит от другого
> неключевого.

Примеры устранённых транзитивных зависимостей:

| Транзитивная зависимость | Решение |
|--------------------------|---------|
| `pets.breed_name → species_name` | `breeds.species_id` → `species`; `pets` ссылается на оба справочника |
| `visits.vet_name, vet_license` | только `visits.vet_id`; ФИО живёт в `users`, лицензия — в `veterinarians` |
| `appointments.owner_phone` | телефон достаётся через `pets.owner_id → owners` |
| `invoice_items.service_name, service_category` | справочник `services` |
| `vaccinations.validity_months` | хранится в `vaccines`, срок ревакцинации вычисляется |

Цепочка `users (ФИО, email) → veterinarians (лицензия, специализация)` — это
классическое разделение «общий аккаунт / профиль роли»: атрибуты врача не
зависят от атрибутов пользователя, связь 1:1 через `UNIQUE (user_id)`.

---

## Сознательные отступления от 3НФ

Полная нормализация в учётной системе ломает **историчность**, поэтому в трёх
местах данные дублируются намеренно:

### 1. «Снимок» цены

```sql
visit_services.unit_price   -- копия services.price на момент оказания
prescriptions.unit_price    -- копия medications.price
invoice_items.unit_price    -- копия в документе
```

Формально `unit_price` транзитивно зависит от `service_id`. Но если завтра
клиника поднимет прайс, счета прошлого года не должны измениться задним
числом. Цена в документе — это **самостоятельный факт**, а не ссылка на
справочник. Заполняется триггерами `fn_fill_service_price()` /
`fn_fill_medication_price()`, так что рассинхронизация невозможна.

### 2. Вычисляемые итоги счёта

```sql
invoices.subtotal, invoices.total, invoices.paid_amount
```

Эти значения выводятся из `invoice_items` и `payments`, то есть избыточны.
Их хранят, потому что список счетов и отчёт по дебиторской задолженности —
самые частые запросы системы, и пересчитывать суммы на каждый показ списка
дорого. Корректность обеспечивают триггеры `trg_items_recalc` и
`trg_payments_recalc`, вызывающие `fn_invoice_recalc()`. Проверка из
`sql/queries/03_transactions.sql` (раздел 4) показывает, что расхождений нет:

```sql
SELECT count(*) FROM invoices i
WHERE i.subtotal <> COALESCE((SELECT SUM(line_total) FROM invoice_items
                               WHERE invoice_id = i.invoice_id), 0);
-- 0
```

### 3. Генерируемые столбцы

```sql
appointments.slot      tsrange GENERATED ALWAYS AS (...) STORED
invoice_items.line_total GENERATED ALWAYS AS (quantity * unit_price) STORED
```

Избыточны по определению, но вычисляются самой СУБД и изменены вручную быть
не могут. `slot` при этом нужен не для удобства, а для ограничения
`EXCLUDE USING gist`, которое запрещает накладки в расписании врача.

---

## Итоговая сводка

| Область | Таблицы | НФ |
|---------|---------|----|
| Доступ | `roles`, `users`, `owners`, `veterinarians` | 3НФ |
| Пациенты | `species`, `breeds`, `pets` | 3НФ |
| Приёмы | `appointments`, `visits`, `diagnosis_catalog`, `visit_diagnoses` | 3НФ |
| Услуги и лекарства | `services`, `visit_services`, `medications`, `prescriptions` | 3НФ + снимок цены |
| Профилактика | `vaccines`, `vaccinations`, `scheduled_exams` | 3НФ |
| Финансы | `invoices`, `invoice_items`, `payments` | 3НФ + кэш итогов |
| Аудит | `audit_log` | денормализован намеренно (JSONB-снимки строк) |
