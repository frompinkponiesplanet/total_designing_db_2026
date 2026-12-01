BEGIN;
SET LOCAL search_path = egorov_food, exts, public;

CREATE OR REPLACE FUNCTION egorov_food.get_statistic()
RETURNS TABLE (
    restaurant_name varchar(100),
    best_product_name varchar(100),
    total_amount numeric,
    avg_amount numeric,
    best_user varchar(50)
)
LANGUAGE sql
VOLATILE
AS $function$

WITH delivered_orders AS MATERIALIZED (
    -- Один раз получаем все доставленные заказы.
    -- Остальные CTE используют этот набор вместо повторного
    -- обращения к таблице order.
    SELECT
        o.order_id,
        o.restaurant_id,
        o.client_id,
        o.total_amount
    FROM egorov_food."order" o
    WHERE o.status = 'доставлен'
),

restaurant_amounts AS (
    -- Считаем общую и среднюю сумму заказов каждого ресторана.
    SELECT
        restaurant_id,
        SUM(total_amount) AS total_amount,
        ROUND(AVG(total_amount), 2) AS avg_amount
    FROM delivered_orders
    GROUP BY restaurant_id
),

product_quantities AS MATERIALIZED (
    -- Считаем общее количество каждого блюда,
    -- проданного рестораном в доставленных заказах.
    SELECT
        d.restaurant_id,
        p.product_id,
        p.product_name,
        SUM(os.quantity) AS total_quantity
    FROM delivered_orders d
    JOIN egorov_food.order_structure os
        ON os.order_id = d.order_id
    JOIN egorov_food.product p
        ON p.product_id = os.product_id
    GROUP BY
        d.restaurant_id,
        p.product_id,
        p.product_name
),

max_product_quantities AS (
    -- Находим максимальное количество продаж блюда
    -- отдельно для каждого ресторана.
    SELECT
        restaurant_id,
        MAX(total_quantity) AS max_quantity
    FROM product_quantities
    GROUP BY restaurant_id
),

best_products AS (
    -- Оставляем только блюда с максимальными продажами.
    -- Если таких несколько, random() случайно выбирает одно, случайно по условию
	-- без random нельзя, т.к. неопределено это не случайно, производительность не должна страдать(мало строк)
    SELECT
        pq.restaurant_id,
        (ARRAY_AGG(
            pq.product_name
            ORDER BY random()
        ))[1] AS best_product_name
    FROM product_quantities pq
    JOIN max_product_quantities mpq
        ON mpq.restaurant_id = pq.restaurant_id
       AND mpq.max_quantity = pq.total_quantity
    GROUP BY pq.restaurant_id
),

client_order_counts AS MATERIALIZED (
    -- Считаем количество доставленных заказов каждого клиента
    -- в каждом ресторане.
    SELECT
        d.restaurant_id,
        d.client_id,
        c.login,
        COUNT(*) AS order_count
    FROM delivered_orders d
    JOIN egorov_food.client c
        ON c.client_id = d.client_id
    GROUP BY
        d.restaurant_id,
        d.client_id,
        c.login
),

max_client_order_counts AS (
    -- Находим максимальное количество заказов клиента
    -- отдельно для каждого ресторана.
    SELECT
        restaurant_id,
        MAX(order_count) AS max_order_count
    FROM client_order_counts
    GROUP BY restaurant_id
),

best_users AS (
    -- Оставляем только клиентов с максимальным количеством заказов.
    -- При равенстве случайно выбираем один логин.
    SELECT
        coc.restaurant_id,
        (ARRAY_AGG(
            coc.login
            ORDER BY random()
        ))[1] AS best_user
    FROM client_order_counts coc
    JOIN max_client_order_counts mcoc
        ON mcoc.restaurant_id = coc.restaurant_id
       AND mcoc.max_order_count = coc.order_count
    GROUP BY coc.restaurant_id
)

-- Собираем итоговую таблицу.
-- LEFT JOIN сохраняет рестораны даже без доставленных заказов.
SELECT
    r.restaurant_name,
    bp.best_product_name,
    ra.total_amount AS total_amount,
    ra.avg_amount AS avg_amount,
    bu.best_user
FROM egorov_food.restaurant r
LEFT JOIN restaurant_amounts ra
    ON ra.restaurant_id = r.restaurant_id
LEFT JOIN best_products bp
    ON bp.restaurant_id = r.restaurant_id
LEFT JOIN best_users bu
    ON bu.restaurant_id = r.restaurant_id
ORDER BY r.restaurant_name;

$function$;

COMMIT;