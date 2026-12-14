-- =============================================================================
-- PawCare - 06_seed.sql
-- Purpose: demo data.
--   Part A  reference tables (roles, species, services, medications, ...)
--   Part B  staff, clients, patients
--   Part C  ~14 months of generated clinical and financial history
--   Part D  future appointments, reminders, stock levels
--   Part E  sequence resync + statistics
--
-- All demo accounts use the password:  pawcare123
-- =============================================================================

BEGIN;

TRUNCATE audit_log, payments, invoice_items, invoices, scheduled_exams,
         vaccinations, vaccines, prescriptions, medications, visit_services,
         services, visit_diagnoses, diagnosis_catalog, visits, appointments,
         pets, breeds, species, veterinarians, owners, users, roles
    RESTART IDENTITY CASCADE;

-- =============================================================================
-- PART A - REFERENCE DATA
-- =============================================================================

INSERT INTO roles (role_id, code, title_ru, description) VALUES
 (1, 'admin',        'Администратор',   'Полный доступ: пользователи, прайс, отчёты'),
 (2, 'veterinarian', 'Ветеринарный врач','Приёмы, медкарты, диагнозы, назначения'),
 (3, 'receptionist', 'Регистратор',     'Клиенты, запись на приём, счета и оплаты'),
 (4, 'owner',        'Владелец животного','Просмотр своих питомцев, визитов и счетов');

INSERT INTO species (species_id, name_en, name_ru) VALUES
 (1, 'Dog', 'Собака'), (2, 'Cat', 'Кошка'), (3, 'Rabbit', 'Кролик'),
 (4, 'Ferret', 'Хорёк'), (5, 'Bird', 'Птица'), (6, 'Rodent', 'Грызун');

INSERT INTO breeds (breed_id, species_id, name_ru) VALUES
 (1, 1, 'Беспородная'),  (2, 1, 'Немецкая овчарка'), (3, 1, 'Лабрадор'),
 (4, 1, 'Той-терьер'),   (5, 1, 'Хаски'),            (6, 1, 'Алабай'),
 (7, 1, 'Вельш-корги'),
 (8, 2, 'Беспородная'),  (9, 2, 'Британская'),      (10, 2, 'Шотландская вислоухая'),
 (11, 2, 'Персидская'), (12, 2, 'Мейн-кун'),        (13, 2, 'Сфинкс'),
 (14, 3, 'Карликовый'), (15, 3, 'Баран'),
 (16, 5, 'Волнистый попугай'), (17, 6, 'Джунгарский хомяк');

INSERT INTO diagnosis_catalog (diagnosis_id, code, name_ru, category, description) VALUES
 (1,  'GI-01', 'Гастроэнтерит',                  'Пищеварительная система', 'Воспаление желудка и тонкого кишечника'),
 (2,  'GI-02', 'Инородное тело ЖКТ',             'Пищеварительная система', 'Требует рентгена и часто операции'),
 (3,  'GI-03', 'Панкреатит',                     'Пищеварительная система', NULL),
 (4,  'SK-01', 'Атопический дерматит',           'Дерматология',            'Хроническое аллергическое заболевание кожи'),
 (5,  'SK-02', 'Отодектоз (ушной клещ)',         'Дерматология',            NULL),
 (6,  'SK-03', 'Подкожный абсцесс',              'Дерматология',            NULL),
 (7,  'MS-01', 'Перелом конечности',             'Опорно-двигательный аппарат', NULL),
 (8,  'MS-02', 'Дисплазия тазобедренного сустава','Опорно-двигательный аппарат', NULL),
 (9,  'UR-01', 'Мочекаменная болезнь',           'Урология',                'Частая патология у котов'),
 (10, 'UR-02', 'Цистит',                         'Урология',                NULL),
 (11, 'RS-01', 'Бронхит',                        'Дыхательная система',     NULL),
 (12, 'RS-02', 'Ринотрахеит',                    'Дыхательная система',     NULL),
 (13, 'IN-01', 'Гельминтоз',                     'Инфекции и паразиты',     NULL),
 (14, 'IN-02', 'Лептоспироз',                    'Инфекции и паразиты',     'Опасен для человека'),
 (15, 'DN-01', 'Зубной камень',                  'Стоматология',            NULL),
 (16, 'OP-01', 'Конъюнктивит',                   'Офтальмология',           NULL),
 (17, 'EN-01', 'Сахарный диабет',                'Эндокринология',          NULL),
 (18, 'PR-01', 'Профилактический осмотр: норма', 'Профилактика',            NULL),
 (19, 'PR-02', 'Вакцинация',                     'Профилактика',            NULL),
 (20, 'TR-01', 'Отравление',                     'Токсикология',            NULL);

INSERT INTO services (service_id, code, name_ru, category, price, duration_min) VALUES
 (1,  'CONS-01', 'Первичный приём',                  'Консультации',  800,  30),
 (2,  'CONS-02', 'Повторный приём',                  'Консультации',  500,  20),
 (3,  'CONS-03', 'Выезд на дом',                     'Консультации', 2000,  60),
 (4,  'DIAG-01', 'УЗИ брюшной полости',              'Диагностика',  1500,  30),
 (5,  'DIAG-02', 'Рентгенография',                   'Диагностика',  1200,  20),
 (6,  'DIAG-03', 'Общий анализ крови',               'Диагностика',   900,  15),
 (7,  'DIAG-04', 'Биохимический анализ крови',       'Диагностика',  1800,  15),
 (8,  'DIAG-05', 'Анализ мочи',                      'Диагностика',   600,  15),
 (9,  'DIAG-06', 'Соскоб кожи / микроскопия',        'Диагностика',   500,  15),
 (10, 'PROC-01', 'Инъекция подкожная',               'Процедуры',     150,  10),
 (11, 'PROC-02', 'Внутривенная инфузия (капельница)','Процедуры',     700,  60),
 (12, 'PROC-03', 'Обработка раны',                   'Процедуры',     600,  20),
 (13, 'PROC-04', 'Ультразвуковая чистка зубов',      'Процедуры',    2500,  60),
 (14, 'PROC-05', 'Стрижка когтей',                   'Процедуры',     300,  10),
 (15, 'SURG-01', 'Кастрация кота',                   'Хирургия',     2500,  40),
 (16, 'SURG-02', 'Стерилизация кошки',               'Хирургия',     4500,  60),
 (17, 'SURG-03', 'Полостная операция',               'Хирургия',     8000, 120),
 (18, 'SURG-04', 'Удаление новообразования',         'Хирургия',     5000,  90),
 (19, 'VACC-01', 'Вакцинация (манипуляция)',         'Профилактика',  400,  20),
 (20, 'HOSP-01', 'Стационар, 1 сутки',               'Стационар',    1500,  30),
 (21, 'GROOM-01','Груминг',                          'Уход',         1200,  60);

INSERT INTO medications (medication_id, name_ru, form, unit, price, stock_qty, reorder_level, expiry_date) VALUES
 (1,  'Амоксициллин 15%',   'инъекция',  'мл',  420, 20000, 20, CURRENT_DATE + 400),
 (2,  'Цефтриаксон',        'инъекция',  'фл',  250, 20000, 25, CURRENT_DATE + 300),
 (3,  'Метронидазол',       'таблетка',  'шт',  180, 20000, 40, CURRENT_DATE + 520),
 (4,  'Дексаметазон',       'инъекция',  'мл',  200, 20000, 20, CURRENT_DATE + 210),
 (5,  'Гепатовет',          'суспензия', 'мл',  650, 20000, 10, CURRENT_DATE + 180),
 (6,  'Мильбемакс',         'таблетка',  'шт',  350, 20000, 30, CURRENT_DATE + 600),
 (7,  'Фронтлайн Спот-он',  'капли',     'пип', 700, 20000, 15, CURRENT_DATE + 450),
 (8,  'Отибиовин',          'капли',     'фл',  480, 20000, 10, CURRENT_DATE + 95),
 (9,  'Гамавит',            'инъекция',  'мл',  320, 20000, 25, CURRENT_DATE + 365),
 (10, 'Сульфокамфокаин',    'инъекция',  'мл',  210, 20000, 20, CURRENT_DATE + 150),
 (11, 'Квамател',           'таблетка',  'шт',  290, 20000, 20, CURRENT_DATE + 280),
 (12, 'Серения',            'инъекция',  'фл',  950, 20000,  8, CURRENT_DATE + 240);

INSERT INTO vaccines (vaccine_id, name_ru, disease, species_id, validity_months, price) VALUES
 (1, 'Нобивак DHPPi',      'Чума, парвовирус, гепатит, парагрипп', 1, 12, 1200),
 (2, 'Нобивак Rabies',     'Бешенство',                         NULL, 12,  800),
 (3, 'Мультифел-4',        'Панлейкопения, калицивироз, ринотрахеит', 2, 12, 900),
 (4, 'Пуревакс RCP',       'Панлейкопения, калицивироз, ринотрахеит', 2, 12, 1500),
 (5, 'Эурикан DHPPI2-L',   'Чума, парвовирус, лептоспироз',        1, 12, 1400);


-- =============================================================================
-- PART B - PEOPLE AND PATIENTS
-- =============================================================================

-- Password for every account below: pawcare123
INSERT INTO users (user_id, role_id, email, password_hash, full_name, phone) VALUES
 (1, 1, 'admin@pawcare.kg',      'pbkdf2_sha256$120000$b39ff74448ced5213811fddda2f804f5$db33f5d4992f8789cd6c03c9b18bc0ad45b63af11067edcf5c7ef433b63751f0', 'Асанов Эрлан Маратович',     '+996 555 100001'),
 (2, 2, 'petrova@pawcare.kg',    'pbkdf2_sha256$120000$807a14f1b21433475d19c887e6f411fb$506c59d00d1a75138f20b07cbd892cb8b3705fd9e13f06aeb48e0be5198cda3e', 'Петрова Анна Сергеевна',     '+996 555 100002'),
 (3, 2, 'abdyldaev@pawcare.kg',  'pbkdf2_sha256$120000$f872e3dc222cbe5ba218358234f748cc$84e08ef612cbeaa7da95633804038a15fcf45c3e81b4d51fbcd93a274ed30122', 'Абдылдаев Тимур Бакытович',  '+996 555 100003'),
 (4, 2, 'kim@pawcare.kg',        'pbkdf2_sha256$120000$89632eba141d1c87c59bbc6511e57797$0f60f80db6dc5abaf1fc2ddf3c979586d89ddded296a9e400d74c863fc8ee16a', 'Ким Ольга Викторовна',       '+996 555 100004'),
 (5, 3, 'reception@pawcare.kg',  'pbkdf2_sha256$120000$2ac6b646480cf3469c50f87611daf169$1d28ccdc5a9fd7bb00e53ad7c708996756fdd0b551de2645eb9be07d9352a8d0', 'Садыкова Айгуль Нурлановна', '+996 555 100005'),
 (6, 3, 'reception2@pawcare.kg', 'pbkdf2_sha256$120000$de39a2fee86f7d8a0af4519f397a4266$8d3b8fe060c91a88996dcef5f41167baca4cdc579d59e50610e899b491a17f5b', 'Орозова Жылдыз Асановна',    '+996 555 100006'),
 (7, 4, 'ivanov@mail.kg',        'pbkdf2_sha256$120000$6f3c2eab81f7e504627019e0b892e881$a867d447308ac9fceafed4cbfdae57cd4898c767229bbc8c57386a19addf7fde', 'Иванов Сергей Петрович',     '+996 700 200001'),
 (8, 4, 'nurlan@gmail.com',      'pbkdf2_sha256$120000$4283bd3bc7ea7167bd613c30e0e9f69c$229b815a309f014df80f7012607e1ec319ae829cce44aafdfa03e4b4fecbb911', 'Турсунов Нурлан Эрикович',   '+996 700 200002'),
 (9, 4, 'aida.k@gmail.com',      'pbkdf2_sha256$120000$627223216de0bec980067830fa3ca8c1$7a979ccd2c9a8aaa3e76d3b5eb8c1081caffe0501a0c3a69abf5c709cc3a4c7a', 'Карабекова Айда Бектуровна', '+996 700 200003'),
 (10,4, 'dmitry.l@mail.ru',      'pbkdf2_sha256$120000$1b65e53b4b1fca766136c6b1bc8b9e1b$f03f08fc5197db0474a021a9f93c5c824a145def18c6416936c653e2c6cee5a8', 'Лебедев Дмитрий Игоревич',   '+996 700 200004'),
 (11,4, 'gulnaz@inbox.ru',       'pbkdf2_sha256$120000$9e5dc38154837dceb1a41c8c07f21a01$783978a2a9ebd0059eb097f03c41c2fdf552b0c2b5a6207af6619fa586f365c1', 'Жумабаева Гульназ Талантовна','+996 700 200005'),
 (12,4, 'anton.v@gmail.com',     'pbkdf2_sha256$120000$8d32f5075e58afb136a236bad0c561e3$0a37816b597176deb11a1d3595b58bfba0ca57456689e4556949bd31ba914486', 'Волков Антон Юрьевич',       '+996 700 200006');

INSERT INTO veterinarians (vet_id, user_id, license_number, specialization, hired_on, room_number, consult_fee) VALUES
 (1, 2, 'KG-VET-001842', 'Терапия, гастроэнтерология', '2019-03-11', '101', 800),
 (2, 3, 'KG-VET-002517', 'Хирургия, травматология',    '2020-09-01', '102', 900),
 (3, 4, 'KG-VET-003190', 'Дерматология, офтальмология','2022-02-14', '103', 850);

-- Clients: six have a login (user_id), six were registered at the front desk.
INSERT INTO owners (owner_id, user_id, full_name, phone, email, address, city, registered_at) VALUES
 (1,  7,    'Иванов Сергей Петрович',      '+996 700 200001', 'ivanov@mail.kg',    'ул. Киевская, 112, кв. 7',  'Бишкек', CURRENT_DATE - 700),
 (2,  8,    'Турсунов Нурлан Эрикович',    '+996 700 200002', 'nurlan@gmail.com',  'мкр. Джал, 23-45',          'Бишкек', CURRENT_DATE - 640),
 (3,  9,    'Карабекова Айда Бектуровна',  '+996 700 200003', 'aida.k@gmail.com',  'ул. Токтогула, 8',          'Бишкек', CURRENT_DATE - 520),
 (4,  10,   'Лебедев Дмитрий Игоревич',    '+996 700 200004', 'dmitry.l@mail.ru',  'ул. Ахунбаева, 97, кв. 12', 'Бишкек', CURRENT_DATE - 430),
 (5,  11,   'Жумабаева Гульназ Талантовна','+996 700 200005', 'gulnaz@inbox.ru',   'мкр. Асанбай, 5-18',        'Бишкек', CURRENT_DATE - 360),
 (6,  12,   'Волков Антон Юрьевич',        '+996 700 200006', 'anton.v@gmail.com', 'ул. Байтик Баатыра, 44',    'Бишкек', CURRENT_DATE - 300),
 (7,  NULL, 'Сооронбаева Чолпон Асановна', '+996 555 300007', NULL,                'с. Лебединовка, ул. Садовая, 3', 'Лебединовка', CURRENT_DATE - 280),
 (8,  NULL, 'Мамбетов Азамат Кубанычбекович','+996 555 300008','azamat@mail.kg',   'ул. Чуй, 219, кв. 56',      'Бишкек', CURRENT_DATE - 210),
 (9,  NULL, 'Соколова Мария Андреевна',    '+996 555 300009', NULL,                'мкр. Восток-5, 12-3',       'Бишкек', CURRENT_DATE - 160),
 (10, NULL, 'Осмоналиев Бакыт Жумаевич',   '+996 555 300010', NULL,                'ул. Фучика, 7',             'Бишкек', CURRENT_DATE - 120),
 (11, NULL, 'Ли Виктория Сергеевна',       '+996 555 300011', 'vika.lee@mail.kg',  'ул. Горького, 150, кв. 9',  'Бишкек', CURRENT_DATE - 70),
 (12, NULL, 'Эшматов Талант Дуйшонович',   '+996 555 300012', NULL,                'г. Кант, ул. Ленина, 22',   'Кант',   CURRENT_DATE - 25);

INSERT INTO pets (pet_id, owner_id, species_id, breed_id, name, sex, birth_date, weight_kg, color, microchip_no, is_sterilized) VALUES
 (1,  1, 1, 3,  'Рекс',    'male',   CURRENT_DATE - 2200, 31.40, 'палевый',       '643094100000101', TRUE),
 (2,  1, 2, 9,  'Муся',    'female', CURRENT_DATE - 1500,  4.20, 'голубой',        '643094100000102', TRUE),
 (3,  2, 1, 2,  'Барон',   'male',   CURRENT_DATE - 1800, 38.90, 'чепрачный',      '643094100000103', FALSE),
 (4,  2, 1, 1,  'Тайга',   'female', CURRENT_DATE - 900,  18.60, 'рыжий',          NULL,              TRUE),
 (5,  3, 2, 12, 'Симба',   'male',   CURRENT_DATE - 1100,  7.80, 'рыжий табби',    '643094100000105', FALSE),
 (6,  3, 2, 8,  'Клёпа',   'female', CURRENT_DATE - 2600,  3.60, 'трёхцветный',    NULL,              TRUE),
 (7,  4, 1, 5,  'Лайма',   'female', CURRENT_DATE - 1300, 22.10, 'чёрно-белый',    '643094100000107', TRUE),
 (8,  4, 3, 14, 'Пушок',   'male',   CURRENT_DATE - 600,   1.70, 'белый',          NULL,              FALSE),
 (9,  5, 2, 10, 'Ася',     'female', CURRENT_DATE - 800,   4.90, 'лиловый',        '643094100000109', TRUE),
 (10, 5, 1, 4,  'Чип',     'male',   CURRENT_DATE - 1700,  2.30, 'коричневый',     NULL,              TRUE),
 (11, 6, 1, 6,  'Акбар',   'male',   CURRENT_DATE - 1400, 55.00, 'белый с пятнами','643094100000111', FALSE),
 (12, 6, 2, 13, 'Голди',   'female', CURRENT_DATE - 500,   3.10, 'розовый',        NULL,              FALSE),
 (13, 7, 1, 1,  'Жучка',   'female', CURRENT_DATE - 3000, 14.20, 'рыжий',          NULL,              FALSE),
 (14, 8, 2, 11, 'Персик',  'male',   CURRENT_DATE - 2000,  5.40, 'кремовый',       '643094100000114', TRUE),
 (15, 8, 2, 8,  'Снежок',  'male',   CURRENT_DATE - 350,   2.80, 'белый',          NULL,              FALSE),
 (16, 9, 1, 7,  'Корни',   'male',   CURRENT_DATE - 950,  11.90, 'рыже-белый',     '643094100000116', TRUE),
 (17, 10,1, 1,  'Шарик',   'male',   CURRENT_DATE - 2800, 19.50, 'серый',          NULL,              FALSE),
 (18, 11,2, 12, 'Лео',     'male',   CURRENT_DATE - 700,   8.60, 'чёрный',         '643094100000118', FALSE),
 (19, 11,5, 16, 'Кеша',    'male',   CURRENT_DATE - 400,   0.04, 'зелёный',        NULL,              FALSE),
 (20, 12,6, 17, 'Хома',    'unknown',CURRENT_DATE - 200,   0.05, 'рыжий',          NULL,              FALSE);

-- -----------------------------------------------------------------------------
-- The 12 clients above are written out in full detail (they are the ones used
-- in the demo scenario). A real clinic has hundreds, so the rest of the client
-- base is generated: 288 more owners and ~500 more patients. This gives the
-- tables enough rows for the index / EXPLAIN demonstration.
-- -----------------------------------------------------------------------------
-- The explicit ids above do not advance the identity sequence - do it by hand,
-- otherwise the generated pets below would collide with pet_id 1..20.
SELECT setval(pg_get_serial_sequence('pets', 'pet_id'), (SELECT max(pet_id) FROM pets));

DO $clients$
DECLARE
    i          INT;
    v_owner    INT;
    v_species  INT;
    v_breed    INT;
    v_pets     INT;
    j          INT;
    first_m TEXT[] := ARRAY['Азамат','Бакыт','Данияр','Эрнис','Руслан','Тимур','Алексей','Максим',
                            'Нурбек','Улан','Искендер','Марат','Дмитрий','Павел','Санжар','Адилет'];
    first_f TEXT[] := ARRAY['Айгуль','Бермет','Гульмира','Жанара','Назира','Чолпон','Елена','Ольга',
                            'Асель','Динара','Мээрим','Салтанат','Татьяна','Ирина','Нуржан','Камила'];
    last_n  TEXT[] := ARRAY['Абдраимов','Бекболотов','Токтосунов','Касымов','Орозбаев','Сыдыков',
                            'Иманалиев','Жээнбеков','Смирнов','Кузнецов','Попов','Новиков','Исаков',
                            'Байсалов','Ногойбаев','Асанбаев','Турдубеков','Мураталиев'];
    streets TEXT[] := ARRAY['ул. Советская','ул. Московская','ул. Токтогула','пр. Чуй','ул. Жибек Жолу',
                            'мкр. Джал','мкр. Асанбай','ул. Ахунбаева','ул. Байтик Баатыра','мкр. Тунгуч'];
    cities  TEXT[] := ARRAY['Бишкек','Бишкек','Бишкек','Бишкек','Кант','Токмок','Лебединовка','Сокулук'];
    pet_m   TEXT[] := ARRAY['Барсик','Тимон','Граф','Тузик','Бим','Мухтар','Байт','Чарли','Макс','Рич',
                            'Дружок','Арчи','Марс','Оскар','Том','Бакс','Лаки','Джек','Умка','Кузя'];
    pet_f   TEXT[] := ARRAY['Багира','Мурка','Алиса','Белла','Дымка','Ника','Ляля','Соня','Ева','Васса',
                            'Зефирка','Марта','Бусинка','Рыжик','Нюша','Герда','Тиффани','Плюшка'];
    colors  TEXT[] := ARRAY['чёрный','белый','рыжий','серый','трёхцветный','тигровый','палевый','дымчатый'];
BEGIN
    PERFORM setseed(0.31);

    FOR i IN 13..300 LOOP
        INSERT INTO owners (owner_id, full_name, phone, email, address, city, registered_at)
        VALUES (
            i,
            last_n[1 + floor(random() * array_length(last_n, 1))::int] || ' ' ||
            CASE WHEN random() < 0.5
                 THEN first_m[1 + floor(random() * array_length(first_m, 1))::int]
                 ELSE first_f[1 + floor(random() * array_length(first_f, 1))::int] END,
            '+996 ' || (500 + floor(random() * 400))::text || ' ' ||
                       lpad(floor(random() * 1000000)::text, 6, '0'),
            CASE WHEN random() < 0.4 THEN 'client' || i || '@mail.kg' END,
            streets[1 + floor(random() * array_length(streets, 1))::int] || ', ' ||
                (1 + floor(random() * 200))::text,
            cities[1 + floor(random() * array_length(cities, 1))::int],
            CURRENT_DATE - (30 + floor(random() * 700))::int
        );

        v_pets := 1 + floor(random() * 2.4)::int;      -- 1..3 pets per client
        FOR j IN 1..v_pets LOOP
            -- 55% dogs, 35% cats, 10% exotic
            v_species := CASE WHEN random() < 0.55 THEN 1
                              WHEN random() < 0.78 THEN 2
                              ELSE 3 + floor(random() * 4)::int END;
            SELECT breed_id INTO v_breed FROM breeds
             WHERE species_id = v_species ORDER BY random() LIMIT 1;

            INSERT INTO pets (owner_id, species_id, breed_id, name, sex, birth_date,
                              weight_kg, color, is_sterilized, is_active)
            VALUES (
                i, v_species, v_breed,
                CASE WHEN random() < 0.5
                     THEN pet_m[1 + floor(random() * array_length(pet_m, 1))::int]
                     ELSE pet_f[1 + floor(random() * array_length(pet_f, 1))::int] END,
                (ARRAY['male','female'])[1 + floor(random() * 2)::int]::pet_sex,
                CURRENT_DATE - (120 + floor(random() * 3500))::int,
                round((CASE v_species WHEN 1 THEN 5 + random() * 45
                                      WHEN 2 THEN 2.5 + random() * 6
                                      ELSE 0.05 + random() * 2 END)::numeric, 2),
                colors[1 + floor(random() * array_length(colors, 1))::int],
                random() < 0.45,
                random() > 0.06                       -- a few archived patients
            );
        END LOOP;
    END LOOP;
END
$clients$;

COMMIT;


-- =============================================================================
-- PART C - GENERATED HISTORY (~14 months of real clinic work)
-- =============================================================================
-- Every visit goes through the same tables the application writes to, and every
-- invoice is produced by sp_generate_invoice(), so the demo data proves that
-- the business logic actually works.
-- =============================================================================

DO $seed$
DECLARE
    d            DATE;
    v_vet        INT;
    v_hour       INT;
    v_pet        INT;
    v_appt       INT;
    v_visit      INT;
    v_invoice    INT;
    v_status     appointment_status;
    v_roll       NUMERIC;
    v_svc        INT;
    v_med        INT;
    v_diag       INT;
    v_emergency  BOOLEAN;
    v_total      NUMERIC;
    v_paid_at    TIMESTAMP;
    v_hours      INT[] := ARRAY[9, 10, 11, 12, 14, 15, 16, 17];
    v_idx        INT;
    -- Complaint i is always paired with diagnosis v_primary[i], so the medical
    -- records read like real ones instead of random noise.
    v_primary    INT[] := ARRAY[1, 1, 7, 5, 18, 10, 11, 4, 16, 18, 2, 15];
    v_secondary  INT[] := ARRAY[13, 15, 4];   -- incidental findings
    v_complaints TEXT[] := ARRAY[
        'Вялость, отказ от корма вторые сутки',
        'Рвота после кормления',
        'Хромота на правую переднюю лапу',
        'Чешет уши, трясёт головой',
        'Профилактический осмотр и вакцинация',
        'Частое болезненное мочеиспускание',
        'Кашель, хрипы при дыхании',
        'Покраснение и зуд кожи на животе',
        'Слезотечение, покраснение глаза',
        'Плановый осмотр перед операцией',
        'Проглотил инородный предмет',
        'Неприятный запах из пасти, налёт на зубах'];
BEGIN
    PERFORM setseed(0.42);   -- reproducible "random" data

    -- Today is included so that the dashboard always has a live working day;
    -- only the hours that have already passed are filled in.
    FOR d IN SELECT generate_series(CURRENT_DATE - 420, CURRENT_DATE, INTERVAL '1 day')::date
    LOOP
        CONTINUE WHEN EXTRACT(dow FROM d) = 0;          -- clinic closed on Sunday

        FOREACH v_hour IN ARRAY v_hours LOOP
            CONTINUE WHEN d = CURRENT_DATE
                      AND v_hour >= EXTRACT(hour FROM LOCALTIMESTAMP);
            FOR v_vet IN SELECT vet_id FROM veterinarians ORDER BY vet_id LOOP

                CONTINUE WHEN random() < 0.15;          -- not every slot is booked

                -- only patients whose owner was already a client on that date
                SELECT p.pet_id INTO v_pet
                FROM pets p JOIN owners o ON o.owner_id = p.owner_id
                WHERE o.registered_at <= d
                ORDER BY random() LIMIT 1;
                CONTINUE WHEN v_pet IS NULL;

                v_roll := random();
                v_status := CASE
                                WHEN v_roll < 0.86 THEN 'completed'
                                WHEN v_roll < 0.94 THEN 'cancelled'
                                ELSE 'no_show'
                            END::appointment_status;

                v_idx := 1 + floor(random() * array_length(v_complaints, 1))::int;

                INSERT INTO appointments(pet_id, vet_id, scheduled_at, duration_minutes,
                                         status, reason, created_by, cancelled_reason)
                VALUES (v_pet, v_vet,
                        d + make_interval(hours => v_hour, mins => (floor(random() * 2) * 30)::int),
                        30, v_status,
                        v_complaints[v_idx],
                        5 + floor(random() * 2)::int,
                        CASE WHEN v_status = 'cancelled' THEN 'Отменено владельцем' END)
                RETURNING appointment_id INTO v_appt;

                CONTINUE WHEN v_status <> 'completed';

                -- ---- the visit itself ------------------------------------------------
                v_emergency := random() < 0.08;

                INSERT INTO visits(appointment_id, pet_id, vet_id, visit_date, is_emergency,
                                   complaint, examination, weight_kg, temperature_c, pulse_bpm,
                                   recommendations, follow_up_date)
                SELECT v_appt, a.pet_id, a.vet_id, a.scheduled_at, v_emergency,
                       a.reason,
                       'Состояние удовлетворительное. Слизистые бледно-розовые, '
                       || 'тургор кожи в норме, пальпация брюшной стенки безболезненна.',
                       round((p.weight_kg * (0.95 + random() * 0.1))::numeric, 2),
                       round((37.8 + random() * 1.6)::numeric, 1),
                       (70 + floor(random() * 90))::int,
                       'Контроль состояния, диета, повторный осмотр при ухудшении.',
                       CASE WHEN random() < 0.3 THEN a.scheduled_at::date + 14 END
                FROM appointments a JOIN pets p ON p.pet_id = a.pet_id
                WHERE a.appointment_id = v_appt
                RETURNING visit_id INTO v_visit;

                -- ---- diagnoses: the primary one matches the complaint -------------------
                v_diag := v_primary[v_idx];
                INSERT INTO visit_diagnoses(visit_id, diagnosis_id, is_primary, severity)
                VALUES (v_visit, v_diag, TRUE,
                        (ARRAY['mild','moderate','severe'])[1 + floor(random() * 3)::int]);

                -- a concomitant finding in a quarter of the visits
                IF random() < 0.25 THEN
                    INSERT INTO visit_diagnoses(visit_id, diagnosis_id, is_primary, severity)
                    VALUES (v_visit,
                            v_secondary[1 + floor(random() * array_length(v_secondary, 1))::int],
                            FALSE, 'mild')
                    ON CONFLICT DO NOTHING;
                END IF;

                -- ---- services: always a consultation, plus 0..3 more -------------------
                INSERT INTO visit_services(visit_id, service_id, quantity, unit_price, performed_by)
                SELECT v_visit, 1, 1, s.price, v_vet FROM services s WHERE s.service_id = 1;

                FOR v_svc IN
                    SELECT service_id FROM services
                    WHERE service_id > 1
                    ORDER BY random()
                    LIMIT (floor(random() * 4))::int
                LOOP
                    INSERT INTO visit_services(visit_id, service_id, quantity, unit_price, performed_by)
                    SELECT v_visit, v_svc, 1 + floor(random() * 2)::int, s.price, v_vet
                    FROM services s WHERE s.service_id = v_svc
                    ON CONFLICT DO NOTHING;
                END LOOP;

                -- ---- prescriptions: 0..2 ------------------------------------------------
                FOR v_med IN
                    SELECT medication_id FROM medications
                    ORDER BY random()
                    LIMIT (floor(random() * 3))::int
                LOOP
                    INSERT INTO prescriptions(visit_id, medication_id, quantity, unit_price,
                                              dosage, frequency, duration_days, instructions)
                    SELECT v_visit, v_med, 1 + floor(random() * 5)::int, m.price,
                           CASE m.form WHEN 'таблетка' THEN '1 таб.'
                                       WHEN 'инъекция' THEN '0,5 мл/кг'
                                       ELSE '5 мл' END,
                           (ARRAY['1 раз в день','2 раза в день','3 раза в день'])[1 + floor(random() * 3)::int],
                           (ARRAY[5, 7, 10, 14])[1 + floor(random() * 4)::int],
                           'Давать после кормления.'
                    FROM medications m WHERE m.medication_id = v_med
                    ON CONFLICT DO NOTHING;
                END LOOP;

                -- ---- close the visit and bill it -------------------------------------------
                PERFORM sp_close_visit(v_visit);
                v_invoice := sp_generate_invoice(v_visit,
                                 CASE WHEN random() < 0.12 THEN 10 ELSE 0 END, 5);

                -- ---- payment: 84% paid in full, 9% partially, 7% still open -----------------
                SELECT total INTO v_total FROM invoices WHERE invoice_id = v_invoice;
                v_roll := random();
                -- the client pays at the front desk right after the visit
                SELECT i.issued_at + make_interval(mins => 20 + floor(random() * 90)::int)
                  INTO v_paid_at
                  FROM invoices i WHERE i.invoice_id = v_invoice;

                IF v_roll < 0.84 THEN
                    PERFORM sp_register_payment(v_invoice, v_total,
                        (ARRAY['cash','card','bank_transfer'])[1 + floor(random() * 3)::int]::payment_method,
                        5, NULL, v_paid_at);
                ELSIF v_roll < 0.93 THEN
                    PERFORM sp_register_payment(v_invoice, round(v_total / 2, 2),
                        'cash', 5, NULL, v_paid_at);
                END IF;

            END LOOP;
        END LOOP;
    END LOOP;
END
$seed$;


-- -----------------------------------------------------------------------------
-- Vaccination history: 1..3 shots per pet, species-appropriate
-- -----------------------------------------------------------------------------
DO $vacc$
DECLARE
    p RECORD;
    v RECORD;
    i INT;
BEGIN
    PERFORM setseed(0.17);
    FOR p IN SELECT pet_id, species_id FROM pets ORDER BY pet_id LOOP
        FOR v IN
            SELECT vaccine_id FROM vaccines
            WHERE species_id IS NULL OR species_id = p.species_id
            ORDER BY random()
            LIMIT (1 + floor(random() * 2))::int
        LOOP
            FOR i IN 1..(1 + floor(random() * 2))::int LOOP
                INSERT INTO vaccinations(pet_id, vaccine_id, vet_id, administered_on, batch_number)
                VALUES (p.pet_id, v.vaccine_id,
                        1 + floor(random() * 3)::int,
                        CURRENT_DATE - (i * 365) + floor(random() * 60)::int - 30,
                        'LOT-' || to_char(CURRENT_DATE - i * 365, 'YYYYMM')
                                || '-' || lpad(floor(random() * 900 + 100)::text, 3, '0'));
            END LOOP;
        END LOOP;
    END LOOP;
END
$vacc$;


-- =============================================================================
-- PART D - WHAT HAPPENS NEXT
-- =============================================================================

-- Upcoming appointments for the next working week, booked through the real
-- stored procedure (so the no-double-booking rule is exercised).
DO $future$
DECLARE
    d       DATE;
    v_vet   INT;
    v_hour  INT;
    v_pet   INT;
    v_slot  TIMESTAMP;
BEGIN
    PERFORM setseed(0.73);
    FOR d IN SELECT generate_series(CURRENT_DATE, CURRENT_DATE + 7, INTERVAL '1 day')::date
    LOOP
        CONTINUE WHEN EXTRACT(dow FROM d) = 0;
        FOR v_vet IN SELECT vet_id FROM veterinarians ORDER BY vet_id LOOP
            FOREACH v_hour IN ARRAY ARRAY[10, 13, 15, 17] LOOP
                CONTINUE WHEN random() < 0.55;
                v_slot := d + make_interval(hours => v_hour);
                CONTINUE WHEN v_slot <= LOCALTIMESTAMP;
                SELECT pet_id INTO v_pet FROM pets WHERE is_active ORDER BY random() LIMIT 1;
                PERFORM sp_book_appointment(
                    v_pet, v_vet, v_slot, 30,
                    (ARRAY['Плановый осмотр',
                           'Повторный приём после лечения',
                           'Вакцинация',
                           'Консультация по результатам анализов',
                           'Снятие швов'])[1 + floor(random() * 5)::int],
                    5);
            END LOOP;
        END LOOP;
    END LOOP;
END
$future$;

-- Scheduled preventive examinations
INSERT INTO scheduled_exams (pet_id, exam_type, due_date, status, created_by, notes) VALUES
 (1,  'Диспансеризация (возрастная, 6+ лет)', CURRENT_DATE + 12, 'planned', 5, 'Кровь + УЗИ сердца'),
 (3,  'Контроль веса и суставов',             CURRENT_DATE + 5,  'planned', 5, NULL),
 (5,  'Контроль мочекаменной болезни',        CURRENT_DATE - 9,  'planned', 5, 'Владелец не явился, перезвонить'),
 (7,  'Осмотр после травмы',                  CURRENT_DATE + 2,  'planned', 6, NULL),
 (11, 'Предоперационное обследование',        CURRENT_DATE + 20, 'planned', 6, 'Кастрация'),
 (13, 'Гериатрический осмотр',                CURRENT_DATE - 25, 'planned', 5, NULL),
 (14, 'Стоматологический осмотр',             CURRENT_DATE + 30, 'planned', 6, NULL),
 (17, 'Вакцинация от бешенства',              CURRENT_DATE + 8,  'planned', 5, NULL),
 (18, 'Плановая стерилизация - консультация', CURRENT_DATE + 15, 'planned', 6, NULL),
 (20, 'Первичный осмотр грызуна',             CURRENT_DATE + 3,  'planned', 5, NULL);

-- Mark the examinations whose date has already passed
SELECT sp_refresh_overdue_exams();

-- Realistic stock levels after all that dispensing (and two problem positions
-- so that v_stock_alerts has something to show).
UPDATE medications SET stock_qty = 48,  expiry_date = CURRENT_DATE + 400 WHERE medication_id = 1;
UPDATE medications SET stock_qty = 60,  expiry_date = CURRENT_DATE + 300 WHERE medication_id = 2;
UPDATE medications SET stock_qty = 120, expiry_date = CURRENT_DATE + 520 WHERE medication_id = 3;
UPDATE medications SET stock_qty = 35,  expiry_date = CURRENT_DATE + 210 WHERE medication_id = 4;
UPDATE medications SET stock_qty = 14,  expiry_date = CURRENT_DATE + 180 WHERE medication_id = 5;
UPDATE medications SET stock_qty = 90,  expiry_date = CURRENT_DATE + 600 WHERE medication_id = 6;
UPDATE medications SET stock_qty = 22,  expiry_date = CURRENT_DATE + 450 WHERE medication_id = 7;
UPDATE medications SET stock_qty = 6,   expiry_date = CURRENT_DATE + 45  WHERE medication_id = 8;  -- low + expiring
UPDATE medications SET stock_qty = 75,  expiry_date = CURRENT_DATE + 365 WHERE medication_id = 9;
UPDATE medications SET stock_qty = 40,  expiry_date = CURRENT_DATE + 150 WHERE medication_id = 10;
UPDATE medications SET stock_qty = 0,   expiry_date = CURRENT_DATE + 280 WHERE medication_id = 11; -- out of stock
UPDATE medications SET stock_qty = 11,  expiry_date = CURRENT_DATE + 240 WHERE medication_id = 12;


-- =============================================================================
-- PART E - FINALISE
-- =============================================================================

-- Identity columns were fed explicit values above, so their sequences must be
-- moved past the highest used id.
SELECT setval(pg_get_serial_sequence('roles',             'role_id'),      (SELECT max(role_id)      FROM roles));
SELECT setval(pg_get_serial_sequence('users',             'user_id'),      (SELECT max(user_id)      FROM users));
SELECT setval(pg_get_serial_sequence('owners',            'owner_id'),     (SELECT max(owner_id)     FROM owners));
SELECT setval(pg_get_serial_sequence('veterinarians',     'vet_id'),       (SELECT max(vet_id)       FROM veterinarians));
SELECT setval(pg_get_serial_sequence('species',           'species_id'),   (SELECT max(species_id)   FROM species));
SELECT setval(pg_get_serial_sequence('breeds',            'breed_id'),     (SELECT max(breed_id)     FROM breeds));
SELECT setval(pg_get_serial_sequence('pets',              'pet_id'),       (SELECT max(pet_id)       FROM pets));
SELECT setval(pg_get_serial_sequence('services',          'service_id'),   (SELECT max(service_id)   FROM services));
SELECT setval(pg_get_serial_sequence('medications',       'medication_id'),(SELECT max(medication_id) FROM medications));
SELECT setval(pg_get_serial_sequence('vaccines',          'vaccine_id'),   (SELECT max(vaccine_id)   FROM vaccines));
SELECT setval(pg_get_serial_sequence('diagnosis_catalog', 'diagnosis_id'), (SELECT max(diagnosis_id) FROM diagnosis_catalog));

REFRESH MATERIALIZED VIEW mv_clinic_kpi;
ANALYZE;

-- Quick sanity report
SELECT 'owners' AS table_name, count(*) FROM owners
UNION ALL SELECT 'pets',         count(*) FROM pets
UNION ALL SELECT 'appointments', count(*) FROM appointments
UNION ALL SELECT 'visits',       count(*) FROM visits
UNION ALL SELECT 'prescriptions',count(*) FROM prescriptions
UNION ALL SELECT 'vaccinations', count(*) FROM vaccinations
UNION ALL SELECT 'invoices',     count(*) FROM invoices
UNION ALL SELECT 'payments',     count(*) FROM payments
UNION ALL SELECT 'audit_log',    count(*) FROM audit_log
ORDER BY 1;
