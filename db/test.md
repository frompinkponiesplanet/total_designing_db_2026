# test.md — проверка FoodExpress

Все команды можно копировать в `psql` блоками. После каждого блока сравнивайте фактический вывод с ожидаемым. Ошибка SQL или отличие результата от ожидаемого — `FAIL`.

## Подключение

Выполните в терминале (подставьте имя своей БД):

```bash
psql -h localhost -p 5432 -U inspector -d foodexpress_check
```

Пароль роли `inspector`, заданный в `grant.sql`: `NetoSQL2025`.

Далее внутри `psql`:

```sql
SET search_path TO egorov_food, exts, public;
SELECT current_user, current_schema();
```

Ожидается: `inspector` и `egorov_food`.

> Тесты генератора очищают таблицы. Запускайте их на тестовой БД, данные которой можно удалить.

---

## FOOD-101 — схема, ограничения и триггеры

### 101.1. Структура и типы

```sql
SELECT count(*) AS tables
FROM information_schema.tables
WHERE table_schema = 'egorov_food' AND table_type = 'BASE TABLE';

SELECT t.typname, count(e.enumlabel) AS enum_values
FROM pg_type t
JOIN pg_namespace n ON n.oid = t.typnamespace
LEFT JOIN pg_enum e ON e.enumtypid = t.oid
WHERE n.nspname = 'egorov_food' AND t.typtype = 'e'
GROUP BY t.typname ORDER BY t.typname;

SELECT count(*) AS foreign_keys
FROM pg_constraint
WHERE contype = 'f' AND connamespace = 'egorov_food'::regnamespace;
```

Ожидается: таблиц не менее 15 (12 исходных + нормализованные); 8 enum-типов; FK не менее 15.

### 101.2. Ограничения на данных

```sql
SELECT
  count(*) FILTER (WHERE login = '' OR password = '' OR phone_number = '') AS bad_clients,
  count(*) FILTER (WHERE length(password) <> 32) AS bad_md5
FROM client;

SELECT
  count(*) FILTER (WHERE price < 0 OR rating NOT BETWEEN 0 AND 5 AND rating IS NOT NULL) AS bad_products
FROM product;

SELECT count(*) AS bad_orders
FROM "order"
WHERE total_amount < 1000
   OR commission <> round(order_amount * 0.10, 2)
   OR total_amount <> order_amount + commission
   OR (delivery_timestamp IS NOT NULL AND delivery_timestamp < order_timestamp);
```

Ожидается: все счётчики `0`.

### 101.3. Адрес принадлежит клиенту (BR-7.4)

```sql
SELECT count(*) AS invalid_addresses
FROM "order" o
LEFT JOIN client_address ca
  ON ca.client_id = o.client_id AND ca.address_id = o.address_id
WHERE ca.client_id IS NULL;
```

Ожидается: `0`.

### 101.4. Блюда заказа принадлежат его ресторану (BR-7.3)

```sql
SELECT count(*) AS invalid_order_items
FROM order_structure os
JOIN "order" o ON o.order_id = os.order_id
JOIN product p ON p.product_id = os.product_id
WHERE p.restaurant_id <> o.restaurant_id;
```

Ожидается: `0`. Дополнительно проверяется отказ триггера при попытке добавить блюдо другого ресторана:

```sql
DO $$
DECLARE v_order uuid; v_product uuid;
BEGIN
  SELECT o.order_id INTO v_order
  FROM "order" o
  JOIN product p ON p.restaurant_id <> o.restaurant_id
  LIMIT 1;

  SELECT p.product_id INTO v_product
  FROM product p
  WHERE EXISTS (SELECT 1 FROM "order" o WHERE o.restaurant_id <> p.restaurant_id)
    AND NOT EXISTS (
      SELECT 1 FROM "order" o
      WHERE o.order_id = v_order AND o.restaurant_id = p.restaurant_id
    )
  LIMIT 1;

  IF v_order IS NOT NULL AND v_product IS NOT NULL THEN
    BEGIN
      INSERT INTO order_structure(order_id, product_id, quantity)
      VALUES (v_order, v_product, 1);
      RAISE EXCEPTION 'FAIL: триггер разрешил блюдо другого ресторана';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM LIKE 'FAIL:%' THEN RAISE; END IF;
      RAISE NOTICE 'OK: неверный состав заказа отклонён';
    END;
  ELSE
    RAISE NOTICE 'SKIP: не найден подходящий набор для отрицательного теста';
  END IF;
END $$;
```

Ожидается: `NOTICE: OK: неверный состав заказа отклонён` (если генератор создал минимум два ресторана).

### 101.5. Автоматическое время доставки и статус оплаты (BR-7.12, BR-8.7)

```sql
SELECT count(*) AS delivered_without_timestamp
FROM "order"
WHERE status = 'доставлен' AND delivery_timestamp IS NULL;

SELECT count(*) AS successful_but_not_paid
FROM "order" o
WHERE EXISTS (SELECT 1 FROM payment p WHERE p.order_id = o.order_id AND p.status = 'успех')
  AND o.pay_status <> 'оплачен';
```

Ожидается: оба счётчика `0`.

---

## FOOD-102 — генератор тестовых данных

### 102.1. Генерация и распределение

```sql
CALL erase_test_data();
CALL insert_test_data(10);

SELECT 'client' AS tbl, count(*) FROM client
UNION ALL SELECT 'courier', count(*) FROM courier
UNION ALL SELECT 'product_category', count(*) FROM product_category
UNION ALL SELECT 'restaurant', count(*) FROM restaurant
UNION ALL SELECT 'address', count(*) FROM address
UNION ALL SELECT 'product', count(*) FROM product
UNION ALL SELECT 'order', count(*) FROM "order"
UNION ALL SELECT 'review', count(*) FROM review
UNION ALL SELECT 'payment', count(*) FROM payment
UNION ALL SELECT 'order_structure', count(*) FROM order_structure
UNION ALL SELECT 'client_address', count(*) FROM client_address
UNION ALL SELECT 'courier_pay', count(*) FROM courier_pay
ORDER BY tbl;
```

Ожидается: `client=10`, `courier=10`, `product_category=10`, `restaurant=10`, `address=50`, `product=50`, `order=50`, `review=50`, `payment=50`, `order_structure=50`, `client_address=50`, `courier_pay=60` (10 курьеров × 6 месяцев).

### 102.2. Качество данных и расчёт выплат

```sql
SELECT count(*) AS inactive_only
FROM courier
HAVING count(*) FILTER (WHERE status <> 'уволен') = 0;

SELECT count(*) AS invalid_payments
FROM payment p
JOIN "order" o ON o.order_id = p.order_id
WHERE p.amount <> o.total_amount OR p.status <> 'успех';

SELECT count(*) AS invalid_pay
FROM courier_pay cp
WHERE cp.amount <> round(cp.coefficient_used * (
  SELECT coalesce(sum(o.commission), 0)
  FROM "order" o
  WHERE o.courier_id = cp.courier_id
    AND o.status = 'доставлен'
    AND extract(year FROM o.order_timestamp) = cp.year
    AND extract(month FROM o.order_timestamp) = cp.month
), 2);
```

Ожидается: `inactive_only` — пустой результат; `invalid_payments=0`; `invalid_pay=0`.

### 102.3. Повторный запуск без очистки

```sql
CALL insert_test_data(2);
SELECT count(*) FROM client;
SELECT count(*) FROM "order";
```

Ожидается: процедуры выполняются без ошибки; клиентов `12`, заказов `60` (данные добавляются).

---

## FOOD-103 — удаление тестовых данных

```sql
CALL erase_test_data();

SELECT
 (SELECT count(*) FROM client) +
 (SELECT count(*) FROM courier) +
 (SELECT count(*) FROM product_category) +
 (SELECT count(*) FROM restaurant) +
 (SELECT count(*) FROM address) +
 (SELECT count(*) FROM product) +
 (SELECT count(*) FROM "order") +
 (SELECT count(*) FROM review) +
 (SELECT count(*) FROM payment) +
 (SELECT count(*) FROM order_structure) +
 (SELECT count(*) FROM client_address) +
 (SELECT count(*) FROM courier_pay) AS rows_left;

CALL erase_test_data();
```

Ожидается: `rows_left=0`; повторный вызов без ошибки.

---

## FOOD-104 — добавление блюда

```sql
CALL insert_test_data(1);

CALL add_product(
  p_product_name => 'Тестовое блюдо',
  p_product_category_id => (SELECT product_category_id FROM product_category LIMIT 1),
  p_price => 250,
  p_restaurant_id => (SELECT restaurant_id FROM restaurant LIMIT 1),
  p_rating => 4.5,
  p_status => 'доступно',
  p_description => 'Проверка процедуры',
  p_photo_url => NULL
);

SELECT product_name, price, rating, status
FROM product WHERE product_name = 'Тестовое блюдо';
```

Ожидается: одна строка `Тестовое блюдо`, `250.00`, `4.50`, `доступно`.

Проверка понятной ошибки при несуществующей категории (ожидается ошибка процедуры):

```sql
CALL add_product(
  p_product_name => 'Ошибочное блюдо',
  p_product_category_id => '00000000-0000-0000-0000-000000000000',
  p_price => 250,
  p_restaurant_id => '00000000-0000-0000-0000-000000000000',
  p_rating => NULL,
  p_status => 'доступно',
  p_description => 'Отрицательный тест'
);
```

Ожидается: ошибка с сообщением «категория блюда не существует»; строка не добавляется.

---

## FOOD-105 — пересчёт рейтинга триггером

Используем существующий отзыв и меняем рейтинг внутри транзакции. `ROLLBACK` вернёт исходные данные.

Подготавливаем гарантированный отзыв на блюдо: берём существующую позицию заказа, на которую ещё нет отзыва.

```sql
INSERT INTO review (
  client_id, review_timestamp, entity_id, entity_type, order_id,
  product_id, restaurant_id, reviewed_order_id,
  description, photo_url, rating
)
SELECT o.client_id, localtimestamp, p.product_id, 'блюдо', o.order_id,
       p.product_id, NULL, NULL, 'Тест FOOD-105', NULL, 3
FROM "order" o
JOIN order_structure os ON os.order_id = o.order_id
JOIN product p ON p.product_id = os.product_id
WHERE NOT EXISTS (
  SELECT 1 FROM review r
  WHERE r.entity_type = 'блюдо'
    AND r.order_id = o.order_id
    AND r.product_id = p.product_id
)
LIMIT 1
ON CONFLICT DO NOTHING;
```

Ожидается: вставлена одна строка (если нет свободной позиции для нового отзыва — `0 rows`; тогда повторите `CALL insert_test_data(10)` и выполните вставку снова).

```sql
CREATE TEMP TABLE rating_test AS
SELECT review_id, entity_id
FROM review
WHERE entity_type = 'блюдо'
LIMIT 1;

BEGIN;

UPDATE review
SET rating = 5
WHERE review_id = (SELECT review_id FROM rating_test);

SELECT p.product_id, p.rating AS trigger_rating,
       (SELECT round(avg(r.rating), 2)
        FROM review r
        WHERE r.entity_type = 'блюдо' AND r.entity_id = p.product_id) AS expected_rating
FROM product p
WHERE p.product_id = (SELECT entity_id FROM rating_test);

DELETE FROM review
WHERE review_id = (SELECT review_id FROM rating_test);

SELECT p.product_id, p.rating AS trigger_rating,
       (SELECT round(avg(r.rating), 2)
        FROM review r
        WHERE r.entity_type = 'блюдо' AND r.entity_id = p.product_id) AS expected_rating
FROM product p
WHERE p.product_id = (SELECT entity_id FROM rating_test);

ROLLBACK;
DROP TABLE rating_test;
```

Ожидается: после `UPDATE` `trigger_rating = expected_rating`; после `DELETE` рейтинг также совпадает со средним по оставшимся отзывам (если отзывов больше нет — `NULL`). Транзакция завершится `ROLLBACK`.
---

## FOOD-106 — статистика ресторанов

```sql
SELECT * FROM get_statistic() ORDER BY restaurant_name;

SELECT
  (SELECT count(*) FROM restaurant) AS restaurants,
  (SELECT count(*) FROM get_statistic()) AS statistic_rows;
```

Ожидается: ровно одна строка на ресторан; колонки `restaurant_name`, `best_product_name`, `total_amount`, `avg_amount`, `best_user`. Для ресторанов с доставленными заказами суммы и `best_user` заполнены; без доставленных заказов агрегаты могут быть `NULL`.

---

## FOOD-107 — зарплата курьеров

Создаём наглядный доставленный заказ в текущем месяце: комиссия `100`, коэффициент курьера `0.10`, ожидаемая выплата `10`.

```sql
DO $$
DECLARE
  v_courier uuid; v_client uuid; v_address uuid; v_restaurant uuid;
BEGIN
  SELECT courier_id INTO v_courier FROM courier WHERE status <> 'уволен' LIMIT 1;
  SELECT client_id, address_id INTO v_client, v_address
  FROM client_address LIMIT 1;
  SELECT restaurant_id INTO v_restaurant FROM restaurant LIMIT 1;

  INSERT INTO "order" (
    courier_id, client_id, address_id, restaurant_id,
    order_timestamp, delivery_timestamp, order_amount,
    commission, total_amount, status, pay_status, description
  ) VALUES (
    v_courier, v_client, v_address, v_restaurant,
    date_trunc('month', current_date)::timestamp + interval '1 day',
    date_trunc('month', current_date)::timestamp + interval '1 day 30 minutes',
    1000, 100, 1100, 'доставлен', 'ожидает', 'Тест FOOD-107'
  );
END $$;

CALL courier_salary();

SELECT c.courier_id, cp.amount,
       round(cp.coefficient_used * coalesce(sum(o.commission), 0), 2) AS expected_amount,
       cp.coefficient_used
FROM courier_pay cp
JOIN courier c ON c.courier_id = cp.courier_id
LEFT JOIN "order" o
  ON o.courier_id = c.courier_id
 AND o.status = 'доставлен'
 AND o.order_timestamp >= date_trunc('month', current_date)
 AND o.order_timestamp < date_trunc('month', current_date) + interval '1 month'
WHERE cp.year = extract(year FROM current_date)::int
  AND cp.month = extract(month FROM current_date)::int
GROUP BY c.courier_id, cp.amount, cp.coefficient_used
ORDER BY cp.amount DESC;
```

Ожидается: для курьера тестового заказа сумма увеличивается на `10.00` (при коэффициенте `0.10`); `amount = expected_amount` для добавленной тестовой комиссии с учётом других доставленных заказов этого курьера.

Проверка повторного вызова:

```sql
CREATE TEMP TABLE salary_snapshot AS
SELECT courier_id, amount, coefficient_used
FROM courier_pay
WHERE year = extract(year FROM current_date)::int
  AND month = extract(month FROM current_date)::int;

CALL courier_salary();

SELECT count(*) AS changed_rows
FROM salary_snapshot s
JOIN courier_pay cp USING (courier_id)
WHERE cp.year = extract(year FROM current_date)::int
  AND cp.month = extract(month FROM current_date)::int
  AND (s.amount <> cp.amount OR s.coefficient_used <> cp.coefficient_used);

DROP TABLE salary_snapshot;
```

Ожидается: `changed_rows=0`; повторный вызов не создаёт дубликаты.

---

## FOOD-108 — представление финансовой статистики

```sql
SELECT * FROM how_much_money ORDER BY year_month;

SELECT count(*) AS bad_calculations
FROM how_much_money
WHERE commission <> sum_with_commission - sum_no_commission
   OR (prev_commission IS NOT NULL AND commission_diff <> commission - prev_commission)
   OR net_profit <> commission - courier_pay;
```

Ожидается: строки по всем месяцам от первого до последнего доставленного заказа без пропусков; `bad_calculations=0`. Для первого месяца `prev_commission` и `commission_diff` равны `NULL`.

---

## FOOD-109 — права inspector

```sql
SELECT
  has_schema_privilege('inspector', 'egorov_food', 'USAGE') AS schema_usage,
  has_schema_privilege('inspector', 'egorov_food', 'CREATE') AS schema_create;

SELECT count(*) AS unreadable_tables
FROM information_schema.tables
WHERE table_schema = 'egorov_food';

SELECT has_schema_privilege('inspector', 'exts', 'USAGE') AS exts_usage;
```

Ожидается: `schema_usage=true`, `schema_create=true`, таблицы видны (не менее 15), `exts_usage=true`.

Проверка реального доступа от имени аудитора (подключение уже выполнено как `inspector`):

```sql
SELECT count(*) FROM client;
SELECT count(*) FROM information_schema.tables WHERE table_schema = 'egorov_food';
SELECT exts.uuid_generate_v4();
```

Ожидается: запросы выполняются без `permission denied`, UUID возвращается.
