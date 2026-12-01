BEGIN;
SET LOCAL search_path = egorov_food, exts, public; 
-- Клиенты
CREATE TABLE client (
    -- PRIMARY KEY / UUID: идентификатор клиента (BR-11.1).
    client_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL + UNIQUE: регистрация по логину, логин уникален (BR-2.1, BR-2.2).
    login varchar(50) NOT NULL UNIQUE,
    -- NOT NULL + CHECK: пароль хранится в виде MD5 (BR-2.3; 32 hex-символа — формат MD5).
    password char(32) NOT NULL CHECK (password ~ '^[0-9a-f]{32}$'),
    -- NOT NULL + UNIQUE: телефон обязателен и уникален (BR-2.1, BR-2.2). E.164 — технический формат, BR его явно не задаёт.
    phone_number varchar(16) NOT NULL UNIQUE
        CHECK (phone_number ~ '^\+[1-9][0-9]{6,14}$'),
    -- CHECK: логин не пустой (BR-2.1; BR-11.3).
    CHECK (btrim(login) <> '')
);

-- Адреса
CREATE TABLE address (
    -- PRIMARY KEY / UUID: идентификатор адреса (BR-11.1).
    address_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: улица и номер дома входят в описание адреса (BR-3.1; BR-11.3).
    street varchar(150) NOT NULL,
    -- NOT NULL: номер дома обязателен (BR-3.1; BR-11.3).
    house_number varchar(20) NOT NULL,
    -- NULL разрешён: квартира/офис необязательны (BR-3.2).
    apartment_office varchar(20),
    -- UNIQUE NULLS NOT DISTINCT: один физический адрес не дублируется, в том числе при NULL квартиры/офиса (BR-3.1, BR-3.3).
    UNIQUE NULLS NOT DISTINCT (street, house_number, apartment_office)
);

-- Связь клиентов и адресов. Адрес сохраняется при удалении клиента (BR-3.5).
CREATE TABLE client_address (
    -- NOT NULL: связь обязательно содержит клиента и адрес (BR-2.4, BR-2.5).
    client_id uuid NOT NULL,
    -- NOT NULL: связь обязательно содержит клиента и адрес (BR-2.4, BR-2.5).
    address_id uuid NOT NULL,
    -- PRIMARY KEY: одну пару клиент–адрес нельзя привязать дважды (BR-2.5).
    PRIMARY KEY (client_id, address_id),
    -- FK: связь с существующим клиентом (BR-2.4); CASCADE удаляет только связь, не адрес (BR-3.5).
    FOREIGN KEY (client_id) REFERENCES client(client_id) ON DELETE CASCADE,
    -- FK: связь с существующим адресом (BR-2.4); RESTRICT помогает сохранить адрес (BR-3.5).
    FOREIGN KEY (address_id) REFERENCES address(address_id) ON DELETE RESTRICT
);

-- Рестораны
CREATE TABLE restaurant (
    -- PRIMARY KEY / UUID: идентификатор ресторана (BR-11.1).
    restaurant_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: у ресторана есть название (BR-4.1; BR-11.3).
    restaurant_name varchar(100) NOT NULL,
    -- NOT NULL + UNIQUE: у ресторана один адрес, общий адрес двух ресторанов запрещён (BR-3.3, BR-3.4).
    address_id uuid NOT NULL UNIQUE,
    -- NOT NULL: описание ресторана предусмотрено (BR-4.1; BR-11.3).
    description text NOT NULL,
    -- NOT NULL: задано время открытия (BR-4.4; BR-11.3).
    work_start time NOT NULL,
    -- NOT NULL: задано время закрытия (BR-4.4; BR-11.3).
    work_end time NOT NULL,
    -- NULL допустим до появления отзывов; диапазон 0–5 (BR-4.2, BR-9.7).
    rating numeric(3,2),
    -- NOT NULL + ENUM: допустимые статусы ресторана (BR-4.3, BR-11.5).
    status restaurant_status NOT NULL,
    -- FK: адрес ресторана существует; RESTRICT сохраняет адрес и историю (BR-3.3–3.5).
    FOREIGN KEY (address_id) REFERENCES address(address_id) ON DELETE RESTRICT,
    -- CHECK: название не пустое (BR-4.1; BR-11.3).
    CHECK (btrim(restaurant_name) <> ''),
    -- CHECK: описание не пустое (BR-4.1; BR-11.3).
    CHECK (btrim(description) <> ''),
    -- CHECK: время закрытия позже времени открытия (BR-4.4).
    CHECK (work_end > work_start),
    -- CHECK: рейтинг от 0 до 5 (BR-4.2).
    CHECK (rating IS NULL OR rating BETWEEN 0 AND 5)
);

-- Реквизиты ресторана вынесены отдельно (BR-4.5).
CREATE TABLE restaurant_company_details (
    -- PRIMARY KEY: одна запись реквизитов на ресторан (BR-4.5).
    restaurant_id uuid PRIMARY KEY,
    -- NOT NULL: ИНН входит в юридические реквизиты (BR-4.5; BR-11.3).
    inn varchar(12) NOT NULL,
    -- NOT NULL: ОГРН входит в юридические реквизиты (BR-4.5; BR-11.3).
    ogrn varchar(15) NOT NULL,
    -- NOT NULL: расчётный счёт входит в юридические реквизиты (BR-4.5; BR-11.3).
    bank_account varchar(20) NOT NULL,
    -- FK: реквизиты принадлежат существующему ресторану (BR-4.5); CASCADE удаляет зависимые реквизиты.
    FOREIGN KEY (restaurant_id) REFERENCES restaurant(restaurant_id) ON DELETE CASCADE
);

-- Курьеры
CREATE TABLE courier (
    -- PRIMARY KEY / UUID: идентификатор курьера (BR-11.1).
    courier_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: телефон курьера обязателен (BR-6.1). UNIQUE и E.164 — дополнительные технические решения, явно не заданные BR.
    phone_number varchar(16) NOT NULL UNIQUE
        CHECK (phone_number ~ '^\+[1-9][0-9]{6,14}$'),
    -- NOT NULL + ENUM: допустимые статусы курьера (BR-6.2, BR-11.5).
    status courier_status NOT NULL,
    -- NOT NULL: дата найма курьера (BR-6.1; BR-11.3).
    hire_date date NOT NULL,
    -- NULL разрешён для работающего курьера (BR-6.3).
    dismissal_date date,
    -- NOT NULL + DEFAULT: коэффициент обязателен, начальное значение 0.1 (BR-6.4, BR-6.5).
    coefficient numeric(3,2) NOT NULL DEFAULT 0.10,
    -- CHECK: дата увольнения не раньше даты найма; логическая проверка дат, отдельного BR нет.
    CHECK (dismissal_date IS NULL OR dismissal_date >= hire_date),
    -- CHECK: коэффициент от 0.1 до 0.5 включительно (BR-6.4).
    CHECK (coefficient BETWEEN 0.1 AND 0.5),
    -- Уволенный курьер обязательно должен иметь дату увольнения (BR-6.3).
    -- CHECK: уволенный имеет дату увольнения, работающий может не иметь её (BR-6.3).
    CHECK ((status = 'уволен') = (dismissal_date IS NOT NULL))
);

-- ФИО курьера хранится отдельно.
CREATE TABLE courier_fio (
    -- PRIMARY KEY: одна запись ФИО на курьера; наличие ФИО требуется (BR-6.1).
    courier_id uuid PRIMARY KEY,
    -- NOT NULL: фамилия обязательна как часть ФИО (BR-6.1; BR-11.3).
    last_name varchar(60) NOT NULL,
    -- NOT NULL: имя обязательно как часть ФИО (BR-6.1; BR-11.3).
    first_name varchar(60) NOT NULL,
    -- NULL разрешён: BR-6.1 требует ФИО, но не уточняет обязательность отчества; решение модели.
    middle_name varchar(60),
    -- FK: ФИО относится к существующему курьеру (BR-6.1); CASCADE удаляет зависимую запись ФИО.
    FOREIGN KEY (courier_id) REFERENCES courier(courier_id) ON DELETE CASCADE
);

-- Выплаты курьерам. coefficient_used хранит коэффициент, применённый
-- при расчёте выплаты, а не обязательно текущий коэффициент курьера (BR-6.4, BR-10.2).
CREATE TABLE courier_pay (
    -- NOT NULL: год расчёта выплаты (BR-10.2; BR-11.3).
    year integer NOT NULL,
    -- NOT NULL: месяц расчёта выплаты (BR-10.2; BR-11.3).
    month integer NOT NULL,
    -- NOT NULL: выплата относится к конкретному курьеру (BR-10.2).
    courier_id uuid NOT NULL,
    -- NOT NULL: сумма выплаты рассчитывается процедурой (BR-10.2).
    amount numeric(12,2) NOT NULL,
    -- NOT NULL: сохраняется коэффициент, применённый для расчёта зарплаты (BR-10.2).
    coefficient_used numeric(3,2) NOT NULL,
    -- PRIMARY KEY: не более одной выплаты курьеру за месяц (BR-10.3).
    PRIMARY KEY (year, month, courier_id),
    -- FK: выплата связана с существующим курьером; RESTRICT сохраняет историю выплат (BR-10.2, BR-10.7).
    FOREIGN KEY (courier_id) REFERENCES courier(courier_id) ON DELETE RESTRICT,
    -- CHECK диапазона года 1990–2100: технический диапазон, прямо не установленный BR.
    CHECK (year BETWEEN 1990 AND 2100),
    -- CHECK: номер месяца от 1 до 12 (BR-10.2 — ежемесячный расчёт).
    CHECK (month BETWEEN 1 AND 12),
    -- CHECK: зарплата неотрицательна (BR-10.4).
    CHECK (amount >= 0),
    -- CHECK: применённый коэффициент в диапазоне 0.1–0.5 (BR-6.4, BR-10.2).
    CHECK (coefficient_used BETWEEN 0.1 AND 0.5)
);

-- Категории блюд
CREATE TABLE product_category (
    -- PRIMARY KEY / UUID: идентификатор категории (BR-5.7, BR-11.1).
    product_category_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: у категории есть название (BR-5.7; BR-11.3). UNIQUE — дополнительное решение: уникальность названий прямо не оговорена.
    product_category_name varchar(100) NOT NULL UNIQUE,
    -- CHECK: название категории не пустое (BR-5.7; BR-11.3).
    CHECK (btrim(product_category_name) <> '')
);

-- Блюда
CREATE TABLE product (
    -- PRIMARY KEY / UUID: идентификатор блюда (BR-11.1).
    product_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: у блюда есть название (BR-5.2; BR-11.3).
    product_name varchar(100) NOT NULL,
    -- NOT NULL: блюдо принадлежит ровно одной категории (BR-5.1).
    product_category_id uuid NOT NULL,
    -- NOT NULL: у блюда есть цена (BR-5.2; BR-11.3).
    price numeric(10,2) NOT NULL,
    -- NOT NULL: блюдо принадлежит ровно одному ресторану (BR-5.1).
    restaurant_id uuid NOT NULL,
    -- NULL разрешён: фотография необязательна (BR-5.6).
    photo_url text,
    -- NULL допустим до отзывов; диапазон 0–5 (BR-5.4, BR-9.7).
    rating numeric(3,2),
    -- NOT NULL + ENUM: допустимые статусы блюда (BR-5.5, BR-11.5).
    status product_status NOT NULL,
    -- NOT NULL: описание блюда (BR-5.2; BR-11.3).
    description text NOT NULL,
    -- FK: категория блюда должна существовать (BR-5.1, BR-5.7).
    FOREIGN KEY (product_category_id) REFERENCES product_category(product_category_id) ON DELETE RESTRICT,
    -- FK: ресторан блюда должен существовать (BR-5.1).
    FOREIGN KEY (restaurant_id) REFERENCES restaurant(restaurant_id) ON DELETE RESTRICT,
    -- CHECK: цена неотрицательна (BR-5.3).
    CHECK (price >= 0),
    -- CHECK: если фото указано, это URL (BR-5.6).
    CHECK (photo_url IS NULL OR photo_url ~* '^https?://\S+$'),
    -- CHECK: рейтинг от 0 до 5 (BR-5.4).
    CHECK (rating IS NULL OR rating BETWEEN 0 AND 5)
);

-- Заказы
CREATE TABLE "order" (
    -- PRIMARY KEY / UUID: идентификатор заказа (BR-11.1).
    order_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: заказ доставляет курьер (BR-7.5).
    courier_id uuid NOT NULL,
    -- NOT NULL: заказ оформляет клиент (BR-7.1, BR-7.2).
    client_id uuid NOT NULL,
    -- NOT NULL: заказ доставляется по одному адресу (BR-7.4).
    address_id uuid NOT NULL,
    -- NOT NULL: заказ привязан к одному ресторану (BR-7.2).
    restaurant_id uuid NOT NULL,
    -- NOT NULL: время создания заказа фиксируется (BR-7.1, BR-7.12).
    order_timestamp timestamp NOT NULL,
    -- NULL до доставки; заполняется при статусе «доставлен» (BR-7.12).
    delivery_timestamp timestamp,
    -- NOT NULL: сумма блюд в заказе (BR-7.10).
    order_amount numeric(12,2) NOT NULL,
    -- NOT NULL: комиссия заказа (BR-7.10).
    commission numeric(12,2) NOT NULL,
    -- NOT NULL: итоговая сумма заказа (BR-7.10).
    total_amount numeric(12,2) NOT NULL,
    -- NOT NULL + ENUM: статус заказа из списка (BR-7.6, BR-7.7, BR-11.5).
    status order_status NOT NULL,
    -- NOT NULL + ENUM: агрегированный статус оплаты (BR-7.8, BR-7.9, BR-11.5).
    pay_status order_pay_status NOT NULL,
    -- NOT NULL: поле описания обязательно по общему правилу обязательности (BR-11.3); отдельное содержательное правило для него не задано
	-- После первой работы было замечание, что ограничение комментария не нужно, не знаю это ли комментарий.
    description text, --NOT NULL,
    -- FK: курьер заказа должен существовать (BR-7.5).
    FOREIGN KEY (courier_id) REFERENCES courier(courier_id) ON DELETE RESTRICT,
    -- FK: клиент заказа должен существовать (BR-7.1, BR-7.2).
    FOREIGN KEY (client_id) REFERENCES client(client_id) ON DELETE RESTRICT,
    -- FK: адрес доставки должен существовать; RESTRICT помогает сохранить историю (BR-3.5, BR-7.4).
    FOREIGN KEY (address_id) REFERENCES address(address_id) ON DELETE RESTRICT,
    -- Составной FK: адрес заказа должен быть привязан к этому клиенту (BR-7.4).
    FOREIGN KEY (client_id, address_id)
        REFERENCES client_address(client_id, address_id) ON DELETE RESTRICT,
    -- FK: ресторан заказа должен существовать (BR-7.2).
    FOREIGN KEY (restaurant_id) REFERENCES restaurant(restaurant_id) ON DELETE RESTRICT,
    -- Нужен для составного FK из payment, чтобы сумма оплаты совпадала с заказом.
    -- UNIQUE: технический ключ для FK оплаты, который проверяет равенство суммы платежа сумме заказа (BR-8.4).
    UNIQUE (order_id, total_amount),
    -- UNIQUE: технический ключ для FK отзыва, связывающего заказ с его клиентом (BR-9.2).
    UNIQUE (order_id, client_id),
    -- UNIQUE: технический ключ для FK отзыва, проверяющего ресторан заказа (BR-9.2).
    UNIQUE (order_id, restaurant_id),
    -- CHECK: сумма блюд неотрицательна; согласуется с ценами блюд и расчётом заказа (BR-5.3, BR-7.10).
    CHECK (order_amount >= 0),
    -- CHECK: комиссия неотрицательна; комиссия составляет 10% суммы блюд (BR-1.4, BR-7.10).
    CHECK (commission >= 0),
    -- CHECK: минимальная сумма заказа 1000 ₽ (BR-1.8, BR-7.11).
    CHECK (total_amount >= 1000),
    -- CHECK: общая сумма равна сумме блюд плюс комиссия (BR-7.10).
    CHECK (total_amount = order_amount + commission),
    -- BR-7.10: комиссия составляет 10% от суммы заказа,
    -- итоговая сумма равна сумме заказа плюс комиссия.
    -- CHECK: комиссия составляет 10% суммы блюд (BR-1.4, BR-7.10).
    CHECK (commission = round(order_amount * 0.10, 2)),
    -- CHECK: время доставки не раньше времени создания (BR-7.13).
    CHECK (delivery_timestamp IS NULL OR delivery_timestamp >= order_timestamp),
    -- CHECK: доставленный заказ обязан иметь время окончания доставки (BR-7.12).
    CHECK (status <> 'доставлен' OR delivery_timestamp IS NOT NULL)
);

-- Попытки оплаты
CREATE TABLE payment (
    -- PRIMARY KEY / UUID: идентификатор попытки оплаты (BR-11.1).
    payment_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: каждая попытка оплаты относится к заказу (BR-8.1).
    order_id uuid NOT NULL,
    -- NOT NULL + ENUM: тип оплаты каждой попытки (BR-8.2, BR-8.6, BR-11.5).
    payment_type payment_type NOT NULL,
    -- NOT NULL: сумма попытки оплаты (BR-8.2, BR-8.4).
    amount numeric(12,2) NOT NULL,
    -- NOT NULL + UNIQUE: внешний ID транзакции уникален (BR-8.2, BR-8.3).
    transaction_id varchar(150) NOT NULL UNIQUE,
    -- NOT NULL: дата и время транзакции (BR-8.2).
    transaction_timestamp timestamp NOT NULL,
    -- NOT NULL + ENUM: статус попытки оплаты (BR-8.2, BR-11.5).
    status payment_status NOT NULL,
    -- Составной FK: сумма попытки оплаты равна общей сумме заказа (BR-8.4).
    FOREIGN KEY (order_id, amount)
        REFERENCES "order"(order_id, total_amount)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    -- CHECK: платёж положительный; также следует из BR-8.4 и минимальной суммы заказа BR-7.11.
    CHECK (amount > 0),
    -- CHECK: ID транзакции не пустой (BR-8.3; BR-11.3).
    CHECK (length(trim(transaction_id)) > 0)
);

-- На один заказ допускается не более одной успешной попытки оплаты (BR-8.1).
-- Частичный UNIQUE INDEX: не более одной успешной попытки оплаты на заказ (BR-8.1).
-- BR-8.1 требует ровно одну успешную попытку; индекс гарантирует максимум одну
CREATE UNIQUE INDEX payment_one_success_per_order
    ON payment(order_id)
    WHERE status = 'успех';

-- Позиции заказа. Количество может быть дробным (BR-7.15).
CREATE TABLE order_structure (
    -- NOT NULL: позиция относится к заказу (BR-7.14).
    order_id uuid NOT NULL,
    -- NOT NULL: позиция содержит блюдо (BR-7.14).
    product_id uuid NOT NULL,
    -- NOT NULL: количество обязательно (BR-7.14).
    quantity numeric(10,3) NOT NULL,
    -- PRIMARY KEY: одно блюдо не повторяется в заказе (BR-7.16).
    PRIMARY KEY (order_id, product_id),
    -- FK: позиция относится к существующему заказу (BR-7.14).
    FOREIGN KEY (order_id) REFERENCES "order"(order_id) ON DELETE CASCADE,
    -- FK: позиция ссылается на существующее блюдо (BR-7.14).
    -- FK: позиция ссылается на существующее блюдо (BR-7.14). Сам по себе этот FK не проверяет, что блюдо принадлежит ресторану заказа; это отдельное требование BR-7.3, которое данным ограничением не обеспечено.
    FOREIGN KEY (product_id) REFERENCES product(product_id) ON DELETE RESTRICT,
    -- CHECK: количество положительное; дробные количества разрешены (BR-7.15).
    CHECK (quantity > 0)
);

-- Отзывы. entity_id и entity_type сохранены для FOOD-105.
-- Вспомогательные поля обеспечивают декларативную проверку BR-9.2.
CREATE TABLE review (
    -- PRIMARY KEY / UUID: идентификатор отзыва (BR-11.1).
    review_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    -- NOT NULL: отзыв связан с клиентом (BR-9.2).
    client_id uuid NOT NULL,
    -- NOT NULL: дата отзыва обязательна (BR-9.3).
    review_timestamp timestamp NOT NULL,
    -- NOT NULL: отзыв указывает конкретный объект (BR-9.1, BR-9.2).
    entity_id uuid NOT NULL,
    -- NOT NULL + ENUM: тип объекта — блюдо, ресторан или заказ (BR-9.1, BR-11.5).
    entity_type review_entity_type NOT NULL,
    -- NOT NULL: отзыв обязательно связан с конкретным заказом (BR-9.2).
    order_id uuid NOT NULL,
    -- NULL для других типов отзывов; значение для блюда проверяется CHECK и FK (BR-9.1, BR-9.2).
    product_id uuid,
    -- NULL для других типов отзывов; значение для ресторана проверяется CHECK и FK (BR-9.1, BR-9.2).
    restaurant_id uuid,
    -- NULL для других типов отзывов; значение для отзыва на заказ проверяется CHECK и FK (BR-9.1, BR-9.2).
    reviewed_order_id uuid,
    -- NOT NULL: текст отзыва обязателен (BR-9.3).
    description text NOT NULL,
    -- NULL разрешён: фотография отзыва необязательна (BR-9.3).
    photo_url text,
    -- NOT NULL: рейтинг отзыва обязателен (BR-9.3, BR-9.4).
    rating numeric(2,1) NOT NULL,

    -- Составной FK: отзыв может оставить только клиент, оформивший этот заказ (BR-9.2).
    FOREIGN KEY (order_id, client_id)
        REFERENCES "order" (order_id, client_id) ON DELETE RESTRICT,
    -- Составной FK: блюдо в отзыве должно присутствовать в указанном заказе (BR-9.2).
    FOREIGN KEY (order_id, product_id)
        REFERENCES order_structure (order_id, product_id) ON DELETE RESTRICT,
    -- Составной FK: ресторан отзыва должен совпадать с рестораном заказа (BR-9.2).
    FOREIGN KEY (order_id, restaurant_id)
        REFERENCES "order" (order_id, restaurant_id) ON DELETE RESTRICT,
    -- FK: отзыв на заказ ссылается на существующий заказ (BR-9.1, BR-9.2).
    FOREIGN KEY (reviewed_order_id)
        REFERENCES "order" (order_id) ON DELETE RESTRICT,

    -- CHECK: рейтинг отзыва от 1 до 5 (BR-9.4).
    CHECK (rating BETWEEN 1 AND 5),
    -- CHECK: entity_type должен соответствовать ровно одному заполненному вспомогательному полю; entity_id должен совпадать с ID объекта (BR-9.1, BR-9.2; FOOD-105 использует entity_type/entity_id для BR-9.6).
    CHECK (
        (entity_type = 'блюдо'
            AND product_id IS NOT NULL
            AND restaurant_id IS NULL
            AND reviewed_order_id IS NULL
            AND entity_id = product_id)
        OR
        (entity_type = 'ресторан'
            AND product_id IS NULL
            AND restaurant_id IS NOT NULL
            AND reviewed_order_id IS NULL
            AND entity_id = restaurant_id)
        OR
        (entity_type = 'заказ'
            AND product_id IS NULL
            AND restaurant_id IS NULL
            AND reviewed_order_id IS NOT NULL
            AND entity_id = reviewed_order_id
            AND reviewed_order_id = order_id)
    )
);

-- UNIQUE INDEX: не более одного отзыва на блюдо в рамках заказа (BR-9.5).
CREATE UNIQUE INDEX uq_review_product
    ON review (order_id, product_id)
    WHERE entity_type = 'блюдо';

-- UNIQUE INDEX: не более одного отзыва на ресторан в рамках заказа (BR-9.5).
CREATE UNIQUE INDEX uq_review_restaurant
    ON review (order_id, restaurant_id)
    WHERE entity_type = 'ресторан';

-- UNIQUE INDEX: не более одного отзыва на заказ в рамках заказа (BR-9.5).
CREATE UNIQUE INDEX uq_review_order
    ON review (order_id)
    WHERE entity_type = 'заказ';

--ROLLBACK;
COMMIT;






-- DROP TABLE IF EXISTS review CASCADE;
-- DROP TABLE IF EXISTS payment CASCADE;
-- DROP TABLE IF EXISTS order_structure CASCADE;
-- DROP TABLE IF EXISTS "order" CASCADE;

-- DROP TABLE IF EXISTS courier_pay CASCADE;
-- DROP TABLE IF EXISTS courier_fio CASCADE;
-- DROP TABLE IF EXISTS courier CASCADE;

-- DROP TABLE IF EXISTS product CASCADE;
-- DROP TABLE IF EXISTS product_category CASCADE;

-- DROP TABLE IF EXISTS restaurant_company_details CASCADE;
-- DROP TABLE IF EXISTS restaurant CASCADE;

-- DROP TABLE IF EXISTS client_address CASCADE;
-- DROP TABLE IF EXISTS address CASCADE;
-- DROP TABLE IF EXISTS client CASCADE;
