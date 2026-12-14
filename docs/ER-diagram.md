# ER-диаграмма PawCare

Диаграмма ниже написана на Mermaid — GitHub отрисовывает её прямо в браузере.
Для отчёта можно получить картинку двумя способами:

* **GitHub** — открыть этот файл в репозитории и сделать скриншот;
* **dbdiagram.io** — скопировать `docs/pawcare.dbml` на <https://dbdiagram.io>
  и экспортировать PNG/PDF (кнопка *Export*).

Всего **22 таблицы**, сгруппированные в шесть предметных областей.

---

## Полная схема

```mermaid
erDiagram
    ROLES           ||--o{ USERS          : "определяет"
    USERS           ||--o| OWNERS         : "личный кабинет"
    USERS           ||--o| VETERINARIANS  : "профиль врача"
    OWNERS          ||--o{ PETS           : "владеет"
    SPECIES         ||--o{ BREEDS         : "включает"
    SPECIES         ||--o{ PETS           : "вид"
    BREEDS          ||--o{ PETS           : "порода"
    SPECIES         ||--o{ VACCINES       : "для вида"

    PETS            ||--o{ APPOINTMENTS   : "записан на"
    VETERINARIANS   ||--o{ APPOINTMENTS   : "принимает"
    APPOINTMENTS    ||--o| VISITS         : "приводит к"
    PETS            ||--o{ VISITS         : "история"
    VETERINARIANS   ||--o{ VISITS         : "проводит"

    VISITS          ||--o{ VISIT_DIAGNOSES : "диагнозы"
    DIAGNOSIS_CATALOG ||--o{ VISIT_DIAGNOSES : "справочник"
    VISITS          ||--o{ VISIT_SERVICES  : "услуги"
    SERVICES        ||--o{ VISIT_SERVICES  : "прайс"
    VISITS          ||--o{ PRESCRIPTIONS   : "назначения"
    MEDICATIONS     ||--o{ PRESCRIPTIONS   : "препарат"

    PETS            ||--o{ VACCINATIONS    : "прививки"
    VACCINES        ||--o{ VACCINATIONS    : "вакцина"
    VETERINARIANS   ||--o{ VACCINATIONS    : "ввёл"
    VISITS          ||--o| VACCINATIONS    : "в рамках визита"
    PETS            ||--o{ SCHEDULED_EXAMS : "плановые осмотры"

    VISITS          ||--o| INVOICES        : "счёт"
    OWNERS          ||--o{ INVOICES        : "плательщик"
    INVOICES        ||--o{ INVOICE_ITEMS   : "позиции"
    INVOICES        ||--o{ PAYMENTS        : "оплаты"
    SERVICES        ||--o{ INVOICE_ITEMS   : "услуга"
    MEDICATIONS     ||--o{ INVOICE_ITEMS   : "препарат"

    ROLES {
        int      role_id PK
        varchar  code UK
        varchar  title_ru
    }
    USERS {
        int         user_id PK
        int         role_id FK
        varchar     email UK
        varchar     password_hash
        varchar     full_name
        boolean     is_active
        timestamptz last_login_at
    }
    OWNERS {
        int     owner_id PK
        int     user_id FK "UK, NULL для клиента без кабинета"
        varchar full_name
        varchar phone
        varchar city
        date    registered_at
    }
    VETERINARIANS {
        int     vet_id PK
        int     user_id FK "UK"
        varchar license_number UK
        varchar specialization
        numeric consult_fee
    }
    SPECIES {
        int     species_id PK
        varchar name_en UK
        varchar name_ru
    }
    BREEDS {
        int     breed_id PK
        int     species_id FK
        varchar name_ru "UK вместе со species_id"
    }
    PETS {
        int     pet_id PK
        int     owner_id FK
        int     species_id FK
        int     breed_id FK
        varchar name
        pet_sex sex
        date    birth_date
        numeric weight_kg
        varchar microchip_no UK
        boolean is_active
    }
    APPOINTMENTS {
        int                appointment_id PK
        int                pet_id FK
        int                vet_id FK
        timestamp          scheduled_at
        int                duration_minutes
        appointment_status status
        varchar            reason
        tsrange            slot "GENERATED, EXCLUDE от накладок"
    }
    VISITS {
        int       visit_id PK
        int       appointment_id FK "UK"
        int       pet_id FK
        int       vet_id FK
        timestamp visit_date
        boolean   is_emergency
        text      complaint
        text      examination
        numeric   temperature_c
        date      follow_up_date
    }
    DIAGNOSIS_CATALOG {
        int     diagnosis_id PK
        varchar code UK
        varchar name_ru
        varchar category
    }
    VISIT_DIAGNOSES {
        int     visit_id PK_FK
        int     diagnosis_id PK_FK
        boolean is_primary
        varchar severity
    }
    SERVICES {
        int     service_id PK
        varchar code UK
        varchar name_ru
        varchar category
        numeric price
    }
    VISIT_SERVICES {
        int     visit_service_id PK
        int     visit_id FK
        int     service_id FK
        int     quantity
        numeric unit_price "цена на момент оказания"
    }
    MEDICATIONS {
        int     medication_id PK
        varchar name_ru
        varchar form
        numeric price
        int     stock_qty
        int     reorder_level
        date    expiry_date
    }
    PRESCRIPTIONS {
        int     prescription_id PK
        int     visit_id FK
        int     medication_id FK
        int     quantity
        numeric unit_price
        varchar dosage
        varchar frequency
        int     duration_days
        boolean is_dispensed
    }
    VACCINES {
        int     vaccine_id PK
        varchar name_ru UK
        varchar disease
        int     species_id FK "NULL = для всех видов"
        int     validity_months
        numeric price
    }
    VACCINATIONS {
        int     vaccination_id PK
        int     pet_id FK
        int     vaccine_id FK
        int     visit_id FK
        int     vet_id FK
        date    administered_on
        date    next_due_on "считает триггер"
        varchar batch_number
    }
    SCHEDULED_EXAMS {
        int         exam_id PK
        int         pet_id FK
        varchar     exam_type
        date        due_date
        exam_status status
        int         completed_visit_id FK
    }
    INVOICES {
        int            invoice_id PK
        varchar        invoice_no UK
        int            visit_id FK "UK"
        int            owner_id FK
        timestamp      issued_at
        date           due_date
        invoice_status status
        numeric        subtotal
        numeric        discount_pct
        numeric        total
        numeric        paid_amount
    }
    INVOICE_ITEMS {
        int               item_id PK
        int               invoice_id FK
        invoice_item_kind kind
        int               service_id FK
        int               medication_id FK
        varchar           description
        int               quantity
        numeric           unit_price
        numeric           line_total "GENERATED"
    }
    PAYMENTS {
        int            payment_id PK
        int            invoice_id FK
        numeric        amount
        payment_method method
        timestamp      paid_at
        varchar        reference
    }
    AUDIT_LOG {
        bigint      audit_id PK
        varchar     table_name
        varchar     record_id
        varchar     action
        varchar     changed_by
        timestamptz changed_at
        jsonb       old_data
        jsonb       new_data
    }
```

> `AUDIT_LOG` намеренно не связан внешними ключами: он должен переживать
> удаление строк, на которые ссылается, иначе журнал изменений потеряет смысл.

---

## Типы связей, которые есть в схеме

| Тип | Пример | Как реализовано |
|-----|--------|-----------------|
| 1 : M | `owners` → `pets` | FK `pets.owner_id` |
| 1 : 1 (0..1) | `users` ↔ `owners` | FK + `UNIQUE (user_id)` |
| 1 : 1 (0..1) | `appointments` ↔ `visits` | FK + `UNIQUE (appointment_id)` |
| M : N | `visits` ↔ `diagnosis_catalog` | таблица связи `visit_diagnoses` (составной PK) |
| M : N с атрибутами | `visits` ↔ `services` | `visit_services` (количество, цена на момент оказания) |
| M : N с атрибутами | `visits` ↔ `medications` | `prescriptions` (дозировка, курс) |
| M : N с атрибутами | `pets` ↔ `vaccines` | `vaccinations` (дата, серия, ревакцинация) |
| Иерархия справочника | `species` → `breeds` → `pets` | два уровня FK |

## Политика удаления (ON DELETE)

| Правило | Где | Почему |
|---------|-----|--------|
| `RESTRICT` | `pets.owner_id`, `visits.vet_id`, `invoices.owner_id` | нельзя удалить клиента или врача, за которым числится история |
| `CASCADE` | `visits → visit_services`, `invoices → invoice_items` | дочерние строки без родителя бессмысленны |
| `SET NULL` | `appointments.created_by`, `payments.received_by` | увольнение сотрудника не должно стирать финансовый документ |
