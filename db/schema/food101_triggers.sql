-- ============================================================================
-- 101triggers.sql
-- FOOD-101: триггеры для бизнес-правил, которые не обеспечены
-- существующими ограничениями таблиц (BR-7.3, BR-7.12, BR-8.7, BR-9.2).
--
-- Схема проекта: egorov_food
-- PostgreSQL 15+
-- Зависит от таблиц и ENUM, созданных food101_schemas_enum.sql
-- и food101_tables.sql.
-- ============================================================================

BEGIN;

SET LOCAL search_path = egorov_food, exts, public;


-- ============================================================================
-- BR-7.3. Все блюда в заказе должны принадлежать ресторану этого заказа.
--
-- Составные FK для этого правила в текущей структуре таблиц нет:
-- order_structure содержит order_id и product_id, но не restaurant_id.
-- Поэтому проверяем согласованность при изменении любой из трёх сторон:
--   1) добавление/изменение позиции заказа;
--   2) изменение ресторана самого заказа;
--   3) перенос блюда в другой ресторан.
-- ============================================================================

CREATE OR REPLACE FUNCTION check_order_product_restaurant()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_TABLE_NAME = 'order_structure' THEN
        -- BR-9.2: отзыв на блюдо связан с исходной позицией заказа.
        IF TG_OP = 'DELETE' THEN
            IF EXISTS (
                SELECT 1 FROM review r
                WHERE r.entity_type = 'блюдо'
                  AND r.entity_id = OLD.product_id
                  AND r.order_id = OLD.order_id
            ) THEN
                RAISE EXCEPTION
                    'Нарушение BR-9.2: нельзя удалить позицию заказа %, блюдо %, на которое уже оставлен отзыв',
                    OLD.order_id, OLD.product_id
                    USING ERRCODE = 'foreign_key_violation';
            END IF;
            RETURN OLD;
        ELSIF TG_OP = 'UPDATE'
              AND (OLD.order_id IS DISTINCT FROM NEW.order_id
                   OR OLD.product_id IS DISTINCT FROM NEW.product_id) THEN
            IF EXISTS (
                SELECT 1 FROM review r
                WHERE r.entity_type = 'блюдо'
                  AND r.entity_id = OLD.product_id
                  AND r.order_id = OLD.order_id
            ) THEN
                RAISE EXCEPTION
                    'Нарушение BR-9.2: нельзя изменить позицию заказа %, блюдо %, на которое уже оставлен отзыв',
                    OLD.order_id, OLD.product_id
                    USING ERRCODE = 'foreign_key_violation';
            END IF;
        END IF;

        -- BR-7.3: блюдо в позиции должно принадлежать ресторану заказа.
        IF EXISTS (
            SELECT 1
            FROM "order" o
            JOIN product p ON p.product_id = NEW.product_id
            WHERE o.order_id = NEW.order_id
              AND o.restaurant_id <> p.restaurant_id
        ) THEN
            RAISE EXCEPTION
                'Нарушение BR-7.3: блюдо % не принадлежит ресторану заказа %',
                NEW.product_id, NEW.order_id;
        END IF;
        RETURN NEW;

    ELSIF TG_TABLE_NAME = 'order' THEN
        -- BR-9.2: ресторан заказа нельзя менять после отзыва на ресторан.
        IF OLD.restaurant_id IS DISTINCT FROM NEW.restaurant_id
           AND EXISTS (
                SELECT 1 FROM review r
                WHERE r.entity_type = 'ресторан'
                  AND r.order_id = NEW.order_id
           ) THEN
            RAISE EXCEPTION
                'Нарушение BR-9.2: нельзя изменить ресторан заказа %, поскольку на ресторан уже оставлен отзыв',
                NEW.order_id
                USING ERRCODE = 'foreign_key_violation';
        END IF;

        -- BR-7.3: изменение ресторана заказа не должно делать его позиции некорректными.
        IF EXISTS (
            SELECT 1
            FROM order_structure os
            JOIN product p ON p.product_id = os.product_id
            WHERE os.order_id = NEW.order_id
              AND p.restaurant_id <> NEW.restaurant_id
        ) THEN
            RAISE EXCEPTION
                'Нарушение BR-7.3: заказ % содержит блюда другого ресторана',
                NEW.order_id;
        END IF;
        RETURN NEW;

    ELSIF TG_TABLE_NAME = 'product' THEN
        -- BR-7.3: перенос блюда не должен нарушать существующие заказы.
        IF EXISTS (
            SELECT 1
            FROM order_structure os
            JOIN "order" o ON o.order_id = os.order_id
            WHERE os.product_id = NEW.product_id
              AND o.restaurant_id <> NEW.restaurant_id
        ) THEN
            RAISE EXCEPTION
                'Нарушение BR-7.3: перенос блюда % нарушит принадлежность блюд в существующих заказах',
                NEW.product_id;
        END IF;
        RETURN NEW;
    END IF;

    RAISE EXCEPTION 'Неожиданная таблица для проверки BR-7.3 / BR-9.2: %',
        TG_TABLE_NAME;
END;
$$;

-- BR-7.3: проверка ресторана блюда при добавлении/изменении позиции заказа.
CREATE TRIGGER trg_order_structure_restaurant_check
BEFORE INSERT OR UPDATE OF order_id, product_id OR DELETE
ON order_structure
FOR EACH ROW
EXECUTE FUNCTION check_order_product_restaurant();

-- BR-7.3: изменение ресторана заказа не должно делать его позиции некорректными.
CREATE TRIGGER trg_order_restaurant_check
BEFORE UPDATE OF restaurant_id
ON "order"
FOR EACH ROW
WHEN (OLD.restaurant_id IS DISTINCT FROM NEW.restaurant_id)
EXECUTE FUNCTION check_order_product_restaurant();

-- BR-7.3: блюдо нельзя перенести в другой ресторан, если оно уже включено
-- в заказы прежнего ресторана.
CREATE TRIGGER trg_product_restaurant_check
BEFORE UPDATE OF restaurant_id
ON product
FOR EACH ROW
WHEN (OLD.restaurant_id IS DISTINCT FROM NEW.restaurant_id)
EXECUTE FUNCTION check_order_product_restaurant();


-- ============================================================================
-- BR-7.12. Когда заказ получает статус «доставлен», фиксируется время
-- окончания доставки. До доставки оно может быть NULL.
--
-- CHECK в таблице уже запрещает доставленный заказ с NULL timestamp и
-- timestamp раньше создания заказа. Триггер только автоматически
-- заполняет отсутствующее время в момент перехода в статус «доставлен».
-- ============================================================================
CREATE OR REPLACE FUNCTION set_order_delivery_timestamp()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'доставлен'
       AND NEW.delivery_timestamp IS NULL
       AND (
           TG_OP = 'INSERT'
           OR OLD.status IS DISTINCT FROM NEW.status
       )
    THEN
        NEW.delivery_timestamp := localtimestamp;
    END IF;

    RETURN NEW;
END;
$$;

-- BR-7.12: время фиксируется при создании уже доставленного заказа
-- или при переводе существующего заказа в статус «доставлен».
CREATE TRIGGER trg_order_delivery_timestamp
BEFORE INSERT OR UPDATE OF status
ON "order"
FOR EACH ROW
EXECUTE FUNCTION set_order_delivery_timestamp();


-- ============================================================================
-- BR-8.7. order.pay_status — агрегированный статус попыток оплаты:
--   «оплачен»  — есть успешная попытка;
--   «ошибка»   — все существующие попытки завершились ошибкой;
--   «ожидает»  — есть попытка в обработке, успешной ещё нет.
--
-- Это межтабличное вычисляемое состояние, CHECK/FK/UNIQUE его не поддерживают.
-- При изменении попыток пересчитываем статус связанного заказа.
-- ============================================================================
CREATE OR REPLACE FUNCTION calc_order_pay_status(p_order_id uuid)
RETURNS order_pay_status
LANGUAGE sql
STABLE
AS $$
    SELECT CASE
        WHEN EXISTS (
            SELECT 1 FROM payment p
            WHERE p.order_id = p_order_id AND p.status = 'успех'
        ) THEN 'оплачен'::order_pay_status
        WHEN EXISTS (
            SELECT 1 FROM payment p WHERE p.order_id = p_order_id
        )
        AND NOT EXISTS (
            SELECT 1 FROM payment p
            WHERE p.order_id = p_order_id AND p.status <> 'ошибка'
        ) THEN 'ошибка'::order_pay_status
        ELSE 'ожидает'::order_pay_status
    END;
$$;

-- BR-8.7: не позволяем задать pay_status вручную в обход попыток оплаты.
CREATE OR REPLACE FUNCTION set_order_pay_status()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.pay_status := calc_order_pay_status(NEW.order_id);
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_order_calculate_pay_status
BEFORE INSERT OR UPDATE OF pay_status
ON "order"
FOR EACH ROW
EXECUTE FUNCTION set_order_pay_status();


CREATE OR REPLACE FUNCTION sync_order_pay_status()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_order_id uuid;
BEGIN
    -- При UPDATE order_id мог измениться: пересчитываем оба заказа.
    FOR v_order_id IN
        SELECT DISTINCT x.order_id
        FROM (
            SELECT CASE WHEN TG_OP <> 'INSERT' THEN OLD.order_id END AS order_id
            UNION ALL
            SELECT CASE WHEN TG_OP <> 'DELETE' THEN NEW.order_id END AS order_id
        ) AS x
        WHERE x.order_id IS NOT NULL
    LOOP
        UPDATE "order" o
        SET pay_status = calc_order_pay_status(v_order_id)
        WHERE o.order_id = v_order_id;
    END LOOP;
    RETURN NULL;
END;
$$;

-- BR-8.7: пересчёт после INSERT/UPDATE/DELETE попытки оплаты.
CREATE TRIGGER trg_payment_sync_order_pay_status
AFTER INSERT OR UPDATE OR DELETE
ON payment
FOR EACH ROW
EXECUTE FUNCTION sync_order_pay_status();

COMMIT;