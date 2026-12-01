BEGIN;

CREATE OR REPLACE PROCEDURE egorov_food.add_product(
    IN p_product_name varchar(100),
    IN p_product_category_id uuid,
    IN p_price numeric(10,2),
    IN p_restaurant_id uuid,
    IN p_rating numeric(3,2),
    IN p_status egorov_food.product_status,
    IN p_description text,
    IN p_photo_url text DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_constraint_name text;
    v_column_name text;
BEGIN
    INSERT INTO egorov_food.product (
        product_name,
        product_category_id,
        price,
        restaurant_id,
        photo_url,
        rating,
        status,
        description
    )
    VALUES (
        p_product_name,
        p_product_category_id,
        p_price,
        p_restaurant_id,
        p_photo_url,
        p_rating,
        p_status,
        p_description
    );

EXCEPTION
    WHEN unique_violation OR foreign_key_violation OR check_violation THEN
        GET STACKED DIAGNOSTICS
            v_constraint_name = CONSTRAINT_NAME;

        CASE v_constraint_name
            WHEN 'product_pkey' THEN
                RAISE EXCEPTION 'Нарушено ограничение product_pkey: такой product_id уже существует';
            WHEN 'product_product_category_id_fkey' THEN
                RAISE EXCEPTION 'Нарушено ограничение product_product_category_id_fkey: категория блюда не существует';
            WHEN 'product_restaurant_id_fkey' THEN
                RAISE EXCEPTION 'Нарушено ограничение product_restaurant_id_fkey: ресторан не существует';
            WHEN 'product_price_check' THEN
                RAISE EXCEPTION 'Нарушено ограничение product_price_check: цена блюда должна быть неотрицательной';
            WHEN 'product_photo_url_check' THEN
                RAISE EXCEPTION 'Нарушено ограничение product_photo_url_check: фотография должна быть корректной ссылкой HTTP или HTTPS';
            WHEN 'product_rating_check' THEN
                RAISE EXCEPTION 'Нарушено ограничение product_rating_check: рейтинг должен быть от 0 до 5 либо NULL';
            ELSE
                RAISE EXCEPTION 'Нарушено ограничение таблицы product: %', v_constraint_name;
        END CASE;

    WHEN not_null_violation THEN
        GET STACKED DIAGNOSTICS
            v_column_name = COLUMN_NAME;

        RAISE EXCEPTION 'Столбец product.% не может быть NULL', v_column_name;
END;
$$;

COMMIT;