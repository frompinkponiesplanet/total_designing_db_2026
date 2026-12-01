-- FOOD-102. Генератор тестовых данных для PostgreSQL 15+.
-- Повторный вызов добавляет новый независимый набор данных.
-- Уникальные значения формируются через UUID; пароли хранятся в MD5 (BR-2.3).

CREATE OR REPLACE PROCEDURE egorov_food.insert_test_data(value int)
LANGUAGE plpgsql
AS $$
DECLARE
    v_i int;
    v_j int;
    v_try int;

    v_id uuid;
    v_client_id uuid;
    v_address_id uuid;
    v_restaurant_id uuid;
    v_courier_id uuid;
    v_product_id uuid;
    v_order_id uuid;

    -- Массивы содержат только UUID текущего запуска, а не справочные данные.
    v_clients uuid[] := '{}';
    v_restaurants uuid[] := '{}';
    v_couriers uuid[] := '{}';

    v_price numeric(10,2);
    v_quantity numeric(10,3);
    v_order_amount numeric(12,2);
    v_commission numeric(12,2);
    v_total_amount numeric(12,2);

    v_order_timestamp timestamp;
    v_delivery_timestamp timestamp;
    v_order_status egorov_food.order_status;
    v_review_type egorov_food.review_entity_type;

    v_month date;
    v_coefficient numeric(3,2);
    v_delivered_count bigint;
    v_commission_sum numeric(12,2);
BEGIN
    IF value IS NULL OR value < 1 THEN
        RAISE EXCEPTION 'Параметр value должен быть целым числом >= 1';
    END IF;

    -- 1. Клиенты и четыре адреса каждого клиента.
    FOR v_i IN 1..value LOOP
        v_try := 0;
        LOOP
            v_try := v_try + 1;
            v_id := NULL;

            INSERT INTO egorov_food.client (login, password, phone_number)
            VALUES (
                replace(exts.uuid_generate_v4()::text, '-', ''),
                md5(random()::text),
                '+7' || substr(
                    translate(replace(exts.uuid_generate_v4()::text, '-', ''),
                              'abcdef', '123456'),
                    1, 10
                )
            )
            ON CONFLICT DO NOTHING
            RETURNING client_id INTO v_id;

            EXIT WHEN v_id IS NOT NULL;
            IF v_try >= 100 THEN
                RAISE EXCEPTION 'Не удалось создать уникальные данные клиента';
            END IF;
        END LOOP;

        v_clients := array_append(v_clients, v_id);

        FOR v_j IN 1..4 LOOP
            INSERT INTO egorov_food.address
                (street, house_number, apartment_office)
            VALUES (
                replace(exts.uuid_generate_v4()::text, '-', ''),
                (1 + floor(random() * 200))::int::text,
                CASE WHEN random() < 0.5 THEN NULL
                     ELSE (1 + floor(random() * 300))::int::text END
            )
            RETURNING address_id INTO v_address_id;

            INSERT INTO egorov_food.client_address (client_id, address_id)
            VALUES (v_id, v_address_id);
        END LOOP;
    END LOOP;

    -- 2. Рестораны: каждому выделяется отдельный адрес и реквизиты.
    FOR v_i IN 1..value LOOP
        INSERT INTO egorov_food.address
            (street, house_number, apartment_office)
        VALUES (
            replace(exts.uuid_generate_v4()::text, '-', ''),
            (1 + floor(random() * 200))::int::text,
            NULL
        )
        RETURNING address_id INTO v_address_id;

        INSERT INTO egorov_food.restaurant
            (restaurant_name, address_id, description, work_start, work_end, status)
        VALUES (
            replace(exts.uuid_generate_v4()::text, '-', ''),
            v_address_id,
            md5(random()::text),
            '08:00',
            '22:00',
            'активен'
        )
        RETURNING restaurant_id INTO v_restaurant_id;

        v_restaurants := array_append(v_restaurants, v_restaurant_id);

        INSERT INTO egorov_food.restaurant_company_details
            (restaurant_id, inn, ogrn, bank_account)
        VALUES (
            v_restaurant_id,
            lpad(floor(random() * 1000000000000)::bigint::text, 12, '0'),
            lpad(floor(random() * 10000000000000)::bigint::text, 13, '0'),
            lpad(floor(random() * 100000000000000000000)::numeric(20,0)::text, 20, '0')
        );
    END LOOP;

    -- 3. Курьеры. Все курьеры активны; это гарантирует BR-6.6.
    -- Дата найма позволяет начислить выплаты за все шесть месяцев окна.
    FOR v_i IN 1..value LOOP
        v_try := 0;
        LOOP
            v_try := v_try + 1;
            v_id := NULL;

            INSERT INTO egorov_food.courier
                (phone_number, status, hire_date, dismissal_date, coefficient)
            VALUES (
                '+7' || substr(
                    translate(replace(exts.uuid_generate_v4()::text, '-', ''),
                              'abcdef', '123456'),
                    1, 10
                ),
                CASE WHEN v_i = 1 THEN 'свободен'::egorov_food.courier_status
                     ELSE (
                         SELECT s
                         FROM unnest(enum_range(NULL::egorov_food.courier_status)) AS x(s)
                         WHERE s <> 'уволен'
                         ORDER BY random()
                         LIMIT 1
                     )
                END,
                (date_trunc('month', current_date) - interval '5 months')::date,
                NULL,
                0.10
            )
            ON CONFLICT DO NOTHING
            RETURNING courier_id INTO v_id;

            EXIT WHEN v_id IS NOT NULL;
            IF v_try >= 100 THEN
                RAISE EXCEPTION 'Не удалось создать уникальный телефон курьера';
            END IF;
        END LOOP;

        v_couriers := array_append(v_couriers, v_id);

        INSERT INTO egorov_food.courier_fio
            (courier_id, last_name, first_name, middle_name)
        VALUES (
            v_id,
            substr(replace(exts.uuid_generate_v4()::text, '-', ''), 1, 12),
            substr(replace(exts.uuid_generate_v4()::text, '-', ''), 1, 12),
            CASE WHEN random() < 0.5 THEN NULL
                 ELSE substr(replace(exts.uuid_generate_v4()::text, '-', ''), 1, 12) END
        );
    END LOOP;

    -- 4. Категории.
    FOR v_i IN 1..value LOOP
        INSERT INTO egorov_food.product_category (product_category_name)
        VALUES (replace(exts.uuid_generate_v4()::text, '-', ''));
    END LOOP;

    -- 5. Пять блюд для каждого нового ресторана.
    -- Цена от 910 ₽ гарантирует минимальную сумму заказа даже для одной позиции.
    FOREACH v_restaurant_id IN ARRAY v_restaurants LOOP
        FOR v_j IN 1..5 LOOP
            INSERT INTO egorov_food.product
                (product_name, product_category_id, price, restaurant_id,
                 photo_url, status, description)
            VALUES (
                replace(exts.uuid_generate_v4()::text, '-', ''),
                (SELECT product_category_id
                 FROM egorov_food.product_category
                 ORDER BY random()
                 LIMIT 1),
                round((910 + random() * 1090)::numeric, 2),
                v_restaurant_id,
                NULL,
                'доступно',
                md5(random()::text)
            );
        END LOOP;
    END LOOP;

    -- 6. Заказы, состав, оплаты и отзывы.
    -- Для каждого заказа выбираются клиентский адрес, ресторан, его блюдо и курьер
    -- только из набора, созданного текущим вызовом процедуры.
    FOR v_i IN 1..(5 * value) LOOP
        v_client_id := v_clients[floor(random() * cardinality(v_clients))::int + 1];

        SELECT ca.address_id
          INTO v_address_id
          FROM egorov_food.client_address ca
         WHERE ca.client_id = v_client_id
         ORDER BY random()
         LIMIT 1;

        v_restaurant_id :=
            v_restaurants[floor(random() * cardinality(v_restaurants))::int + 1];

        v_courier_id :=
            v_couriers[floor(random() * cardinality(v_couriers))::int + 1];

        SELECT p.product_id, p.price
          INTO v_product_id, v_price
          FROM egorov_food.product p
         WHERE p.restaurant_id = v_restaurant_id
         ORDER BY random()
         LIMIT 1;

        v_quantity := (1 + floor(random() * 3))::numeric(10,3);
        v_order_amount := round(v_price * v_quantity, 2);
        v_commission := round(v_order_amount * 0.10, 2);
        v_total_amount := v_order_amount + v_commission;

        v_order_timestamp :=
            localtimestamp - random() * interval '179 days';

        IF v_order_timestamp < localtimestamp - interval '3 days'
           AND random() < 0.8 THEN
            v_order_status := 'доставлен';
            v_delivery_timestamp := LEAST(
                v_order_timestamp + (15 + floor(random() * 106))::int * interval '1 minute',
                localtimestamp
            );
        ELSE
            SELECT s
              INTO v_order_status
              FROM unnest(enum_range(NULL::egorov_food.order_status)) AS x(s)
             WHERE s <> 'доставлен'
             ORDER BY random()
             LIMIT 1;
            v_delivery_timestamp := NULL;
        END IF;

        INSERT INTO egorov_food."order"
            (courier_id, client_id, address_id, restaurant_id,
             order_timestamp, delivery_timestamp, order_amount,
             commission, total_amount, status, pay_status, description)
        VALUES (
            v_courier_id, v_client_id, v_address_id, v_restaurant_id,
            v_order_timestamp, v_delivery_timestamp, v_order_amount,
            v_commission, v_total_amount, v_order_status, 'ожидает',
            md5(random()::text)
        )
        RETURNING order_id INTO v_order_id;

        INSERT INTO egorov_food.order_structure (order_id, product_id, quantity)
        VALUES (v_order_id, v_product_id, v_quantity);

        -- BR-8.1: одна успешная попытка на каждый заказ.
        -- При 5 * value заказов это также даёт требуемые 5 * value платежей.
        INSERT INTO egorov_food.payment
            (order_id, payment_type, amount, transaction_id,
             transaction_timestamp, status)
        VALUES (
            v_order_id,
            (SELECT s
             FROM unnest(enum_range(NULL::egorov_food.payment_type)) AS x(s)
             ORDER BY random()
             LIMIT 1),
            v_total_amount,
            replace(exts.uuid_generate_v4()::text, '-', ''),
            LEAST(v_order_timestamp + random() * interval '2 hours', localtimestamp),
            'успех'
        );

        -- BR-9.2 не требует, чтобы заказ был доставлен: отзыв относится
        -- к объекту, который действительно присутствует в заказе.
        v_review_type :=
            (enum_range(NULL::egorov_food.review_entity_type))[
                floor(random() * cardinality(
                    enum_range(NULL::egorov_food.review_entity_type)
                ))::int + 1
            ];

        INSERT INTO egorov_food.review
            (client_id, review_timestamp, entity_id, entity_type, order_id,
             product_id, restaurant_id, reviewed_order_id,
             description, photo_url, rating)
        VALUES (
            v_client_id,
            LEAST(v_order_timestamp + interval '1 day', localtimestamp),
            CASE v_review_type
                WHEN 'блюдо' THEN v_product_id
                WHEN 'ресторан' THEN v_restaurant_id
                ELSE v_order_id
            END,
            v_review_type,
            v_order_id,
            CASE WHEN v_review_type = 'блюдо' THEN v_product_id END,
            CASE WHEN v_review_type = 'ресторан' THEN v_restaurant_id END,
            CASE WHEN v_review_type = 'заказ' THEN v_order_id END,
            md5(random()::text),
            NULL,
            (1 + floor(random() * 5))::numeric(2,1)
        );
    END LOOP;

    -- 7. Рейтинги новых блюд и ресторанов по всем существующим отзывам.
    -- Если отзывов нет, рейтинг остаётся NULL.
    UPDATE egorov_food.product p
       SET rating = (
           SELECT round(avg(r.rating), 2)
             FROM egorov_food.review r
            WHERE r.entity_type = 'блюдо'
              AND r.entity_id = p.product_id
       )
     WHERE p.restaurant_id = ANY(v_restaurants);

    UPDATE egorov_food.restaurant rs
       SET rating = (
           SELECT round(avg(r.rating), 2)
             FROM egorov_food.review r
            WHERE r.entity_type = 'ресторан'
              AND r.entity_id = rs.restaurant_id
       )
     WHERE rs.restaurant_id = ANY(v_restaurants);

    -- 8. Выплаты за шесть месяцев для новых курьеров.
    -- Идём от самого старого месяца к текущему: коэффициент месяца
    -- определяется количеством доставок предыдущего месяца (BR-10.2).
    FOREACH v_courier_id IN ARRAY v_couriers LOOP
        v_coefficient := 0.10;

        FOR v_i IN REVERSE 5..0 LOOP
            v_month := (
                date_trunc('month', current_date) - make_interval(months => v_i)
            )::date;

            SELECT count(*), coalesce(sum(o.commission), 0)
              INTO v_delivered_count, v_commission_sum
              FROM egorov_food."order" o
             WHERE o.courier_id = v_courier_id
               AND o.status = 'доставлен'
               AND o.order_timestamp >= v_month
               AND o.order_timestamp < v_month + interval '1 month';

            INSERT INTO egorov_food.courier_pay
                (year, month, courier_id, amount, coefficient_used)
            VALUES (
                extract(year FROM v_month)::int,
                extract(month FROM v_month)::int,
                v_courier_id,
                round(v_coefficient * v_commission_sum, 2),
                v_coefficient
            )
            ON CONFLICT (year, month, courier_id) DO NOTHING;

            -- Новый коэффициент применяется со следующего месяца.
            IF v_delivered_count <= 150 THEN
                v_coefficient := 0.10;
            ELSIF v_delivered_count <= 250 THEN
                v_coefficient := 0.20;
            ELSIF v_delivered_count <= 500 THEN
                v_coefficient := 0.30;
            ELSE
                v_coefficient := 0.50;
            END IF;
        END LOOP;

        UPDATE egorov_food.courier
           SET coefficient = v_coefficient
         WHERE courier_id = v_courier_id;
    END LOOP;
END;
$$;

CREATE OR REPLACE PROCEDURE egorov_food.erase_test_data()
LANGUAGE plpgsql
SET search_path = egorov_food, exts, public
AS $$
BEGIN
    TRUNCATE TABLE
        egorov_food.review,
        egorov_food.payment,
        egorov_food.order_structure,
        egorov_food."order",
        egorov_food.courier_pay,
        egorov_food.courier_fio,
        egorov_food.courier,
        egorov_food.product,
        egorov_food.product_category,
        egorov_food.restaurant_company_details,
        egorov_food.restaurant,
        egorov_food.client_address,
        egorov_food.address,
        egorov_food.client;
END;
$$;