BEGIN;

--Перед восстановлением
CREATE SCHEMA IF NOT EXISTS exts;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp" SCHEMA exts;
CREATE SCHEMA IF NOT EXISTS egorov_food;

SET LOCAL search_path = egorov_food, exts, public;

-- ============================================================
-- 1. ENUM-типы (BR-11.5)
-- ============================================================

CREATE TYPE egorov_food.restaurant_status AS ENUM (
    'активен',
    'неактивен'
);

CREATE TYPE egorov_food.product_status AS ENUM (
    'доступно',
    'нет_в_наличии',
    'архив'
);

CREATE TYPE egorov_food.courier_status AS ENUM (
    'свободен',
    'занят',
    'на_доставке',
    'уволен'
);

CREATE TYPE egorov_food.order_status AS ENUM (
    'создан',
    'готовится',
    'в_доставке',
    'доставлен',
    'отменён'
);

CREATE TYPE egorov_food.order_pay_status AS ENUM (
    'ожидает',
    'оплачен',
    'ошибка'
);

CREATE TYPE egorov_food.payment_status AS ENUM (
    'успех',
    'ошибка',
    'в_обработке'
);

CREATE TYPE egorov_food.payment_type AS ENUM (
    'карта',
    'наличные',
    'безнал'
);

CREATE TYPE egorov_food.review_entity_type AS ENUM (
    'блюдо',
    'ресторан',
    'заказ'
);

COMMIT;